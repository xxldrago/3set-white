import "dart:async";
import "dart:convert";
import "dart:ffi" as ffi;

import "generated/libbox_bindings.dart";
import "libbox_worker.dart";

/// Thrown when the native libbox shim cannot be loaded or used.
class LibboxUnavailableException implements Exception {
  /// Creates an exception describing why libbox is unavailable.
  const LibboxUnavailableException(this.message);

  /// Human-readable description of the failure.
  final String message;

  @override
  String toString() => "LibboxUnavailableException: $message";
}

/// Thrown when sing-box rejects the generated configuration.
///
/// The raw libbox error is deliberately discarded: it can echo configuration
/// fragments, and configuration contains outbound secrets.
class LibboxConfigException implements Exception {
  /// Creates an exception with a safe, generic [message].
  const LibboxConfigException(this.message);

  /// Human-readable description of the failure.
  final String message;

  @override
  String toString() => "LibboxConfigException: $message";
}

/// Result of one libbox URLTest against a real outbound.
class LibboxUrltestResult {
  /// Creates a URLTest result.
  const LibboxUrltestResult({required this.online, required this.rttMs});

  /// Whether the outbound answered the `generate_204` probe.
  final bool online;

  /// Round-trip time in milliseconds; zero when offline or without history.
  final int rttMs;
}

/// Live traffic totals reported by libbox for the current tunnel session.
///
/// Values come from libbox `StatusMessage` (`DownlinkTotal` / `UplinkTotal` /
/// `TrafficAvailable`) through `libbox_traffic()`. No value is simulated.
class TrafficSnapshot {
  /// Creates a snapshot from live libbox counters.
  const TrafficSnapshot({
    required this.down,
    required this.up,
    required this.available,
  });

  /// Zero snapshot used when libbox has no live counters.
  const TrafficSnapshot.zero() : down = 0, up = 0, available = false;

  /// Total downloaded bytes for the session.
  final int down;

  /// Total uploaded bytes for the session.
  final int up;

  /// Whether libbox reported live counters for this session.
  final bool available;

  @override
  String toString() =>
      "TrafficSnapshot(down: $down, up: $up, available: $available)";
}

