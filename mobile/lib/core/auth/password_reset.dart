import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/api/endpoints.dart';
import 'package:mobile/core/auth/auth_notifier.dart' show dioClientProvider;

/// Outcome of asking the backend to send a reset link.
enum PasswordResetRequestOutcome {
  /// The backend accepted the address and sent a link (or reported success).
  sent,

  /// No account exists for this email (the backend answers 404 honestly).
  noAccount,

  /// Too many attempts; the backend supplies a cooldown in seconds.
  rateLimited,

  /// The request never reached the server.
  network,

  /// Any other failure (validation, mail transport, server fault).
  failed,
}

/// Outcome of redeeming a reset token with a new password.
enum PasswordResetConfirmOutcome {
  /// The password was rotated; the user signs in with it.
  done,

  /// The token is malformed or unknown.
  invalidToken,

  /// The token was already redeemed.
  usedToken,

  /// The token is past its one-hour lifetime.
  expiredToken,

  /// The request never reached the server.
  network,

  /// Any other failure.
  failed,
}

/// Fixed Russian copy for a reset-link request. Only these strings are ever
/// shown; a Dio or provider message is never interpolated.
String passwordResetRequestMessage(
  PasswordResetRequestOutcome outcome, {
  int? retryAfterSec,
}) {
  switch (outcome) {
    case PasswordResetRequestOutcome.sent:
      return 'Письмо со ссылкой для сброса пароля отправлено. Проверьте почту';
    case PasswordResetRequestOutcome.noAccount:
      return 'Аккаунт с таким email не найден';
    case PasswordResetRequestOutcome.rateLimited:
      if (retryAfterSec != null && retryAfterSec > 0) {
        return 'Слишком много попыток. Попробуйте через $retryAfterSec сек';
      }
      return 'Слишком много попыток. Попробуйте позже';
    case PasswordResetRequestOutcome.network:
      return 'Нет соединения. Повторите';
    case PasswordResetRequestOutcome.failed:
      return 'Не удалось отправить письмо. Повторите';
  }
}

/// Fixed Russian copy for a reset confirmation.
String passwordResetConfirmMessage(PasswordResetConfirmOutcome outcome) {
  switch (outcome) {
    case PasswordResetConfirmOutcome.done:
      return 'Пароль изменён. Войдите с новым паролем';
    case PasswordResetConfirmOutcome.invalidToken:
      return 'Ссылка недействительна. Запросите новую';
    case PasswordResetConfirmOutcome.usedToken:
      return 'Ссылка уже использована. Запросите новую';
    case PasswordResetConfirmOutcome.expiredToken:
      return 'Срок действия ссылки истёк. Запросите новую';
    case PasswordResetConfirmOutcome.network:
      return 'Нет соединения. Повторите';
    case PasswordResetConfirmOutcome.failed:
      return 'Не удалось изменить пароль. Повторите';
  }
}

/// Result of a reset-link request: the outcome plus the server cooldown.
class PasswordResetRequestResult {
  /// Creates a result for [outcome], optionally with a cooldown.
  const PasswordResetRequestResult(this.outcome, {this.retryAfterSec});

  /// What the backend answered.
  final PasswordResetRequestOutcome outcome;

  /// Seconds the server asked the client to wait (429 only).
  final int? retryAfterSec;

  /// `true` only when the backend accepted the address.
  bool get isSent => outcome == PasswordResetRequestOutcome.sent;
}

/// The issued reset token shape: 32 random bytes, hex-encoded.
final RegExp _resetTokenPattern = RegExp(r'^[0-9a-f]{64}$');

/// Extracts and validates the reset token from a pasted link or bare token.
///
/// The mail link is `${APP_BASE_URL}/reset/confirm?token=<hex>`; deep links
/// need universal links, so the user may paste the whole URL. Returns the
/// normalized 64-hex token, or `null` when the input carries none.
String? normalizeResetToken(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return null;

  if (value.contains('token=')) {
    final uri = Uri.tryParse(value);
    final fromQuery = uri?.queryParameters['token'];
    if (fromQuery != null && fromQuery.isNotEmpty) {
      value = fromQuery;
    } else {
      value = value.substring(value.indexOf('token=') + 'token='.length);
      final amp = value.indexOf('&');
      if (amp >= 0) value = value.substring(0, amp);
      value = Uri.decodeComponent(value);
    }
  }

  value = value.trim().toLowerCase();
  return _resetTokenPattern.hasMatch(value) ? value : null;
}

/// Calls the public password-reset endpoints.
///
/// Deliberately separate from `AuthNotifier`: a reset happens while signed out,
/// so it must not touch the global auth state or the router redirect.
class PasswordResetService {
  /// Creates the service over the shared Dio instance.
  PasswordResetService({required Dio dio}) : _dio = dio;

  final Dio _dio;

  /// Asks the backend to mail a reset link to [email].
  Future<PasswordResetRequestResult> request(String email) async {
    try {
      final response = await _dio.post(
        Endpoints.passwordResetRequest,
        data: {'email': email},
      );
      if (response.statusCode == 200) {
        return const PasswordResetRequestResult(
          PasswordResetRequestOutcome.sent,
        );
      }
      return const PasswordResetRequestResult(
        PasswordResetRequestOutcome.failed,
      );
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == null) {
        return const PasswordResetRequestResult(
          PasswordResetRequestOutcome.network,
        );
      }
      switch (status) {
        case 404:
          return const PasswordResetRequestResult(
            PasswordResetRequestOutcome.noAccount,
          );
        case 429:
          return PasswordResetRequestResult(
            PasswordResetRequestOutcome.rateLimited,
            retryAfterSec: _retryAfterSec(error.response?.data),
          );
        default:
          return const PasswordResetRequestResult(
            PasswordResetRequestOutcome.failed,
          );
      }
    } on Object {
      return const PasswordResetRequestResult(
        PasswordResetRequestOutcome.failed,
      );
    }
  }

  /// Redeems [token] and rotates the account password to [newPassword].
  Future<PasswordResetConfirmOutcome> confirm({
    required String token,
    required String newPassword,
  }) async {
    try {
      final response = await _dio.post(
        Endpoints.passwordResetConfirm,
        data: {'token': token, 'newPassword': newPassword},
      );
      if (response.statusCode == 200) {
        return PasswordResetConfirmOutcome.done;
      }
      return PasswordResetConfirmOutcome.failed;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == null) {
        return PasswordResetConfirmOutcome.network;
      }
      if (status == 400) {
        switch (_errorCode(error.response?.data)) {
          case 'reset_invalid':
            return PasswordResetConfirmOutcome.invalidToken;
          case 'reset_used':
            return PasswordResetConfirmOutcome.usedToken;
          case 'reset_expired':
            return PasswordResetConfirmOutcome.expiredToken;
        }
      }
      return PasswordResetConfirmOutcome.failed;
    } on Object {
      return PasswordResetConfirmOutcome.failed;
    }
  }

  /// Reads `retryAfterSec` from a 429 body without trusting its shape.
  static int? _retryAfterSec(Object? data) {
    if (data is Map) {
      final value = data['retryAfterSec'];
      if (value is num && value > 0) return value.toInt();
    }
    return null;
  }

  /// Reads the typed `error` code from a response body.
  static String? _errorCode(Object? data) {
    if (data is Map) {
      final value = data['error'];
      if (value is String) return value;
    }
    return null;
  }
}

/// Riverpod provider for [PasswordResetService].
final Provider<PasswordResetService> passwordResetServiceProvider =
    Provider<PasswordResetService>((ref) {
  return PasswordResetService(dio: ref.watch(dioClientProvider).dio);
});
