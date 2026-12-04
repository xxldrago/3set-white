// Long-lived worker isolate that owns the whole libbox shim.
//
// `libbox_setup`, `libbox_check_config`, `libbox_start` /
// `libbox_start_with_tun`, `urltest`, `libbox_traffic` and `libbox_stop` all
// run on this one isolate thread, which is also the thread the native protect
// callback was registered from. The Flutter platform isolate only sends small
// messages and awaits futures, so a cold Go start or a URLTest never blocks
// input.
//
// One isolate owns the native globals for the whole app lifetime. The previous
// design called `Isolate.run` per start/stop, which opened the shared library
// on a fresh isolate each time while `urltest` ran on the platform isolate; a
// single long-lived owner removes that split and keeps the command client and
// the protect callback on the same thread.
import "dart:async";
import "dart:ffi" as ffi;
import "dart:io";
import "dart:isolate";

import "package:ffi/ffi.dart";

import "generated/libbox_bindings.dart";

/// A worker command failed; [code] is one of `unavailable`, `config` or
/// `start` and never carries native text, a config or an fd.
class LibboxWorkerException implements Exception {
  /// Creates an exception with a stable [code].
  const LibboxWorkerException(this.code);

  /// Stable machine-readable failure code.
  final String code;

  @override
  String toString() => "LibboxWorkerException: $code";
}

/// Main-isolate handle to the single long-lived libbox worker isolate.
class LibboxWorker {
  LibboxWorker._(this._isolate, this._inbox, this._commands);

  final Isolate _isolate;
  final ReceivePort _inbox;
  final SendPort _commands;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  int _nextId = 1;
  Future<bool> Function(int fd)? _protect;
  bool _disposed = false;
  bool _protectRegistered = false;

