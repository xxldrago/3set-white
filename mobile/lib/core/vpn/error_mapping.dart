import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../app/theme.dart" show AppTheme;
import "../../features/auth/widgets/error_toast.dart"
    show ErrorToastService;
import "../../utils/logger.dart";

/// Stable codes allowed to cross from native/BFF boundaries into the FSM (D-19).
///
/// Every value maps to one fixed Russian string; no raw libbox, Android, iOS,
/// config, link, token or fd text is ever carried in this vocabulary.
enum ErrorCode {
  /// OS VPN consent was denied; toast carries a «Повторить» action.
  permissionDenied("permission_denied"),
  /// Consent was revoked during an active tunnel (D-11).
  revoked("revoked"),
  /// Access token/auth gate failed.
  authFailed("auth_failed"),
  /// Backend reported no owned, active key.
  noActiveKey("no_active_key"),
  /// Selected server is unreachable.
  unreachable("unreachable"),
  /// Backend config was missing or malformed.
  configInvalid("config_invalid"),
  /// The platform cannot open a tunnel at all: macOS needs an Apple-approved
  /// NetworkExtension entitlement, which this build does not have.
  vpnUnsupported("vpn_unsupported"),
  /// Native core stopped unexpectedly (backoff input for plan 06).
  coreStopped("core_stopped"),
  /// User cancelled a connecting attempt.
  cancelled("cancelled"),
  /// Network changed (reconnect toast; trigger wired in plan 06).
  networkChanged("network_changed"),
  /// Always-on kill switch notice (D-12).
  killSwitchNotice("kill_switch_notice"),
  /// Captive Wi-Fi intercepted the tunnel probe (D-02/D-03); the FSM wraps
  /// this fixed copy with a real «Повторить» action and disconnects to idle.
  captivePortal("captive_portal");

  /// Creates a code with its stable wire value.
  const ErrorCode(this.wire);

  /// Machine-readable value sent to logs and the FSM.
  final String wire;
}

/// Maps any stable wire code to the vocabulary, fail-closed to config error.
ErrorCode errorCodeFrom(String code) => ErrorCode.values.firstWhere(
  (candidate) => candidate.wire == code,
  orElse: () => ErrorCode.configInvalid,
);

/// A fixed RU toast with an optional «Повторить» action flag.
class ErrorToast {
  /// Creates a toast from [message], its [retry] flag and optional real [action].
  /// [warning] adds the prototype's 3 px amber status rail for warning states.
  const ErrorToast(
    this.message, {
    this.retry = false,
    this.action,
    this.warning = false,
  });

  /// Exact locked Russian copy from 20-CONTEXT §specifics.
  final String message;

  /// Whether the UI must offer a «Повторить» action (permission denials).
  final bool retry;

  /// The real retry callback supplied by the FSM (IN-01). Null only for toasts
  /// whose panel button already offers recovery.
  final VoidCallback? action;

  /// True only for the locked warning state (captive portal). The renderer
  /// paints a frozen amber status rail instead of a generic neutral surface.
  final bool warning;
}

/// Stable code → exact locked RU toast (D-12/D-19).
///
/// This function is the ONLY place user-visible error copy is produced. It
/// never accepts an exception, config fragment or platform message.
ErrorToast errorToastFor(ErrorCode code) => switch (code) {
  ErrorCode.permissionDenied => const ErrorToast(
    "Нужно разрешение VPN",
    retry: true,
  ),
  ErrorCode.revoked => const ErrorToast(
    "Нужно разрешение VPN",
    retry: true,
  ),
  ErrorCode.authFailed => const ErrorToast("Нет активного ключа"),
  ErrorCode.noActiveKey => const ErrorToast("Нет активного ключа"),
  ErrorCode.unreachable => const ErrorToast("Сервер недоступен"),
  ErrorCode.configInvalid => const ErrorToast(
    "Не удалось подготовить подключение",
  ),
  ErrorCode.vpnUnsupported => const ErrorToast(
    "VPN на macOS требует NetworkExtension — Apple его не одобрила",
  ),
  ErrorCode.coreStopped => const ErrorToast(
    "VPN остановлен, попробуйте снова",
  ),
  ErrorCode.cancelled => const ErrorToast("Подключение отменено"),
  ErrorCode.networkChanged => const ErrorToast(
    "Сеть изменена — переподключение",
  ),
  ErrorCode.killSwitchNotice => const ErrorToast(
    "Kill switch: трафик вне VPN заблокирован",
  ),
  // Locked D-02/D-03 copy. The retry flag/action are supplied by the guarded
  // FSM branch (it owns the real retry callback), so no raw text is passed.
  ErrorCode.captivePortal => const ErrorToast(
    "Авторизуйтесь в Wi-Fi",
    warning: true,
  ),
};

/// Fixed Russian retry copy, built ONLY from a bounded numeric second count.
///
/// Co-located with [errorToastFor] so all user-visible copy still comes from
/// this one module. No provider message, header string, link, token or raw
/// body is accepted — the interval is rendered from the number alone.
ErrorToast retryAfterToast(int seconds) {
  final bounded = seconds < 0 ? 0 : (seconds > 60 ? 60 : seconds);
  return ErrorToast("Повторить через $bounded с", retry: true);
}

/// Builds the only structured error-log payload allowed (D-19).
///
/// Exactly `{code, state, durationMs}` — no exception text, config, link,
/// token, fd or raw provider message can reach this map.
Map<String, Object?> connectionErrorFields(
  ErrorCode code,
  String state, {
  int durationMs = 0,
}) =>
    <String, Object?>{
      "code": code.wire,
      "state": state,
      "durationMs": durationMs,
    };

/// Sink for user-visible connection toasts; overridden in unit tests.
typedef ConnectionToastSink = void Function(ErrorToast toast);

/// Default sink renders on the app's global ScaffoldMessenger key.
void _showConnectionToast(ErrorToast toast) {
  final messenger = ErrorToastService.scaffoldMessengerKey.currentState;
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      // 23-UI-REVIEW: warning states get the prototype's 3 px amber status
      // rail on the same dark surface; ordinary errors keep the plain copy.
      content: toast.warning
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(width: 3, height: 24, color: AppTheme.amber),
                const SizedBox(width: 12),
                Flexible(child: Text(toast.message)),
              ],
            )
          : Text(toast.message),
      behavior: SnackBarBehavior.floating,
      action: toast.retry
          ? SnackBarAction(
              label: "Повторить",
              // IN-01: the button must actually retry the failed action, not
              // just dismiss itself. The FSM supplies the real callback.
              onPressed: () {
                messenger.hideCurrentSnackBar();
                toast.action?.call();
              },
            )
          : null,
    ),
  );
}

/// Default toast provider; plan 07 may replace the surface without changing
/// the stable-code → fixed-copy mapping.
final Provider<ConnectionToastSink> connectionToastProvider =
    Provider<ConnectionToastSink>((ref) => _showConnectionToast);

/// Sink for structured connection error logs; overridden in unit tests.
typedef ConnectionErrorLogSink = void Function(Map<String, Object?> fields);

/// Default error log sink via `createLogger('ConnectionNotifier')`.
final Provider<ConnectionErrorLogSink> connectionErrorLogProvider =
    Provider<ConnectionErrorLogSink>((ref) {
  final logger = createLogger("ConnectionNotifier");
  return (fields) =>
      logger.logStructured(LogLevel.info, "connection_error", fields);
});
