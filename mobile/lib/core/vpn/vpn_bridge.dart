import "dart:async";
import "dart:ffi" as ffi;
import "dart:io";

import "package:ffi/ffi.dart";

import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../utils/logger.dart";
import "../ping/generated/libbox_bindings.dart";
import "../ping/libbox_core.dart";
import "linux_vpn_bridge.dart";
import "windows_vpn_bridge.dart";

/// Name of the single Flutter ↔ Kotlin VPN method channel.
const String vpnMethodChannel = "com.u3set.mobile/vpn";

/// Stable, safe error code raised by the VPN bridge.
///
/// The raw platform message is deliberately discarded: it may contain a TUN
/// fd, configuration fragments or other provider text. Only a small set of
/// codes is ever surfaced to the connection FSM (D-19).
class VpnBridgeException implements Exception {
  /// Creates an exception carrying one stable [code].
  const VpnBridgeException(this.code);

  /// Stable machine-readable code, e.g. `permission_denied` or `revoked`.
  final String code;

  @override
  String toString() => "VpnBridgeException: $code";
}

/// An asynchronous notification from the native side.
class VpnBridgeEvent {
  /// Creates an event with a stable [code].
  const VpnBridgeEvent(this.code);

  /// `revoked` (OS consent removed), `disconnect` (notification action) or
  /// `core_stopped` (native tunnel died without a user-initiated stop).
  final String code;
}

/// Structured log sink for the bridge; testable without printing secrets.
typedef VpnBridgeLog = void Function(
  String event,
  Map<String, Object?> fields,
);

/// Minimal libbox surface used by the VPN bridge, injectable in unit tests.
abstract interface class VpnCore {
  /// Hands a real OS TUN [fd] and the ready config to the shim.
  Future<void> startWithTun(int fd, String configJson);

  /// Stops the shim; callers await this before entering FSM `idle`.
  Future<void> stop();

  /// Reads live traffic counters; zero when unavailable.
  Future<TrafficSnapshot> traffic();
}

/// Optional capability of a core that can hand native socket-protection
/// requests back to the platform (WR-02). Kept separate from [VpnCore] so
/// unit-test fakes need no platform surface.
abstract interface class VpnProtectCapable {
  /// Installs [protect] as the native → platform protection callback.
  void attachProtect(Future<bool> Function(int) protect);
}

/// Adapts the serialized 20-02 singleton to [VpnCore].
class LibboxVpnCore implements VpnCore, VpnProtectCapable {
  /// Creates an adapter over [core], defaulting to the process singleton.
  LibboxVpnCore([LibboxPingCore? core])
      : _core = core ?? LibboxPingCore.instance;

  final LibboxPingCore _core;
  Future<bool> Function(int)? _protect;

  @override
  void attachProtect(Future<bool> Function(int) protect) => _protect = protect;

  @override
  Future<void> startWithTun(int fd, String configJson) async {
    final protect = _protect;
    if (protect != null) {
      // The native dialer cannot await a MethodChannel reply, so acknowledge
      // the fd synchronously and dispatch the real protect to the platform.
      _core.installProtectHandler((int fd) {
        unawaited(protect(fd).catchError((Object _) => false));
        return true;
      });
    }
    await _core.startWithTun(fd, configJson);
  }


  @override
  Future<void> stop() => _core.stop();

  @override
  Future<TrafficSnapshot> traffic() => _core.traffic();
}

/// Minimal method-channel surface, injectable so tests need no Flutter engine.
abstract interface class VpnChannel {
  /// Invokes a native method and returns its opaque result.
  Future<Object?> invoke(String method, [Object? arguments]);

  /// Installs (or clears, with `null`) the native → Dart event handler.
  void setCallHandler(
    Future<Object?> Function(String method, Object? arguments)? handler,
  );
}