  /// Spawns the worker, runs `libbox_setup` there and awaits the result.
  ///
  /// [protect] is invoked on the platform isolate for every native socket the
  /// shim asks to protect; no fd is stored or logged.
  static Future<LibboxWorker> spawn({
    Future<bool> Function(int fd)? protect,
  }) async {
    final inbox = ReceivePort();
    final errors = ReceivePort();
    final ready = Completer<LibboxWorker>();
    SendPort? commands;

    final isolate = await Isolate.spawn<List<Object?>>(
      _workerMain,
      <Object?>[inbox.sendPort, Directory.systemTemp.path],
      onError: errors.sendPort,
      errorsAreFatal: true,
    );

    late final StreamSubscription<Object?> subscription;
    subscription = inbox.listen((Object? message) {
      if (message is! Map) return;

      // The command port arrives before the setup verdict.
      final port = message["commands"];
      if (port is SendPort) {
        commands = port;
        return;
      }

      // Native socket-protection handoff: runs the platform callback here.
      final protectFd = message["protectFd"];
      if (protectFd is int) {
        final callback = ready.isCompleted
            ? ready.future
            : Future<LibboxWorker>.error(
                const LibboxWorkerException("unavailable"),
              );
        unawaited(
          callback.then<void>((LibboxWorker worker) {
            unawaited(worker._handleProtect(protectFd));
          }, onError: (Object _) {}),
        );
        return;
      }

      if (message["setup"] is bool) {
        if (ready.isCompleted) return;
        if (message["setup"] == true && commands != null) {
          final worker = LibboxWorker._(isolate, inbox, commands!);
          worker._protect = protect;
          ready.complete(worker);
        } else {
          ready.completeError(const LibboxWorkerException("unavailable"));
        }
        return;
      }

      final id = message["id"];
      if (id is int && ready.isCompleted) {
        unawaited(
          ready.future.then<void>((LibboxWorker worker) {
            worker._complete(id, message);
          }, onError: (Object _) {}),
        );
      }
    });

    errors.listen((Object? error) {
      if (!ready.isCompleted) {
        ready.completeError(const LibboxWorkerException("unavailable"));
      }
      errors.close();
    });

    try {
      return await ready.future;
    } on Object {
      await subscription.cancel();
      errors.close();
      isolate.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  void _complete(int id, Map message) {
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    if (message["ok"] == true) {
      completer.complete(message["data"]);
    } else {
      completer.completeError(
        LibboxWorkerException(message["error"] as String? ?? "unavailable"),
      );
    }
  }

  Future<void> _handleProtect(int fd) async {
    var ok = false;
    try {
      final protect = _protect;
      if (protect != null) {
        try {
          ok = await protect(fd);
        } on Object {
          // A failed protection fails the dial natively; nothing is logged.
          ok = false;
        }
      }
    } on Object {
      ok = false;
    }
    // ALWAYS unblock the native dial thread, even on protect failure, so the
    // shim never waits `protectTimeout`. A failed protect => `ok=false` =>
    // `errProtectFailed`. The generated `libbox_protect_complete` binding is
    // used; if the shim symbol is unavailable we never crash (shim times out).
    try {
      LibboxBindings(_openShimLibrary()).libbox_protect_complete(fd, ok ? 1 : 0);
    } on Object {
      // If the completion symbol is unavailable the shim times out; never crash.
    }
  }

  /// Installs the platform socket-protection callback on this worker.
  ///
  /// The callback runs on the platform isolate; the worker forwards each
  /// native fd request here. No fd is stored or logged.
  void attachProtect(Future<bool> Function(int fd)? protect) => _protect = protect;

  /// Registers the native protect callback once (idempotent).
  Future<void> registerProtect() {
    if (_protectRegistered) return Future<void>.value();
    return _send("registerProtect").then<void>((Object? _) {
      _protectRegistered = true;
    });
  }

  /// Validates and starts the no-TUN sing-box service.
  Future<void> start(String configJson) =>
      _send("start", configJson: configJson);

  /// Validates and starts the TUN sing-box service with the OS-owned [fd].
  Future<void> startTunnel(int fd, String configJson) =>
      _send("startTunnel", configJson: configJson, fd: fd);

  /// Stops the Go core and releases its cache-file handle.
  Future<void> stop() => _send("stop");

  /// Reads the raw traffic JSON reported by the shim.
  Future<String> traffic() async {
    final data = await _send("traffic");
    return data is String ? data : "";
  }

  /// Triggers one real URLTest and returns its `{online, rttMs}` JSON.
  Future<String> urltest(String tag, {required Duration timeout}) async {
    final data = await _send(
      "urltest",
      tag: tag,
      timeoutMs: timeout.inMilliseconds,
    );
    return data is String ? data : "";
  }

  /// Asks the worker to exit and tears the isolate down.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    try {
      _commands.send(<String, Object?>{"id": 0, "op": "exit"});
    } on Object {
      // The isolate may already be gone.
    }

    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(const LibboxWorkerException("unavailable"));
      }
    }
    _pending.clear();
    _inbox.close();
    _isolate.kill(priority: Isolate.immediate);
  }

  Future<Object?> _send(
    String op, {
    String? configJson,
    String? tag,
    int? fd,
    int? timeoutMs,
  }) {
    if (_disposed) {
      return Future<Object?>.error(
        const LibboxWorkerException("unavailable"),
      );
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _commands.send(<String, Object?>{
      "id": id,
      "op": op,
      if (configJson != null) "json": configJson,
      if (tag != null) "tag": tag,
      if (fd != null) "fd": fd,
      if (timeoutMs != null) "timeoutMs": timeoutMs,
    });
    return completer.future;
  }
}

/// The worker's inbox for native → platform protect handoffs.
SendPort? _protectPort;

/// Native → Dart protect callback. Registered as a `NativeCallable.listener`,
/// so sing-box may invoke it from any native thread without needing an active
/// isolate on that thread. The handoff to the platform isolate is async and
/// the synchronous return value is not used.
void _protectFromNative(int fd) {
  final port = _protectPort;
  if (port != null) {
    port.send(<String, int>{"protectFd": fd});
  }
}

/// `NativeCallable.listener` can be invoked from any thread (sing-box dials on
/// its own Go threads); `Pointer.fromFunction` could not. The callback returns
/// void; the shim hands off and acknowledges the protect itself.
final ffi.NativeCallable<ffi.Void Function(ffi.Int32)> _protectCallable =
    ffi.NativeCallable<ffi.Void Function(ffi.Int32)>.listener(_protectFromNative);

final ffi.Pointer<ffi.NativeFunction<ffi.Void Function(ffi.Int32)>>
    _protectCallbackPointer = _protectCallable.nativeFunction;

ffi.DynamicLibrary _openShimLibrary() {
  if (Platform.isAndroid) {
    return ffi.DynamicLibrary.open("libboxshim.so");
  }
  if (Platform.isIOS || Platform.isMacOS) {
    return ffi.DynamicLibrary.process();
  }
  throw const LibboxWorkerException("unavailable");
}

