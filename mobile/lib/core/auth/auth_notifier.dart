import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart' as logger_pkg;
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/endpoints.dart';
import 'package:mobile/core/auth/auth_state.dart';
import 'package:mobile/core/auth/installation_id.dart';
import 'package:mobile/core/connectivity/connectivity_service.dart';
import 'package:mobile/core/storage/token_store.dart';
import 'package:mobile/models/auth_models.dart';
import 'package:mobile/utils/logger.dart';

/// Frozen, allowlisted auth notices (23-UI-REVIEW Pillar 1).
///
/// Only these strings may reach user-visible copy. A Dio message, URL, token,
/// config fragment or raw exception text is never interpolated into an
/// [AuthState.error] value — every branch selects one of these codes.
const Map<String, String> authNotices = <String, String>{
  'invalid_credentials': 'Неверный email или пароль',
  'rate_limited': 'Слишком много попыток. Попробуйте позже',
  'email_taken': 'Email уже зарегистрирован',
  'bad_request': 'Неверные данные для регистрации',
  'network': 'Нет соединения. Повторите',
  'internal': 'Не удалось выполнить запрос. Повторите',
  'telegram_unavailable': 'Не удалось получить код для входа через Telegram',
};

/// Resolves one allowlisted notice, failing closed to the neutral retry copy.
String authNotice(String code) => authNotices[code] ?? authNotices['internal']!;

/// Riverpod provider for DioClient.
final dioClientProvider = Provider<DioClient>((ref) {
  return DioClient.create();
});

/// Riverpod provider for AuthNotifier.
final authNotifierProvider = AsyncNotifierProvider<AuthNotifier, AuthState>(() {
  return AuthNotifier();
});

/// Authentication state notifier with session restore, login, register, and logout.
///
/// Handles the complete authentication lifecycle:
/// - Session restore on app launch via [build()]
/// - Email/password login and registration
/// - Token refresh coordination with AuthInterceptor
/// - Logout with secure storage cleanup
class AuthNotifier extends AsyncNotifier<AuthState> {
  late final DioClient _dioClient;
  late final TokenStore _tokenStore;
  late final InstallationId _installationId;
  late final logger_pkg.Logger _logger;
  StreamSubscription<List<ConnectivityResult>>? _restoreRetry;

  @override
  AuthState build() {
    _dioClient = ref.read(dioClientProvider);
    _tokenStore = ref.read(tokenStoreProvider);
    _installationId = ref.read(installationIdProvider);
    _logger = createLogger('AuthNotifier');
    ref.onDispose(_cancelRestoreRetry);

    // Trigger session restore asynchronously
    _restoreSession();

    return const AuthState.loading();
  }