/// Production [VpnChannel] backed by Flutter's [MethodChannel].
class MethodVpnChannel implements VpnChannel {
  /// Creates a channel adapter; the name is fixed by [vpnMethodChannel].
  MethodVpnChannel([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel(vpnMethodChannel);

  final MethodChannel _channel;

  @override
  Future<Object?> invoke(String method, [Object? arguments]) =>
      _channel.invokeMethod<Object?>(method, arguments);

  @override
  void setCallHandler(
    Future<Object?> Function(String method, Object? arguments)? handler,
  ) {
    _channel.setMethodCallHandler(
      handler == null
          ? null
          : (MethodCall call) => handler(call.method, call.arguments),
    );
  }
}

/// Platform facade used by the connection FSM (D-06/D-10/D-11/D-14).
///
/// The TUN fd is an opaque integer: it is handed straight from the platform
/// reply to [VpnCore.startWithTun] and is never stored, serialized or logged.
abstract interface class VpnBridge {
  /// Completes when the OS has granted VPN consent; throws `permission_denied`.
  Future<void> prepare();

  /// Starts the tunnel with the backend-built [configJson].
  Future<void> start(String configJson);

  /// Stops the shim *then* the platform; awaited before the FSM reaches idle.
  Future<void> stop();

  /// Reads live traffic counters from libbox.
  Future<TrafficSnapshot> traffic();

  /// Protects one native outbound socket from the tunnel's own routes.
  Future<bool> protect(int fd);

  /// Native → FSM events: `revoked`, `disconnect` and `core_stopped`.
  Stream<VpnBridgeEvent> get events;

  /// Releases the channel handler and the event stream.
  void dispose();
}

/// [VpnBridge] implementation over `com.u3set.mobile/vpn`.
class MethodChannelVpnBridge implements VpnBridge {
  /// Creates a bridge with injectable platform/core/log seams for tests.
  MethodChannelVpnBridge({
    VpnChannel? channel,
    VpnCore? core,
    VpnBridgeLog? log,
    bool? tunnelSupported,
  })  : _channel = channel ?? MethodVpnChannel(),
        _core = core ?? LibboxVpnCore(),
        _tunnelSupported = tunnelSupported ?? !Platform.isMacOS,
        _log = log ?? _structuredLog {
    _channel.setCallHandler(_onNativeEvent);
    // WR-02: the production core is the only one that can install the native
    // protection hook; injectable fakes stay inert unless they opt in.
    if (_core case final VpnProtectCapable capable) {
      capable.attachProtect(_protectSocket);
    }
  }

  final VpnChannel _channel;
  final VpnCore _core;

  /// Whether this platform can open a tunnel at all. False on macOS: it has
  /// no native VPN channel yet (it also needs the `packet-tunnel-provider`
  /// NetworkExtension entitlement from Apple). Windows does not use this class:
  /// [vpnBridgeProvider] returns [WindowsVpnBridge] there.
  final bool _tunnelSupported;

  final VpnBridgeLog _log;
  final StreamController<VpnBridgeEvent> _events =
      StreamController<VpnBridgeEvent>.broadcast();

  @override
  Stream<VpnBridgeEvent> get events => _events.stream;

  Future<Object?> _onNativeEvent(String method, Object? arguments) async {
    switch (method) {
      case "onRevoked":
        _events.add(const VpnBridgeEvent("revoked"));
      case "onDisconnect":
        _events.add(const VpnBridgeEvent("disconnect"));
      case "onCoreStopped":
        // Real native service-death/status-loss signal (D-18). It is the ONLY
        // producer of the `core_stopped` FSM input; never simulated in Dart.
        _events.add(const VpnBridgeEvent("core_stopped"));
    }
    return null;
  }

  @override
  Future<void> prepare() async {
    _requireTunnelSupport();
    final granted = await _invoke("prepare");
    if (granted != true) {
      throw const VpnBridgeException("permission_denied");
    }
    _log("prepare", <String, Object?>{"granted": true});
  }

  @override
  Future<void> start(String configJson) async {
    _requireTunnelSupport();
    try {
      final response = await _channel.invoke("start");
      if (response is! Map<Object?, Object?> || response["fd"] is! int) {
        throw const VpnBridgeException("config_invalid");
      }
      // The fd is consumed immediately and never persisted or logged.
      final fd = response["fd"]! as int;
      // Bridge real interface state (Kotlin NetworkInterface) into sing-box so
      // it can pick a default uplink; Android blocks Go from reading it.
      await _pushNetworkInterfaces();
      await _core.startWithTun(fd, configJson);
      _log("start", <String, Object?>{"result": "tunnel_up"});
    } on PlatformException catch (error) {
      throw VpnBridgeException(_safeCode(error.code));
    } on Object {
      // LibboxConfigException / LibboxUnavailableException (and any future
      // core failure) must never escape raw: the FSM only knows stable codes.
      throw const VpnBridgeException("config_invalid");
    }
  }

  @override
  Future<void> stop() async {
    // Stop the core first: closing the fd while libbox still runs would
    // leave an orphan tunnel (D-14). A failed start can leave the OS
    // interface registered while the core never came up, so the platform
    // teardown still runs when the core stop itself fails; the core failure
    // is surfaced afterwards so the FSM never fakes an idle tunnel.
    Object? coreFailure;
    try {
      await _core.stop();
    } on Object catch (error) {
      coreFailure = error;
    }
    try {
      await _channel.invoke("stop");
    } on PlatformException catch (error) {
      throw VpnBridgeException(_safeCode(error.code));
    } on Object {
      throw const VpnBridgeException("core_stopped");
    }
    if (coreFailure != null) {
      throw const VpnBridgeException("core_stopped");
    }
    _log("stop", <String, Object?>{"result": "tunnel_down"});
  }

  @override
  Future<TrafficSnapshot> traffic() => _core.traffic();

  @override
  Future<bool> protect(int fd) async {
    final result = await _invoke("protect", <String, Object?>{"fd": fd});
    return result == true;
  }

  /// Native protection hook installed into the core (WR-02). The platform
  /// reply is asynchronous, so the immediate return acknowledges the handoff
  /// while the real `protect(fd)` call is dispatched to the live VpnService;
  /// a failed reply is surfaced only as a safe structured log (no fd logged).
  Future<bool> _protectSocket(int fd) async {
    try {
      final ok = await protect(fd);
      if (!ok) {
        _log("protect", <String, Object?>{"result": "failed"});
      }
      return ok;
    } on Object {
      _log("protect", <String, Object?>{"result": "failed"});
      return false;
    }
  }


  /// Pulls platform `NetworkInterface` data and pushes it to the shim. No
  /// secrets. Android uses `libboxshim.so`; iOS uses `DynamicLibrary.process()`
  /// (the shim is already loaded in-process) with a `networkInterfaces` channel.
  Future<void> _pushNetworkInterfaces() async {
    final bool android = Platform.isAndroid;
    final bool ios = Platform.isIOS;
    if (!android && !ios) return;
    try {
      final raw = await _channel.invoke("networkInterfaces");
      if (raw is! String) return;
      final lib = android
          ? ffi.DynamicLibrary.open("libboxshim.so")
          : ffi.DynamicLibrary.process();
      final pointer = raw.toNativeUtf8();
      try {
        // Generated ffigen binding (libbox_set_network_interfaces).
        LibboxBindings(lib).libbox_set_network_interfaces(pointer.cast<ffi.Char>());
      } finally {
        malloc.free(pointer);
      }
    } on Object {
      // Interface bridging is best-effort; sing-box still gets `hijack` + protect.
    }
  }

  @override
  void dispose() {
    _channel.setCallHandler(null);
    _events.close();
  }

  Future<Object?> _invoke(String method, [Object? arguments]) async {
    try {
      return await _channel.invoke(method, arguments);
    } on PlatformException catch (error) {
      throw VpnBridgeException(_safeCode(error.code));
    }
  }

  /// macOS reports a dedicated code so the FSM shows the NetworkExtension
  /// notice instead of the generic «не удалось подготовить подключение».
  void _requireTunnelSupport() {
    if (!_tunnelSupported) {
      throw const VpnBridgeException("vpn_unsupported");
    }
  }

  /// Only a fixed vocabulary crosses into the FSM; no raw platform text.
  String _safeCode(String code) {
    const allowed = <String>{
      "permission_denied",
      "revoked",
      "core_stopped",
      "config_invalid",
      "unreachable",
    };
    return allowed.contains(code) ? code : "config_invalid";
  }

  static void _structuredLog(String event, Map<String, Object?> fields) {
    createLogger("VpnBridge").logStructured(
      LogLevel.info,
      event,
      fields,
    );
  }
}

/// Injectable bridge provider used by the connection FSM (plan 05).
final Provider<VpnBridge> vpnBridgeProvider = Provider<VpnBridge>((ref) {
  // Neither Windows nor Linux has a method channel: a privileged service owns
  // the TUN adapter, so the app talks to that service instead.
  final bridge = Platform.isWindows
      ? WindowsVpnBridge()
      : Platform.isLinux
      ? LinuxVpnBridge()
      : MethodChannelVpnBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});
