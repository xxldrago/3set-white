// Process-wide facade over the single long-lived libbox worker isolate.
//
// The native shim is opened, `libbox_setup` runs, and every
// `libbox_check_config` / `libbox_start*` / `urltest` / `libbox_traffic` /
// `libbox_stop` call is dispatched to one worker isolate (see
// `libbox_worker.dart`). The platform isolate never touches FFI here, so a
// cold Go start or a URLTest can never stall input or split native globals
// across throw-away isolates.
import "dart:async";
import "dart:convert";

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

/// Minimal native seam for [LibboxPingCore.traffic], injectable in unit tests.
/// Production never sets it; the real binding reads `libbox_traffic()`.
abstract class LibboxTrafficBridge {
  /// Creates a native-seam bridge.
  const LibboxTrafficBridge();

  /// Returns the raw JSON string the native shim would return.
  Future<String> readTrafficJson();
}

/// Singleton wrapper around the C ABI of our own sing-box libbox shim.
///
/// [urltest] triggers a real `CommandClient.URLTest(outboundTag)`; the shim
/// captures the asynchronous `WriteGroups` result. No ICMP, no simulation,
/// no RTT-from-return-value. Configuration and secrets are never logged.
///
/// All native work is delegated to one long-lived [LibboxWorker]; this class
/// only maps its stable error codes to the caller-facing exceptions and keeps
/// the process-wide singleton the rest of the app already depends on.
class LibboxPingCore {
  LibboxPingCore._();

  /// Process-wide singleton.
  static final LibboxPingCore instance = LibboxPingCore._();

  LibboxWorker? _worker;
  Future<LibboxWorker>? _spawning;
  bool _started = false;
  bool _tunnelActive = false;
  bool _protectArmed = false;
  Future<bool> Function(int)? _protect;
  Future<void> _tail = Future<void>.value();

  /// Test-only traffic bridge: injects raw JSON without loading the shared
  /// library. Always `null` in production paths.
  LibboxTrafficBridge? trafficBridgeForTesting;

  /// Whether the worker isolate completed `libbox_setup`.
  bool get isAvailable => _worker != null;

  /// Whether a sing-box service is currently running.
  bool get isStarted => _started;

  /// Installs the native → platform socket-protection callback (WR-02).
  ///
  /// The shim calls it from sing-box's dialer control hook so outbound sockets
  /// reach VpnService.protect() before our full TUN routes can capture them.
  void installProtectHandler(Future<bool> Function(int) protect) {
    _protect = protect;
    final worker = _worker;
    if (worker == null) return;
    worker.attachProtect(protect);
    _armProtect(worker);
  }

  void _armProtect(LibboxWorker worker) {
    if (_protectArmed) return;
    _protectArmed = true;
    // Registration is a native call; a failure only means the dial is not
    // protected, which surfaces as a failed connection — never as a crash.
    unawaited(worker.registerProtect().catchError((Object _) {}));
  }

  /// Spawns the worker once; concurrent callers share the same future.
  Future<LibboxWorker> _ensureWorker() {
    final worker = _worker;
    if (worker != null) {
      return Future<LibboxWorker>.value(worker);
    }
    final pending = _spawning;
    if (pending != null) {
      return pending;
    }
    final future = LibboxWorker.spawn(protect: _protect).then(
      (LibboxWorker spawned) async {
        _worker = spawned;
        if (_protect != null) {
          _armProtect(spawned);
        }
        return spawned;
      },
    ).whenComplete(() {
      _spawning = null;
    });
    _spawning = future;
    return future;
  }

  /// Spawns the worker and runs `libbox_setup` once.
  ///
  /// Repeated calls share the same worker; a failed setup is retried by the
  /// next call because the failed spawn is not cached.
  Future<void> init() async {
    try {
      await _ensureWorker();
    } on LibboxWorkerException catch (error) {
      _fail(error);
    } on Object {
      throw const LibboxUnavailableException(
        "native libbox shim unavailable",
      );
    }
  }

