// Nyquist validation (Phase 18): behavioral coverage for the two refresh
// branches that the phase summaries marked as human/unverified:
//   * AuthInterceptor: 401 → single-flight refresh → retry, and clear on failure
//   * AuthNotifier: session restore with an expired access token
//
// A real local HTTP server stands in for the backend so the *production*
// DioClient/AuthInterceptor code (including its internally-created Dio
// instances) actually performs the refresh round trip. Run with:
//   flutter test test/unit/core/auth/session_refresh_flow_test.dart \
//     --dart-define=API_BASE_URL=http://127.0.0.1:43219
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/endpoints.dart';
import 'package:mobile/core/auth/auth_notifier.dart';
import 'package:mobile/core/auth/auth_state.dart';
import 'package:mobile/core/connectivity/connectivity_service.dart';
import 'package:mobile/core/storage/token_store.dart';
import 'package:mobile/models/auth_models.dart';
import 'package:riverpod/riverpod.dart';

class MockDioClient extends Mock implements DioClient {}

class MockConnectivity extends Mock implements Connectivity {}

class MockDio extends Mock implements Dio {}

class MockTokenStore extends Mock implements TokenStore {}

class MockResponse extends Mock implements Response {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// In-memory stand-in for the secure-storage platform channel.
  final Map<String, String> platformTokens = <String, String>{};

  setUpAll(() {
    // flutter_test installs a global override that answers every HTTP request
    // with a synthetic 400. The refresh path creates its own Dio instances, so
    // allow real socket access to the loopback stub server below.
    HttpOverrides.global = null;

    // AuthNotifier creates a fresh DioClient for the post-refresh validation;
    // that client reads tokens through flutter_secure_storage's platform
    // channel. Back the channel with an in-memory map so the real production
    // code path (including Bearer attachment) is exercised.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        final key = args?['key'] as String?;
        switch (call.method) {
          case 'read':
            return key == null ? null : platformTokens[key];
          case 'write':
            if (key != null) {
              platformTokens[key] = args?['value'] as String? ?? '';
            }
            return null;
          case 'delete':
            if (key != null) platformTokens.remove(key);
            return null;
          case 'deleteAll':
            platformTokens.clear();
            return null;
          default:
            return null;
        }
      },
    );