/// Runs on the worker isolate: `libbox_setup`, then the command loop.
void _workerMain(List<Object?> args) {
  final mainInbox = args[0] as SendPort;
  final base = args[1] as String;
  final commands = ReceivePort();
  // Native protect requests go straight to the platform isolate, which owns
  // the MethodChannel that reaches VpnService.
  _protectPort = mainInbox;

  LibboxBindings? bindings;
  var setupOk = false;
  try {
    bindings = LibboxBindings(_openShimLibrary());
    final basePath = "$base/libbox".toNativeUtf8();
    final workingPath = "$base/libbox/work".toNativeUtf8();
    final tempPath = "$base/libbox/temp".toNativeUtf8();
    try {
      final error = _take(
        bindings,
        bindings.libbox_setup(
          basePath.cast<ffi.Char>(),
          workingPath.cast<ffi.Char>(),
          tempPath.cast<ffi.Char>(),
        ),
      );
      setupOk = error.isEmpty;
    } finally {
      calloc
        ..free(basePath)
        ..free(workingPath)
        ..free(tempPath);
    }
  } on Object {
    setupOk = false;
  }
  mainInbox.send(<String, Object?>{"commands": commands.sendPort});
  mainInbox.send(<String, Object?>{"setup": setupOk});

  final active = bindings;
  commands.listen((Object? message) {
    if (message is! Map) return;
    final id = message["id"] as int? ?? 0;
    final op = message["op"] as String? ?? "";
    void reply({bool ok = true, String? error, Object? data}) {
      mainInbox.send(<String, Object?>{
        "id": id,
        "ok": ok,
        "error": error,
        "data": data,
      });
    }

    if (op == "exit") {
      // Release the running instance and its cache-file handle before the
      // isolate disappears, otherwise the next process start blocks on bbolt.
      if (active != null) {
        try {
          active.libbox_stop();
        } on Object {
          // Best effort on shutdown.
        }
      }
      // Release the native protect callback created in THIS isolate so the
      // worker isolate is not kept alive; must close on the owning isolate.
      _protectCallable.close();
      _protectPort = null;
      reply();
      commands.close();
      Isolate.current.kill(priority: Isolate.immediate);
      return;
    }
    if (active == null) {
      reply(ok: false, error: "unavailable");
      return;
    }
    switch (op) {
      case "registerProtect":
        active.libbox_register_protect_handler(
          _protectCallbackPointer.cast<ffi.Void>(),
        );
        reply();
      case "start":
      case "startTunnel":
        final configJson = message["json"] as String? ?? "";
        final fd = message["fd"] as int?;
        final checkError = _check(active, configJson);
        if (checkError != null) {
          reply(ok: false, error: checkError);
          return;
        }
        final startError = _start(active, configJson, fd);
        if (startError != null) {
          reply(ok: false, error: startError);
          return;
        }
        reply();
      case "stop":
        active.libbox_stop();
        reply();
      case "traffic":
        reply(data: _take(active, active.libbox_traffic()));
      case "urltest":
        final tagPtr = (message["tag"] as String? ?? "").toNativeUtf8();
        try {
          final code = active.urltest(
            tagPtr.cast<ffi.Char>(),
            message["timeoutMs"] as int? ?? 2000,
          );
          if (code < 0) {
            reply(ok: false, error: "unavailable");
            return;
          }
          reply(
            data: _take(active, active.urltest_take(tagPtr.cast<ffi.Char>())),
          );
        } finally {
          calloc.free(tagPtr);
        }
      default:
        reply(ok: false, error: "unavailable");
    }
  });
}

String? _check(LibboxBindings bindings, String configJson) {
  final configPtr = configJson.toNativeUtf8();
  try {
    return _take(
          bindings,
          bindings.libbox_check_config(configPtr.cast<ffi.Char>()),
        ).isEmpty
        ? null
        : "config";
  } finally {
    calloc.free(configPtr);
  }
}

String? _start(LibboxBindings bindings, String configJson, int? fd) {
  final configPtr = configJson.toNativeUtf8();
  try {
    final error = _take(
      bindings,
      fd == null
          ? bindings.libbox_start(configPtr.cast<ffi.Char>())
          : bindings.libbox_start_with_tun(fd, configPtr.cast<ffi.Char>()),
    );
    return error.isEmpty ? null : "start";
  } finally {
    calloc.free(configPtr);
  }
}

String _take(LibboxBindings bindings, ffi.Pointer<ffi.Char> pointer) {
  if (pointer == ffi.nullptr) {
    return "";
  }
  final value = pointer.cast<Utf8>().toDartString();
  bindings.libbox_free_string(pointer);
  return value;
}
