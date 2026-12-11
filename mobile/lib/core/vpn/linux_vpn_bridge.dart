import "dart:async";
import "dart:convert";
import "dart:io";

import "package:path/path.dart" as p;

import "../../utils/logger.dart";
import "../ping/libbox_core.dart" show TrafficSnapshot;
import "linux_current_user.dart";
import "vpn_bridge.dart";

/// The helper's fixed data directory. The root service owns it; the app user
/// gets read access to `endpoint.json` and to the helper socket only.
const String linuxHelperDataDir = "/var/lib/3set-vpn";

/// Talks to `3setvpnhelper`, the root Linux service that creates the TUN
/// device. The app itself never has root rights.
///
/// The service listens on a Unix socket in its data directory and writes the
/// socket path and a random token to `/var/lib/3set-vpn/endpoint.json`. Every
/// request carries the token; the service accepts only a sanitized sing-box
/// client config.
///
/// That file and the socket are owned by the user who runs this app, with mode
/// 0400 and 0600, so no other local user can read the token or connect. The app
/// passes its own uid to the elevated installer, so the grant names the app
/// user and not the admin who approved the polkit prompt.
class LinuxVpnBridge implements VpnBridge {
  /// Creates the bridge; [client] and [installer] are test seams.
  LinuxVpnBridge({
    LinuxHelperClient? client,
    LinuxHelperInstaller? installer,
    VpnBridgeLog? log,
    this._pollInterval = const Duration(seconds: 2),
  }) : _client = client ?? UnixLinuxHelperClient(),
       _installer = installer ?? PolkitHelperInstaller(),
       _log = log ?? _structuredLog;

  final LinuxHelperClient _client;
  final LinuxHelperInstaller _installer;
  final VpnBridgeLog _log;
  final Duration _pollInterval;

  final StreamController<VpnBridgeEvent> _events =
      StreamController<VpnBridgeEvent>.broadcast();

  Timer? _poll;
  bool _running = false;
  bool _disposed = false;

  /// The protocol version the bundled helper speaks. Every `ping` reply from a
  /// helper built after this field exists carries `version`; an older helper
  /// does not, and an upgraded app must replace it. Keep this in sync with
  /// `var helperVersion` in `linuxhelper/main.go`.
  static const int bundledHelperVersion = 2;

  @override
  Stream<VpnBridgeEvent> get events => _events.stream;