    registerFallbackValue(const TokenPair(
      accessToken: 'fallback_access',
      refreshToken: 'fallback_refresh',
      expiresIn: 900,
    ));
    registerFallbackValue(const User(id: 1, telegramId: null, email: 'fallback@example.com'));
  });

  group('session refresh (real HTTP round trip)', () {
    HttpServer? server;
    int refreshCalls = 0;
    bool refreshFails = false;
    bool refreshNetworkDrop = false;
    int refreshDelayMs = 0;
    final List<String?> seenAuthorization = <String?>[];

    Future<void> respond(HttpRequest request, int status, Object? body) async {
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
      await request.response.close();
    }

    void handle(HttpRequest request) async {
      final authHeader = request.headers.value('authorization');
      seenAuthorization.add(authHeader);

      if (request.uri.path == Endpoints.authRefresh) {
        refreshCalls++;
        if (refreshDelayMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: refreshDelayMs));
        }
        if (refreshNetworkDrop) {
          // Simulate a dead network: no HTTP response ever arrives.
          final socket = await request.response.detachSocket();
          socket.destroy();
          return;
        }
        if (refreshFails) {
          await respond(request, 401, <String, Object>{'error': 'token_revoked'});
        } else {
          await respond(request, 200, <String, Object>{
            'accessToken': 'access_new',
            'refreshToken': 'refresh_new',
            'expiresIn': 900,
          });
        }
        return;
      }

      if (request.uri.path == Endpoints.subscription) {
        // Only the rotated token is accepted: this also proves the post-refresh
        // re-validation request actually carries the new Bearer token.
        if (authHeader != 'Bearer access_new') {
          // Give concurrent requests time to observe the same 401 before the
          // single-flight refresh completes.
          await Future<void>.delayed(const Duration(milliseconds: 150));
          await respond(request, 401, <String, Object>{'error': 'invalid_token'});
        } else {
          await respond(request, 200, <String, Object>{
            'user': <String, Object?>{
              'id': 42,
              'telegramId': null,
              'email': 'refreshed@example.com',
            },
          });
        }
        return;
      }

      if (request.uri.path == '/echo') {
        await respond(request, 200, <String, Object?>{'authorization': authHeader});
        return;
      }

      await respond(request, 404, <String, Object>{'error': 'not_found'});
    }

    setUp(() async {
      refreshCalls = 0;
      refreshFails = false;
      refreshNetworkDrop = false;
      refreshDelayMs = 0;
      seenAuthorization.clear();
      platformTokens.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 43219);
      server!.listen(handle);
    });

    tearDown(() async {
      await server!.close(force: true);
    });

    TokenStore buildStore({String access = 'access_old', String refresh = 'refresh_old'}) {
      final store = MockTokenStore();
      when(() => store.getAccessTokenNoBiometric()).thenAnswer((_) async => access);
      when(() => store.getRefreshToken()).thenAnswer((_) async => refresh);
      when(() => store.saveTokenPair(any())).thenAnswer((invocation) async {
        final pair = invocation.positionalArguments.first as TokenPair;
        platformTokens['access_token'] = pair.accessToken;
        platformTokens['refresh_token'] = pair.refreshToken;
      });
      when(() => store.clearAll()).thenAnswer((_) async {
        platformTokens.clear();
      });
      when(() => store.hasTokens()).thenAnswer((_) async => true);
      return store;
    }

    Future<AuthState> waitForState(
      ProviderContainer container,
      bool Function(AuthState state) predicate,
    ) async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (DateTime.now().isBefore(deadline)) {
        final value = container.read(authNotifierProvider).value;
        if (value != null && predicate(value)) return value;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await container.pump();
      }
      throw StateError('auth state did not reach the expected value within 3s');
    }

    Future<AuthState> waitForSettledState(ProviderContainer container) async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (DateTime.now().isBefore(deadline)) {
        final value = container.read(authNotifierProvider).value;
        if (value != null &&
            !value.maybeWhen(loading: () => true, orElse: () => false)) {
          return value;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await container.pump();
      }
      throw StateError('auth state did not settle within 3s');
    }

    test('attaches the stored access token as a Bearer header on API requests', () async {
      // Arrange
      final store = buildStore();
      final client = DioClient(tokenStore: store);

      // Act
      final response = await client.dio.get('/echo');

      // Assert — the real AuthInterceptor must put the stored token on the wire
      expect(response.statusCode, 200);
      expect(response.data['authorization'], 'Bearer access_old');
    });

    test('a burst of 401s triggers exactly one refresh and retries with the new token', () async {
      // Arrange — make the refresh slow enough that both 401s are in flight
      refreshDelayMs = 300;
      final store = buildStore();
      final client = DioClient(tokenStore: store);

      // Act
      final responses = await Future.wait(<Future<Response>>[
        client.dio.get(Endpoints.subscription),
        client.dio.get(Endpoints.subscription),
      ]);

      // Assert — one refresh, both requests retried with the rotated token
      expect(responses.map((r) => r.statusCode), <int>[200, 200]);
      expect(refreshCalls, 1);
      expect(
        seenAuthorization.where((h) => h == 'Bearer access_new').length,
        2,
        reason: 'both queued requests must retry with the refreshed token',
      );
      verify(() => store.saveTokenPair(any())).called(1);
    });

    test('a failed refresh clears stored tokens and surfaces the 401', () async {
      // Arrange
      refreshFails = true;
      final store = buildStore();
      final client = DioClient(tokenStore: store);

      // Act / Assert
      await expectLater(
        client.dio.get(Endpoints.subscription),
        throwsA(isA<DioException>()),
      );
      expect(refreshCalls, 1);
      verify(() => store.clearAll()).called(1);
    });

    test('a transport failure during refresh keeps the stored tokens', () async {
      // Arrange — the 401 is real, but the refresh request never gets an
      // answer (offline / connection reset).
      refreshNetworkDrop = true;
      final store = buildStore();
      final client = DioClient(tokenStore: store);

      // Act / Assert
      await expectLater(
        client.dio.get(Endpoints.subscription),
        throwsA(isA<DioException>()),
      );
      expect(refreshCalls, 1);
      verifyNever(() => store.clearAll());
    });

    test('session restore refreshes an expired token and reaches authenticated state', () async {
      // Arrange — the injected Dio throws 401 on /subscription; the real
      // refresh + re-validation round trip goes to the local test server.
      final store = buildStore();
      final dio = MockDio();
      final client = MockDioClient();
      when(() => client.dio).thenReturn(dio);
      when(() => client.tokenStore).thenReturn(store);
      final expired = DioException(
        requestOptions: RequestOptions(path: Endpoints.subscription),
        response: Response(
          statusCode: 401,
          requestOptions: RequestOptions(path: Endpoints.subscription),
        ),
      );
      when(() => dio.get(Endpoints.subscription)).thenThrow(expired);

      final container = ProviderContainer(overrides: [
        dioClientProvider.overrideWithValue(client),
        tokenStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(container.dispose);

      // Act — build() kicks off session restore automatically
      container.read(authNotifierProvider.notifier);
      final state = await waitForSettledState(container);

      // Assert
      expect(
        state.maybeWhen(
          authenticated: (tokens, user) => tokens.accessToken == 'access_new' && user.id == 42,
          orElse: () => false,
        ),
        isTrue,
        reason: 'expired access token must be refreshed before restoring the session',
      );
      expect(refreshCalls, 1);
      verify(() => store.saveTokenPair(any())).called(1);
      verifyNever(() => store.clearAll());
    });

    ConnectivityService buildConnectivity(
      StreamController<List<ConnectivityResult>> changes,
    ) {
      final connectivity = MockConnectivity();
      when(() => connectivity.onConnectivityChanged)
          .thenAnswer((_) => changes.stream);
      when(connectivity.checkConnectivity).thenAnswer(
        (_) async => <ConnectivityResult>[ConnectivityResult.none],
      );
      return ConnectivityService.internal(connectivity);
    }

    test('session restore keeps tokens when the refresh has no network', () async {
      // Arrange — the access token is rejected, then the refresh itself fails
      // at the transport layer instead of being refused.
      refreshNetworkDrop = true;
      final store = buildStore();
      final dio = MockDio();
      final client = MockDioClient();
      when(() => client.dio).thenReturn(dio);
      when(() => client.tokenStore).thenReturn(store);
      when(() => dio.get(Endpoints.subscription)).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: Endpoints.subscription),
          response: Response(
            statusCode: 401,
            requestOptions: RequestOptions(path: Endpoints.subscription),
          ),
        ),
      );

      final changes = StreamController<List<ConnectivityResult>>.broadcast();
      final service = buildConnectivity(changes);
      addTearDown(() {
        service.dispose();
        changes.close();
      });

      final container = ProviderContainer(overrides: [
        dioClientProvider.overrideWithValue(client),
        tokenStoreProvider.overrideWithValue(store),
        connectivityServiceProvider.overrideWithValue(service),
      ]);
      addTearDown(container.dispose);

      // Act
      container.read(authNotifierProvider.notifier);
      final state = await waitForSettledState(container);

      // Assert — no session claim, but the tokens survive for the next launch.
      expect(
        state.maybeWhen(offline: () => true, orElse: () => false),
        isTrue,
      );
      expect(refreshCalls, 1);
      verifyNever(() => store.clearAll());
    });

    test('offline restore keeps tokens and retries when the network returns',
        () async {
      // Arrange — cold start offline: no HTTP status at all, then a real
      // subscription answer once connectivity comes back.
      final store = buildStore();
      final dio = MockDio();
      final client = MockDioClient();
      when(() => client.dio).thenReturn(dio);
      when(() => client.tokenStore).thenReturn(store);
      var attempts = 0;
      when(() => dio.get(Endpoints.subscription)).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) {
          throw DioException(
            requestOptions: RequestOptions(path: Endpoints.subscription),
            type: DioExceptionType.connectionError,
            error: const SocketException('offline'),
          );
        }
        return Response<dynamic>(
          requestOptions: RequestOptions(path: Endpoints.subscription),
          statusCode: 200,
          data: <String, Object?>{
            'user': <String, Object?>{
              'id': 7,
              'telegramId': null,
              'email': 'offline@example.com',
            },
          },
        );
      });

      final changes = StreamController<List<ConnectivityResult>>.broadcast();
      final service = buildConnectivity(changes);
      addTearDown(() {
        service.dispose();
        changes.close();
      });

      final container = ProviderContainer(overrides: [
        dioClientProvider.overrideWithValue(client),
        tokenStoreProvider.overrideWithValue(store),
        connectivityServiceProvider.overrideWithValue(service),
      ]);
      addTearDown(container.dispose);

      // Act — build() kicks off the failing restore.
      container.read(authNotifierProvider.notifier);
      final offline = await waitForSettledState(container);

      // Assert — offline state, tokens intact, no refresh attempted.
      expect(offline.maybeWhen(offline: () => true, orElse: () => false), isTrue);
      expect(refreshCalls, 0);
      verifyNever(() => store.clearAll());

      // Network returns: the deferred restore retries by itself.
      changes.add(<ConnectivityResult>[ConnectivityResult.wifi]);
      final restored = await waitForState(
        container,
        (state) => state.maybeWhen(
          authenticated: (_, __) => true,
          orElse: () => false,
        ),
      );

      expect(
        restored.maybeWhen(authenticated: (_, user) => user.id, orElse: () => null),
        7,
      );
      verifyNever(() => store.clearAll());
    });

    test('session restore clears tokens and returns unauthenticated when refresh fails', () async {
      // Arrange
      refreshFails = true;
      final store = buildStore();
      final dio = MockDio();
      final client = MockDioClient();
      when(() => client.dio).thenReturn(dio);
      when(() => client.tokenStore).thenReturn(store);
      final expired = DioException(
        requestOptions: RequestOptions(path: Endpoints.subscription),
        response: Response(
          statusCode: 401,
          requestOptions: RequestOptions(path: Endpoints.subscription),
        ),
      );
      when(() => dio.get(Endpoints.subscription)).thenThrow(expired);

      final container = ProviderContainer(overrides: [
        dioClientProvider.overrideWithValue(client),
        tokenStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(container.dispose);

      // Act
      container.read(authNotifierProvider.notifier);
      final state = await waitForSettledState(container);

      // Assert — invalid credentials must never leave a usable session
      expect(
        state.maybeWhen(unauthenticated: () => true, orElse: () => false),
        isTrue,
      );
      expect(refreshCalls, 1);
      verify(() => store.clearAll()).called(1);
    });
  });
}