/// Decodes the raw `libbox_traffic()` JSON into a safe [TrafficSnapshot].
///
/// `available:false`, malformed payloads and non-int counters yield zeros so
/// no fabricated bytes ever reach the Connected Panel (plan 07).
TrafficSnapshot decodeTrafficSnapshot(String raw) {
  if (raw.isEmpty) {
    return const TrafficSnapshot.zero();
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on Object {
    return const TrafficSnapshot.zero();
  }
  if (decoded is! Map<String, dynamic> || decoded["available"] != true) {
    return const TrafficSnapshot.zero();
  }
  final down = decoded["down"];
  final up = decoded["up"];
  return TrafficSnapshot(
    down: down is int ? down : 0,
    up: up is int ? up : 0,
    available: true,
  );
}

/// Optional capability of a client that knows the process-global tunnel state.
///
/// Kept separate from [LibboxPingClient] so existing test doubles stay valid;
/// a client without it is treated as "no tunnel".
abstract interface class LibboxTunnelAware {
  /// Whether a live TUN session owns the process-global libbox service.
  bool get tunnelActive;
}

/// Minimal native seam for [LibboxPingCore.traffic], injectable in unit tests.
/// Production never sets it; the real binding reads `libbox_traffic()`.
abstract class LibboxTrafficBridge {
  /// Creates a native-seam bridge.
  const LibboxTrafficBridge();

  /// Returns the raw JSON string the native shim would return.
  Future<String> readTrafficJson();
}

bool Function(int)? _protectSink;

ffi.NativeCallable<ffi.Void Function(ffi.Int32)>? _protectCallable;

/// Native → Dart protect request; runs on this isolate's event loop.
///
/// `NativeCallable.listener` is the only FFI shape that may be entered from a
/// Go dial goroutine: it posts the fd to the isolate instead of entering it
/// from a foreign thread, then the dial waits for `libbox_protect_complete`.
void _onProtectRequest(int fd) {
  final protect = _protectSink;
  var ok = false;
  if (protect != null) {
    try {
      ok = protect(fd);
    } on Object {
      // A failed protection fails the dial natively; nothing is logged.
      ok = false;
    }
  }
  LibboxBindings(openShimLibrary()).libbox_protect_complete(fd, ok ? 1 : 0);
}

/// Registers the native protect callback once, on this root isolate.
void _registerProtect() {
  if (_protectCallable != null) return;
  final callable = ffi.NativeCallable<ffi.Void Function(ffi.Int32)>.listener(
    _onProtectRequest,
  );
  _protectCallable = callable;
  LibboxBindings(openShimLibrary()).libbox_register_protect_handler(
    callable.nativeFunction.cast<ffi.Void>(),
  );
}

/// Client of the long-lived libbox worker isolate.
///
/// The worker owns `libbox_setup`, validation, start (no-TUN and TUN),
/// URLTest, traffic counters and stop on one isolate thread, so none of those
/// blocking native calls ever runs on the Flutter platform thread. This class
/// keeps the process-wide seam used by the ping service and the VPN bridge.
class LibboxPingCore {
  LibboxPingCore._();

  /// Process-wide singleton.
  static final LibboxPingCore instance = LibboxPingCore._();

  LibboxWorker? _worker;
  Future<void>? _initFuture;
  bool _started = false;
  bool _tunnelActive = false;
  bool Function(int)? _platformProtect;
  Future<void> _tail = Future<void>.value();

  /// Test-only traffic bridge: injects raw JSON without loading the shared
  /// library. Always `null` in production paths.
  LibboxTrafficBridge? trafficBridgeForTesting;

  /// Whether the worker isolate finished `libbox_setup`.
  bool get isAvailable => _worker != null;

  /// Whether a sing-box service is currently running.
  bool get isStarted => _started;

  /// Whether the running service owns the OS TUN interface.
  ///
  /// While set, a no-TUN ping config cannot start (the shim refuses it) and a
  /// TCP connect through the tun is completed locally by the gVisor netstack,
  /// so only a real round trip *through* the tunnel can measure an RTT.
  bool get isTunnelActive => _tunnelActive;

  /// Installs the native → platform socket-protection callback (WR-02).
  ///
  /// The callback must be registered on this (root) isolate: a spawned isolate
  /// cannot receive a native callback from a Go thread, so only the TUN start,
  /// URLTest and stop live in the worker. No fd is stored or logged.
  void installProtectHandler(bool Function(int) protect) {
    _platformProtect = protect;
    _protectSink = protect;
    if (isAvailable) _registerProtect();
  }

  /// Spawns the worker isolate and runs `libbox_setup` there, once.
  ///
  /// Repeated calls share the same future; a failed init can be retried.
  Future<void> init() {
    final worker = _worker;
    if (worker != null) return Future<void>.value();
    final pending = _initFuture;
    if (pending != null) return pending;
    final completer = Completer<void>();
    _initFuture = completer.future;
    () async {
      try {
        final spawned = await LibboxWorker.spawn();
        _worker = spawned;
        if (_protectSink != null) _registerProtect();
        completer.complete();
      } on Object catch (error, stack) {
        _worker = null;
        _initFuture = null;
        completer.completeError(error, stack);
      }
    }();
    return completer.future;
  }

  Future<LibboxWorker> _ensureWorker() async {
    final worker = _worker;
    if (worker != null) return worker;
    await init();
    final spawned = _worker;
    if (spawned == null) {
      throw const LibboxUnavailableException("call init() first");
    }
    return spawned;
  }

  /// Validates and starts the no-TUN sing-box service with [configJson].
  ///
  /// The configuration is never logged, returned or exposed on error.
  Future<void> start(String configJson) async {
    final worker = await _ensureWorker();
    try {
      await worker.start(configJson);
    } on LibboxWorkerException catch (error) {
      throw _asCoreError(error, tunnel: false);
    }
    _started = true;
    _tunnelActive = false;
  }

  /// Validates and starts the TUN sing-box service with the native-owned [fd].
  ///
  /// The fd is never stored in Dart state or logged; libbox dups it internally.
  Future<void> startWithTun(int fd, String configJson) async {
    final worker = await _ensureWorker();
    if (_platformProtect != null) _registerProtect();
    try {
      await worker.startTunnel(fd, configJson);
    } on LibboxWorkerException catch (error) {
      throw _asCoreError(error, tunnel: true);
    }
    _started = true;
    _tunnelActive = true;
  }

  /// Stops the sing-box service and releases the worker's native handles.
  Future<void> stop() async {
    final worker = _worker;
    if (worker == null) {
      _started = false;
      _tunnelActive = false;
      return;
    }
    try {
      await worker.stop();
    } finally {
      _started = false;
      _tunnelActive = false;
    }
  }

  /// Triggers one real URLTest for outbound [tag] and reads its async RTT.
  ///
  /// Returns offline/no-history as `(online: false, rttMs: 0)`; a worker
  /// failure surfaces as [LibboxUnavailableException].
  Future<LibboxUrltestResult> urltest(
    String tag, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (!_started) {
      throw const LibboxUnavailableException("libbox is not started");
    }
    final worker = _worker;
    if (worker == null) {
      throw const LibboxUnavailableException("call init() first");
    }
    final String raw;
    try {
      raw = await worker.urltest(tag, timeout: timeout);
    } on LibboxWorkerException {
      throw const LibboxUnavailableException("urltest trigger failed");
    }
    if (raw.isEmpty) {
      return const LibboxUrltestResult(online: false, rttMs: 0);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on Object {
      return const LibboxUrltestResult(online: false, rttMs: 0);
    }
    if (decoded is! Map<String, dynamic>) {
      return const LibboxUrltestResult(online: false, rttMs: 0);
    }
    final online = decoded["online"] == true;
    final value = decoded["rttMs"];
    return LibboxUrltestResult(
      online: online,
      rttMs: online && value is int ? value : 0,
    );
  }

  /// Reads live traffic counters from libbox through the worker.
  ///
  /// A missing/unavailable counter yields zeros rather than fabricated bytes.
  Future<TrafficSnapshot> traffic() => _serialized<TrafficSnapshot>(() async {
    final bridge = trafficBridgeForTesting;
    final raw = bridge != null
        ? await bridge.readTrafficJson()
        : await _readTrafficFromWorker();
    return decodeTrafficSnapshot(raw);
  });

  /// Runs [body] after every earlier counter read, so a poll never overlaps
  /// another native call (the shim owns a single command client).
  Future<T> _serialized<T>(Future<T> Function() body) {
    final previous = _tail;
    final completer = Completer<void>();
    _tail = completer.future;
    return previous.then<T>((void value) async {
      try {
        return await body();
      } finally {
        completer.complete();
      }
    });
  }

  Future<String> _readTrafficFromWorker() async {
    final worker = _worker;
    if (worker == null) {
      throw const LibboxUnavailableException("call init() first");
    }
    try {
      return await worker.traffic();
    } on LibboxWorkerException {
      return "";
    }
  }

  /// Stops the service and releases the worker isolate.
  Future<void> dispose() async {
    try {
      await stop();
    } on Object {
      // A failed stop still releases the isolate.
    }
    _worker?.dispose();
    _worker = null;
    _initFuture = null;
    trafficBridgeForTesting = null;
    _started = false;
    _tunnelActive = false;
  }

  Exception _asCoreError(LibboxWorkerException error, {required bool tunnel}) {
    switch (error.code) {
      case "config":
        return LibboxConfigException(
          tunnel
              ? "sing-box rejected the tunnel configuration"
              : "sing-box rejected the ping configuration",
        );
      case "start":
        return LibboxConfigException(
          tunnel
              ? "sing-box tunnel failed to start"
              : "sing-box service failed to start",
        );
    }
    return const LibboxUnavailableException("native libbox shim unavailable");
  }
}
