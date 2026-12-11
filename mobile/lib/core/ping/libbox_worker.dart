// Long-lived worker isolate that owns the whole libbox shim.
//
// `libbox_setup`, `libbox_check_config`, `libbox_start` /
// `libbox_start_with_tun`, `urltest` and `libbox_stop` all run on this one
// isolate thread, which is also the thread the native protect callback was
// registered from. The Flutter platform isolate only sends small messages and
// waits on futures, so a cold Go start or a URLTest never blocks input.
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
  bool _disposed = false;

  /// Spawns the worker, runs `libbox_setup` there and awaits the result.
  static Future<LibboxWorker> spawn() async {
    final inbox = ReceivePort();
    final errors = ReceivePort();
    final ready = Completer<LibboxWorker>();

    final isolate = await Isolate.spawn<List<Object?>>(
      _workerMain,
      <Object?>[inbox.sendPort, Directory.systemTemp.path],
      onError: errors.sendPort,
      errorsAreFatal: true,
    );
    LibboxWorker? worker;
    inbox.listen((Object? message) {
      if (message is! Map) return;
      final port = message["commands"];
      if (port is SendPort) {
        worker = LibboxWorker._(isolate, inbox, port);
        return;
      }
      if (message["setup"] is bool) {
        if (ready.isCompleted) return;
        if (message["setup"] == true) {
          ready.complete(worker!);
        } else {
          ready.completeError(const LibboxWorkerException("unavailable"));
        }
        return;
      }
      worker?._onMessage(message);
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
      isolate.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  void _onMessage(Object? message) {
    if (message is! Map) return;
    final id = message["id"];
    if (id is! int) return;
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

/// Opens the process-wide shim library (same handle for every isolate).
ffi.DynamicLibrary openShimLibrary() {
  if (Platform.isAndroid) {
    return ffi.DynamicLibrary.open("libboxshim.so");
  }
  if (Platform.isWindows) {
    // windows/CMakeLists.txt installs the DLL next to runner.exe, which is
    // the first directory of the default Windows DLL search path.
    return ffi.DynamicLibrary.open("libboxshim.dll");
  }
  if (Platform.isLinux) {
    // linux/CMakeLists.txt installs the shared object next to the executable.
    return ffi.DynamicLibrary.open("libboxshim.so");
  }
  if (Platform.isMacOS || Platform.isIOS) {
    // Neither app is linked against the shim; macos/embed_libbox_shim.sh and
    // ios/embed_libbox_shim.sh copy it into the bundle Frameworks directory,
    // which both targets keep on the executable rpath.
    return ffi.DynamicLibrary.open("@rpath/libboxshim.dylib");
  }
  throw const LibboxWorkerException("unavailable");
}

/// Runs on the worker isolate: `libbox_setup`, then the command loop.
void _workerMain(List<Object?> args) {
  final mainInbox = args[0] as SendPort;
  final base = args[1] as String;
  final commands = ReceivePort();

  LibboxBindings? bindings;
  var setupOk = false;
  try {
    bindings = LibboxBindings(openShimLibrary());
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
