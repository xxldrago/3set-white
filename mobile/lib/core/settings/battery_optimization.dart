// 23.4 / T-23-09: single-shot Android battery-optimization exemption request.
//
// The OS dialog belongs to Android. This module exposes exactly ONE additive
// stable-code method on the existing VPN channel behind an injectable caller,
// plus a fixed Russian explanation with no account data. The single-shot guard
// claims the attempt before awaiting, so repeated or concurrent calls cannot
// stack OS dialogs. No fd, config, token, link, account value or raw platform
// message crosses this boundary — only one stable result code does. Tunnel,
// FSM, network-change and always-on kill-switch behaviour is untouched.
import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../vpn/vpn_bridge.dart" show vpnMethodChannel;

/// Fixed, account-free explanation shown before the OS dialog is requested.
const String batteryOptimizationExplanation =
    "Для стабильной работы VPN в фоне разрешите игнорировать оптимизацию батареи в настройках Android.";

/// Stable result codes. A raw platform message is never returned or logged.
const String batteryGranted = "granted";
const String batteryRequested = "requested";
const String batteryAlreadyRequested = "already_requested";
const String batteryUnavailable = "unavailable";

/// Frozen, account-free settings-row copy. Only the stable codes above may
/// select one of these strings; no platform message, link, token or config
/// fragment is ever rendered (WR-01 / UI blocker 1).
const String batteryOptimizationTitle = "Оптимизация батареи";
const String batteryStatusInitial = "Запрос не отправлялся";
const String batteryStatusGranted = "Ограничения батареи отключены";
const String batteryStatusRequested = "Запрос отправлен — проверьте Android";
const String batteryStatusAlreadyRequested = "Запрос уже отправлен";
const String batteryStatusUnavailable = "Недоступно на этом устройстве";

/// Maps ONLY the four stable requester codes to frozen RU status copy.
/// An unexpected value fails closed to the neutral unavailable notice, so a
/// raw platform string can never reach a user-visible row.
String batteryStatusText(String code) => switch (code) {
      batteryGranted => batteryStatusGranted,
      batteryRequested => batteryStatusRequested,
      batteryAlreadyRequested => batteryStatusAlreadyRequested,
      batteryUnavailable => batteryStatusUnavailable,
      _ => batteryStatusUnavailable,
    };

/// The single additive native method (mirrors VpnMethodChannel.kt).
const String requestIgnoreBatteryOptimizationsMethod =
    "requestIgnoreBatteryOptimizations";

/// Injectable channel caller; returns exactly one stable result code.
typedef BatteryOptimizationCaller = Future<String> Function();

/// Production caller over the existing `com.u3set.mobile/vpn` channel.
///
/// Any platform exception or unexpected value degrades to a stable code; the
/// raw message (which could carry platform text) is deliberately discarded.
final Provider<BatteryOptimizationCaller> batteryOptimizationCallerProvider =
    Provider<BatteryOptimizationCaller>((ref) {
  return () async {
    try {
      final Object? result = await const MethodChannel(vpnMethodChannel)
          .invokeMethod<Object?>(requestIgnoreBatteryOptimizationsMethod);
      if (result == batteryGranted ||
          result == batteryRequested ||
          result == batteryUnavailable) {
        return result as String;
      }
      return batteryUnavailable;
    } on Object catch (_) {
      return batteryUnavailable;
    }
  };
});

/// One-shot requester: repeated or concurrent calls cannot stack the dialog.
class BatteryOptimizationRequester {
  BatteryOptimizationRequester(this._caller);

  final BatteryOptimizationCaller _caller;

  bool _requested = false;
  bool get hasRequested => _requested;

  /// Requests the OS exemption at most once per requester instance.
  Future<String> request() async {
    if (_requested) return batteryAlreadyRequested;
    // Claim BEFORE awaiting so a concurrent second call cannot stack a dialog.
    _requested = true;
    final result = await _caller();
    // Defense in depth: only the stable native vocabulary may cross outward.
    if (result == batteryGranted ||
        result == batteryRequested ||
        result == batteryUnavailable) {
      return result;
    }
    return batteryUnavailable;
  }
}

/// App-wide requester built from the injectable caller seam.
final Provider<BatteryOptimizationRequester>
    batteryOptimizationRequesterProvider =
    Provider<BatteryOptimizationRequester>((ref) {
  return BatteryOptimizationRequester(
    ref.read(batteryOptimizationCallerProvider),
  );
});