  /// Installs the helper service when it is missing or stale, then waits till
  /// it answers.
  ///
  /// The first install shows a polkit password prompt once. A declined or
  /// unavailable prompt surfaces as `permission_denied`; a missing helper
  /// binary as `vpn_unsupported`. An upgraded app reinstalls once when the
  /// running helper is older than the bundled one.
  @override
  Future<void> prepare() async {
    final runningVersion = await _runningHelperVersion();
    if (runningVersion != null &&
        runningVersion >= LinuxVpnBridge.bundledHelperVersion) {
      return;
    }
    if (runningVersion != null) {
      _log("prepare", <String, Object?>{
        "stale_helper_version": runningVersion,
      });
    }

    final installed = await _installer.install();
    if (!installed) {
      // A declined prompt leaves a reachable stale helper untouched: keep
      // using it. With no helper at all, this is a real permission problem.
      if (runningVersion != null) return;
      throw const VpnBridgeException("permission_denied");
    }
    for (var attempt = 0; attempt < 20; attempt++) {
      if (await _ping()) {
        _log("prepare", <String, Object?>{"service": "ready"});
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw const VpnBridgeException("unreachable");
  }

  @override
  Future<void> start(String configJson) async {
    final config = jsonDecode(configJson);
    final reply = await _call(<String, Object?>{
      "cmd": "start",
      "config": config,
    });
    if (reply["ok"] != true) {
      throw VpnBridgeException(_safeCode(reply["error"]));
    }
    _running = true;
    _startPolling();
    _log("start", <String, Object?>{"result": "tunnel_up"});
  }

  @override
  Future<void> stop() async {
    _running = false;
    _stopPolling();
    try {
      await _call(<String, Object?>{"cmd": "stop"});
    } on Object {
      // A stopped or unreachable service means the tunnel is already down.
    }
    _log("stop", <String, Object?>{"result": "tunnel_down"});
  }

  @override
  Future<TrafficSnapshot> traffic() async {
    final reply = await _call(<String, Object?>{"cmd": "traffic"});
    return TrafficSnapshot(
      down: (reply["down"] as num?)?.toInt() ?? 0,
      up: (reply["up"] as num?)?.toInt() ?? 0,
      available: reply["available"] == true,
    );
  }

  /// Linux needs no per-socket protection: the tunnel rules and
  /// `auto_detect_interface` already keep sing-box's own traffic out.
  @override
  Future<bool> protect(int fd) async => true;

  @override
  void dispose() {
    _disposed = true;
    _stopPolling();
    _events.close();
  }

  Future<bool> _ping() async {
    try {
      final reply = await _call(<String, Object?>{"cmd": "ping"});
      return reply["ok"] == true;
    } on Object {
      return false;
    }
  }

  /// The running helper's protocol version, or null when it does not answer.
  /// A reply without `version` comes from a helper that predates the field
  /// and counts as version 0 (stale). The helper sends the version as a
  /// string (Go `-X` can only set string variables), so accept both forms.
  Future<int?> _runningHelperVersion() async {
    try {
      final reply = await _call(<String, Object?>{"cmd": "ping"});
      if (reply["ok"] != true) return null;
      final version = reply["version"];
      if (version is num) return version.toInt();
      if (version is String) return int.tryParse(version) ?? 0;
      return 0;
    } on Object {
      return null;
    }
  }

  Future<Map<String, Object?>> _call(Map<String, Object?> request) =>
      _client.call(
        request,
        timeout: request["cmd"] == "start"
            ? const Duration(seconds: 30)
            : const Duration(seconds: 5),
      );

  void _startPolling() {
    _stopPolling();
    _poll = Timer.periodic(_pollInterval, (_) async {
      try {
        final reply = await _call(<String, Object?>{"cmd": "status"});
        final running = reply["running"] == true;
        if (_running && !running && !_disposed) {
          _running = false;
          _stopPolling();
          // The service lost the tunnel without a user request.
          _events.add(const VpnBridgeEvent("core_stopped"));
        }
      } on Object {
        if (_running && !_disposed) {
          _running = false;
          _stopPolling();
          _events.add(const VpnBridgeEvent("core_stopped"));
        }
      }
    });
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  static void _structuredLog(String event, Map<String, Object?> fields) {
    createLogger("VpnBridge").logStructured(LogLevel.info, event, fields);
  }

  static String _safeCode(Object? code) {
    const allowed = <String>{
      "config_invalid",
      "unreachable",
      "core_stopped",
      "permission_denied",
    };
    return code is String && allowed.contains(code) ? code : "config_invalid";
  }
}

/// One request/reply round trip to the helper service.
abstract interface class LinuxHelperClient {
  /// Sends [request] and returns the decoded reply.
  Future<Map<String, Object?>> call(
    Map<String, Object?> request, {
    Duration timeout,
  });
}

/// Production client: reads the endpoint file and speaks JSON lines over the
/// helper's Unix socket.
class UnixLinuxHelperClient implements LinuxHelperClient {
  /// Creates the client; [dataDir] is a test seam.
  UnixLinuxHelperClient({String? dataDir})
    : _dataDir = dataDir ?? linuxHelperDataDir;

  final String _dataDir;
  _Endpoint? _cached;

  @override
  Future<Map<String, Object?>> call(
    Map<String, Object?> request, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final endpoint = _cached ?? await _readEndpoint();
    try {
      return await _exchange(endpoint, request, timeout);
    } on Object {
      // The service may have restarted on a new socket; re-read once.
      _cached = null;
      final refreshed = await _readEndpoint();
      _cached = refreshed;
      return _exchange(refreshed, request, timeout);
    }
  }

  Future<Map<String, Object?>> _exchange(
    _Endpoint endpoint,
    Map<String, Object?> request,
    Duration timeout,
  ) async {
    final socket = await Socket.connect(
      InternetAddress(endpoint.socket, type: InternetAddressType.unix),
      0,
      timeout: timeout,
    );
    try {
      final payload = jsonEncode(<String, Object?>{
        ...request,
        "token": endpoint.token,
      });
      socket.write("$payload\n");
      final line = await socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(timeout);
      final decoded = jsonDecode(line);
      if (decoded is! Map<Object?, Object?>) {
        throw const FormatException("helper reply is not an object");
      }
      return Map<String, Object?>.from(decoded);
    } finally {
      socket.destroy();
    }
  }

  Future<_Endpoint> _readEndpoint() async {
    final file = File(p.join(_dataDir, "endpoint.json"));
    if (!await file.exists()) {
      throw const FileSystemException("VPN helper is not installed");
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<Object?, Object?>) {
      throw const FormatException("bad helper endpoint file");
    }
    final socket = decoded["socket"];
    final token = decoded["token"];
    if (socket is! String || token is! String) {
      throw const FormatException("bad helper endpoint file");
    }
    return _cached = _Endpoint(socket, token);
  }
}

/// Installs and starts the root helper service with one polkit prompt.
abstract interface class LinuxHelperInstaller {
  /// Returns true when the service was installed (or already was) and runs.
  Future<bool> install();
}

/// Runs `pkexec 3setvpnhelper install <uid>`.
///
/// The uid is this app's own unelevated user. The root helper records it and
/// grants `endpoint.json` and the socket to that user, even when the polkit
/// prompt is approved with a different admin account. Without the argument the
/// helper would grant its own root user, which no desktop user can use.
///
/// A declined or unavailable prompt makes pkexec exit non-zero, so `install()`
/// returns false and the caller shows the `permission_denied` toast. The call
/// is bounded: a prompt that never returns is killed instead of leaving the app
/// on a spinner.
class PolkitHelperInstaller implements LinuxHelperInstaller {
  /// Creates the installer; [timeout] covers the whole polkit round trip.
  PolkitHelperInstaller({this.timeout = const Duration(minutes: 2)});

  /// Upper bound for the elevation call, including the user's decision.
  final Duration timeout;

  /// The path of the bundled helper executable, or null when it is missing.
  static String? helperPath() {
    final helper = File(
      p.join(p.dirname(Platform.resolvedExecutable), "3setvpnhelper"),
    );
    return helper.existsSync() ? helper.path : null;
  }

  /// The argv that runs [helper] as root with [uid] as the app user.
  static List<String> installCommand(String helper, int uid) => <String>[
    "pkexec",
    helper,
    "install",
    "$uid",
  ];

  @override
  Future<bool> install() async {
    final helper = helperPath();
    if (helper == null) {
      throw const VpnBridgeException("vpn_unsupported");
    }
    final uid = linuxCurrentUserUid();
    final Process process;
    try {
      process = await Process.start("pkexec", <String>[
        helper,
        "install",
        "$uid",
      ]);
    } on ProcessException {
      // No usable elevation helper: report the same stable code as a denial.
      return false;
    }
    final stdoutText = process.stdout.transform(utf8.decoder).join();
    final stderrText = process.stderr.transform(utf8.decoder).join();
    final int exitCode;
    try {
      exitCode = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      process.kill();
      await stdoutText;
      await stderrText;
      return false;
    }
    final stdout = await stdoutText;
    await stderrText;
    if (exitCode != 0) return false;
    return stdout.trim() == "installed";
  }
}

class _Endpoint {
  const _Endpoint(this.socket, this.token);

  final String socket;
  final String token;
}