  /// Maps a stable worker code onto the caller-facing exception.
  Never _fail(Object error) {    if (error is LibboxWorkerException) {
      switch (error.code) {
        case "config":
          throw const LibboxConfigException(
            "sing-box rejected the tunnel configuration",
          );
        case "start":
          throw const LibboxConfigException("sing-box tunnel failed to start");
      }
    }
    throw const LibboxUnavailableException("native libbox shim unavailable");
  }

  /// Validates and starts the no-TUN sing-box service with [configJson].
  ///
  /// The configuration is never logged, returned or exposed on error.
  ///
  /// While a TUN tunnel is active this refuses to start: the shim owns a single
  /// process-wide sing-box service, so a no-TUN ping config would replace the
  /// live tunnel and leave the OS TUN interface unread. Callers fall back to
  /// the real TCP probe instead of breaking the connection.
  Future<void> start(String configJson) {
    if (_tunnelActive) {
      return Future<void>.error(
        const LibboxUnavailableException("tunnel is active"),
      );
    }
    return _serialized<void>(() async {
      try {
        final worker = await _ensureWorker();
        await worker.start(configJson);
        _started = true;
      } on LibboxWorkerException catch (error) {
        _fail(error);
      } on Object {
        throw const LibboxUnavailableException(
          "native libbox shim unavailable",
        );
      }
    });
  }

  /// Validates and starts the TUN sing-box service with the native-owned [fd].
  ///
  /// The fd is never stored in Dart state or logged; libbox dups it internally.
  /// Only a real OS TUN fd from the platform tunnel flow may be passed here —
  /// a non-TUN fd aborts the process natively and cannot be caught in Dart.
  Future<void> startWithTun(int fd, String configJson) =>
      _serialized<void>(() async {
        try {
          final worker = await _ensureWorker();
          final protect = _protect;
          if (protect != null) {
            worker.attachProtect(protect);
            _armProtect(worker);
          }
          await worker.startTunnel(fd, configJson);
          _started = true;
          _tunnelActive = true;
        } on LibboxWorkerException catch (error) {
          _fail(error);
        } on Object {
          throw const LibboxUnavailableException(
            "native libbox shim unavailable",
          );
        }
      });

  /// Stops the sing-box service; the worker isolate stays alive.
  Future<void> stop() async {
    final worker = _worker;
    if (worker == null) {
      return;
    }
    await _serialized<void>(() async {
      try {
        await worker.stop();
      } finally {
        _started = false;
        _tunnelActive = false;
      }
    });
  }

  /// Triggers one real URLTest for outbound [tag] and reads its async RTT.
  ///
  /// Calls are serialized because the shim owns a single command client.
  Future<LibboxUrltestResult> urltest(
    String tag, {
    Duration timeout = const Duration(seconds: 2),
  }) {
    final worker = _worker;
    if (worker == null || !_started) {
      return Future<LibboxUrltestResult>.error(
        const LibboxUnavailableException("libbox is not started"),
      );
    }
    return _serialized<LibboxUrltestResult>(() async {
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
    });
  }

  /// Reads live traffic counters from libbox, serialized with native calls.
  ///
  /// A missing/unavailable counter yields zeros rather than fabricated bytes.
  Future<TrafficSnapshot> traffic() {
    final bridge = trafficBridgeForTesting;
    final worker = _worker;
    if (bridge == null && worker == null) {
      return Future<TrafficSnapshot>.error(
        const LibboxUnavailableException("call init() first"),
      );
    }
    return _serialized<TrafficSnapshot>(() async {
      final raw = bridge != null
          ? await bridge.readTrafficJson()
          : await worker!.traffic();
      return decodeTrafficSnapshot(raw);
    });
  }

  /// Stops the service and tears the worker isolate down.
  Future<void> dispose() async {
    final worker = _worker;
    _worker = null;
    _started = false;
    _tunnelActive = false;
    _protectArmed = false;
    trafficBridgeForTesting = null;
    worker?.dispose();
  }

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
}