  /// Restores session on app launch.
  ///
  /// Checks for stored tokens, validates them via /api/mobile/subscription,
  /// attempts refresh on 401, and updates state accordingly.
  Future<void> _restoreSession() async {
    _cancelRestoreRetry();
    _logger.i('Starting session restore');

    final hasTokens = await _tokenStore.hasTokens();
    // The provider can be disposed while storage or the network is busy.
    if (!ref.mounted) return;
    if (!hasTokens) {
      _logger.i('No stored tokens, setting unauthenticated');
      state = AsyncData(const AuthState.unauthenticated());
      return;
    }

    _logger.d('Tokens found, validating via subscription endpoint');

    try {
      final response = await _dioClient.dio.get(Endpoints.subscription);
      if (!ref.mounted) return;

      if (response.statusCode == 200) {
        final user = User.fromJson(response.data['user'] as Map<String, dynamic>);
        final accessToken = await _tokenStore.getAccessTokenNoBiometric();
        final refreshToken = await _tokenStore.getRefreshToken();

        if (!ref.mounted) return;
        if (accessToken != null && refreshToken != null) {
          final tokens = TokenPair(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresIn: 900, // Will be updated by interceptor on next request
            userId: user.id,
          );
          // Backend token pairs do not carry userId; persist it from the
          // validated subscription payload so the fast path stays valid.
          await _tokenStore.saveTokenPair(tokens);
          if (!ref.mounted) return;
          _logger.i('Session restored for user ${user.id}');
          state = AsyncData(AuthState.authenticated(tokens: tokens, user: user));
          return;
        }
      }

      // If we get here, tokens might be stale - try refresh
      _logger.w('Subscription validation failed, attempting refresh');
      await _tryRefreshAndRestore();
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        _logger.w('Got 401 on session restore, attempting refresh');
        await _tryRefreshAndRestore();
      } else {
        // Offline, timeout or a server fault: the tokens are still valid as
        // far as we know, so keep them for a later retry instead of signing
        // the user out on a cold start without network.
        _deferRestore();
      }
    } on Object {
      _deferUnexpected();
    }
  }

  /// `true` only when the server definitively rejected the session.
  ///
  /// A 401 means the access or refresh token is dead. Every other failure is
  /// transient: clearing tokens on it would log the user out while offline.
  static bool _isAuthRejection(DioException error) =>
      error.response?.statusCode == 401;

  /// Reports a restore deferred for lack of network and retries it as soon as
  /// a real connection appears. Stored tokens are never touched.
  void _deferRestore() {
    if (!ref.mounted) return;
    _logger.w('Session restore deferred: no connection');
    state = AsyncData(const AuthState.offline());
    _restoreRetry ??= ref
        .read(connectivityServiceProvider)
        .connectivityStream
        .listen((results) {
      if (results.any((result) => result != ConnectivityResult.none)) {
        _cancelRestoreRetry();
        unawaited(_restoreSession());
      }
    });
  }

  /// Reports an unexpected restore failure without ending the session.
  void _deferUnexpected() {
    if (!ref.mounted) return;
    _logger.w('Session restore deferred: unexpected failure');
    state = AsyncData(AuthState.error(authNotice('internal')));
  }

  /// Stops waiting for connectivity to come back.
  void _cancelRestoreRetry() {
    unawaited(_restoreRetry?.cancel());
    _restoreRetry = null;
  }

  /// Ends the session: only for a server rejection or a missing refresh token.
  Future<void> _endSession() async {
    _logger.w('Session rejected, clearing stored tokens');
    await _tokenStore.clearAll();
    // The notifier may be disposed while tokens are being cleared.
    if (!ref.mounted) return;
    state = AsyncData(const AuthState.unauthenticated());
  }

  /// Attempts token refresh and restores session if successful.
  ///
  /// Only a rejected refresh (401) or a missing refresh token ends the session;
  /// a network failure keeps the stored tokens so the next launch can retry.
  Future<void> _tryRefreshAndRestore() async {
    final refreshToken = await _tokenStore.getRefreshToken();
    if (!ref.mounted) return;
    if (refreshToken == null || refreshToken.isEmpty) {
      await _endSession();
      return;
    }

    try {
      final refreshDio = DioClient.create().dio; // Fresh instance without interceptor
      final response = await refreshDio.post(
        Endpoints.authRefresh,
        data: {'refreshToken': refreshToken},
      );

      if (!ref.mounted) return;
      if (response.statusCode == 200) {
        final tokenPair = TokenPair.fromJson(response.data as Map<String, dynamic>);
        await _tokenStore.saveTokenPair(tokenPair);

        // Validate new tokens
        final dio = DioClient.create().dio;
        final subResponse = await dio.get(Endpoints.subscription);
        if (!ref.mounted) return;

        if (subResponse.statusCode == 200) {
          final user = User.fromJson(subResponse.data['user'] as Map<String, dynamic>);
          _logger.i('Session restored after refresh for user ${user.id}');
          state = AsyncData(AuthState.authenticated(tokens: tokenPair, user: user));
          return;
        }
      }

      throw Exception('Refresh failed');
    } on DioException catch (e) {
      if (_isAuthRejection(e)) {
        await _endSession();
      } else {
        _deferRestore();
      }
    } on Object {
      _deferUnexpected();
    }
  }

  /// Logs in with email and password.
  ///
  /// On success, saves tokens and triggers session restore.
  /// Returns the AuthState (authenticated or error).
  Future<AuthState> login(String email, String password) async {
    _logger.i('Login attempt for $email');
    state = const AsyncData(AuthState.loading());

    try {
      final response = await _dioClient.dio.post(
        Endpoints.authLogin,
        data: {'email': email, 'password': password},
      );

      if (response.statusCode == 200) {
        final tokenPair = TokenPair.fromJson(response.data as Map<String, dynamic>);
        await _tokenStore.saveTokenPair(tokenPair);
        _logger.i('Login successful, restoring session');
        await _restoreSession();
        return state.value!;
      }

      throw Exception('Login failed with status ${response.statusCode}');
    } on DioException catch (e) {
      // Only the status code selects copy; e.message can carry a URL or a
      // provider fragment and is deliberately discarded.
      final code = switch (e.response?.statusCode) {
        401 => 'invalid_credentials',
        429 => 'rate_limited',
        _ => 'network',
      };
      final message = authNotice(code);
      _logger.w('Login failed: $code');
      state = AsyncData(AuthState.error(message));
      return state.value!;
    } catch (_) {
      // No raw exception text reaches state or logs.
      _logger.e('Login error: unexpected failure');
      state = AsyncData(AuthState.error(authNotice('internal')));
      return state.value!;
    }
  }

  /// Registers a new user with email and password.
  ///
  /// On success, saves tokens and triggers session restore.
  /// Returns the AuthState (authenticated or error).
  Future<AuthState> register(String email, String password) async {
    _logger.i('Registration attempt for $email');
    state = const AsyncData(AuthState.loading());

    try {
      final response = await _dioClient.dio.post(
        Endpoints.authRegister,
        data: {'email': email, 'password': password, 'confirmPassword': password},
      );

      if (response.statusCode == 200) {
        final tokenPair = TokenPair.fromJson(response.data as Map<String, dynamic>);
        await _tokenStore.saveTokenPair(tokenPair);
        _logger.i('Registration successful, restoring session');
        await _restoreSession();
        return state.value!;
      }

      throw Exception('Registration failed with status ${response.statusCode}');
    } on DioException catch (e) {
      // Only the status code selects copy; e.message can carry a URL or a
      // provider fragment and is deliberately discarded.
      final code = switch (e.response?.statusCode) {
        409 => 'email_taken',
        400 => 'bad_request',
        429 => 'rate_limited',
        _ => 'network',
      };
      final message = authNotice(code);
      _logger.w('Registration failed: $code');
      state = AsyncData(AuthState.error(message));
      return state.value!;
    } catch (_) {
      // No raw exception text reaches state or logs.
      _logger.e('Registration error: unexpected failure');
      state = AsyncData(AuthState.error(authNotice('internal')));
      return state.value!;
    }
  }

  /// Public method to trigger session restore.
  /// Used by DeepLinkHandler after Telegram auth succeeds.
  Future<void> restoreSession() => _restoreSession();

  /// Sets an error state (used by DeepLinkHandler for Telegram auth errors).
  void setError(String message) {
    _logger.w('Setting error state: $message');
    state = AsyncData(AuthState.error(message));
  }

  /// Sets unauthenticated state without touching storage.
  /// Used by the biometric resume gate after a failed unlock (storage is
  /// cleared by the gate itself).
  void setUnauthenticated() {
    _logger.i('Setting unauthenticated state');
    state = AsyncData(const AuthState.unauthenticated());
  }

  /// Logs out the current user.
  ///
  /// Clears all tokens from secure storage and sets unauthenticated state.
  Future<void> logout() async {
    _logger.i('Logging out');
    await _tokenStore.clearAll();
    state = AsyncData(const AuthState.unauthenticated());
  }

  /// Starts Telegram authentication flow.
  ///
  /// Gets a nonce from the backend and returns it for deep link generation.
  /// The request carries this installation's id so the endpoint limits one
  /// install instead of a shared carrier-grade NAT address; when the id is
  /// unavailable the request still goes out and only the address backstop
  /// applies.
  Future<String?> startTelegramAuth() async {
    _logger.i('Starting Telegram auth');
    try {
      final installationId = await _installationId.resolve();
      final response = await _dioClient.dio.post(
        Endpoints.telegramNonce,
        options: installationId == null
            ? null
            : Options(headers: {'x-installation-id': installationId}),
      );
      if (response.statusCode == 200) {
        final nonce = response.data['nonce'] as String?;
        _logger.i('Got Telegram nonce: $nonce');
        return nonce;
      }
      throw Exception('Failed to get nonce');
    } catch (e) {
      _logger.e('Telegram auth start failed: $e');
      return null;
    }
  }
}