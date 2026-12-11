import "dart:async";
import "dart:convert";
import "dart:io";

import "package:path/path.dart" as p;

import "../../utils/logger.dart";
import "../ping/libbox_core.dart" show TrafficSnapshot;
import "vpn_bridge.dart";
import "windows_current_user_sid.dart";

/// Talks to `3setvpnhelper.exe`, the LocalSystem Windows service that creates
/// the Wintun tunnel. The app itself never has administrator rights.
///
/// The service listens on a loopback TCP port and writes its port and a random
/// token to `%ProgramData%\3set-vpn\endpoint.json`. Every request carries the
/// token; the service accepts only a sanitized sing-box client config.
///
/// That file has an explicit DACL: LocalSystem and Administrators own it, and
/// only the user who runs this app keeps read access, because the app runs as
/// that user. The app passes its own SID to the elevated installer, so the
/// grant stays correct even when UAC is approved with different admin
/// credentials. The token in `auth.token` stays closed to normal users.
class WindowsVpnBridge implements VpnBridge {
  /// Creates the bridge; [client] and [installer] are test seams.
  WindowsVpnBridge({
    WindowsHelperClient? client,
    WindowsHelperInstaller? installer,
    VpnBridgeLog? log,
    this._pollInterval = const Duration(seconds: 2),
  }) : _client = client ?? TcpWindowsHelperClient(),
       _installer = installer ?? ElevatedHelperInstaller(),
       _log = log ?? _structuredLog;

  final WindowsHelperClient _client;
  final WindowsHelperInstaller _installer;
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
  /// `var helperVersion` in `winhelper/main.go` and bump both together.
  static const int bundledHelperVersion = 2;

  @override
  Stream<VpnBridgeEvent> get events => _events.stream;

  /// Installs the helper service when it is missing or stale, then waits till
  /// it answers.
  ///
  /// The first install shows a UAC prompt once. A declined prompt surfaces as
  /// `permission_denied`; a missing helper binary as `vpn_unsupported`. An
  /// upgraded app reinstalls once when the running helper is older than the
  /// bundled one, so the new binary and the new ACL reach the machine.
  @override
  Future<void> prepare() async {
    final runningVersion = await _runningHelperVersion();
    if (runningVersion != null &&
        runningVersion >= WindowsVpnBridge.bundledHelperVersion) {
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

  /// Windows needs no per-socket protection: strict_route and the adapter
  /// routes already keep sing-box's own traffic out of the tunnel.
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
abstract interface class WindowsHelperClient {
  /// Sends [request] and returns the decoded reply.
  Future<Map<String, Object?>> call(
    Map<String, Object?> request, {
    Duration timeout,
  });
}

/// Production client: reads the endpoint file and speaks JSON lines over
/// loopback TCP.
class TcpWindowsHelperClient implements WindowsHelperClient {
  /// Creates the client; [dataDir] is a test seam.
  TcpWindowsHelperClient({String? dataDir})
    : _dataDir = dataDir ?? defaultDataDir();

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
      // The service may have restarted on a new port; re-read once.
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
      InternetAddress.loopbackIPv4,
      endpoint.port,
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
    final port = decoded["port"];
    final token = decoded["token"];
    if (port is! int || token is! String) {
      throw const FormatException("bad helper endpoint file");
    }
    return _cached = _Endpoint(port, token);
  }

  /// `%ProgramData%\3set-vpn`, the helper's fixed data directory.
  static String defaultDataDir() {
    final base = Platform.environment["PROGRAMDATA"];
    return p.join(
      base == null || base.isEmpty ? r"C:\ProgramData" : base,
      "3set-vpn",
    );
  }
}

/// Installs and starts the helper service with one UAC prompt.
abstract interface class WindowsHelperInstaller {
  /// Returns true when the service was installed (or already was) and runs.
  Future<bool> install();
}

/// Runs `3setvpnhelper.exe install <sid>` through `Start-Process -Verb RunAs`.
///
/// The SID is this app's own unelevated user SID. The elevated helper records
/// it and grants endpoint.json to that user, even when UAC is approved with
/// different admin credentials (for example a shared admin account). Without
/// the argument the helper would grant its own elevated token user instead,
/// which is the admin account, not the app user.
///
/// A declined prompt makes Start-Process write an error and print no exit
/// code, so `install()` returns false and the caller shows the
/// `permission_denied` toast. The elevation call is bounded: a shell that never
/// returns is killed instead of leaving the app on a spinner.
class ElevatedHelperInstaller implements WindowsHelperInstaller {
  /// Creates the installer; [timeout] covers the whole UAC round trip.
  ElevatedHelperInstaller({this.timeout = const Duration(minutes: 2)});

  /// Upper bound for the elevation call, including the user's decision.
  final Duration timeout;

  /// The path of the bundled helper executable, or null when it is missing.
  static String? helperPath() {
    final helper = File(
      p.join(p.dirname(Platform.resolvedExecutable), "3setvpnhelper.exe"),
    );
    return helper.existsSync() ? helper.path : null;
  }

  /// The PowerShell command line that runs [helper] elevated with
  /// [clientSid] as the argument the helper records for endpoint.json.
  ///
  /// The SID is passed even when empty: the helper then falls back to the
  /// token of its own elevated process.
  static String elevationScript(String helper, String clientSid) {
    final quotedHelper = helper.replaceAll("'", "''");
    final quotedSid = clientSid.replaceAll("'", "''");
    return "Start-Process -FilePath '$quotedHelper' "
        "-ArgumentList 'install','$quotedSid' -Verb RunAs -Wait -PassThru "
        "| Select-Object -ExpandProperty ExitCode";
  }

  @override
  Future<bool> install() async {
    final helper = helperPath();
    if (helper == null) {
      throw const VpnBridgeException("vpn_unsupported");
    }
    final clientSid = windowsCurrentUserSid();
    final script = elevationScript(helper, clientSid);
    final Process process;
    try {
      process = await Process.start("powershell", <String>[
        "-NoProfile",
        "-NonInteractive",
        "-Command",
        script,
      ]);
    } on ProcessException {
      // No usable shell: the app reports the same stable code as a denial.
      return false;
    }
    final stdoutText = process.stdout.transform(utf8.decoder).join();
    final stderrText = process.stderr.transform(utf8.decoder).join();
    final int exitCode;
    try {
      exitCode = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      process.kill();
      await stderrText;
      return false;
    }
    final stdout = await stdoutText;
    await stderrText;
    if (exitCode != 0) return false;
    // An empty result is a declined prompt, never a success.
    return int.tryParse(stdout.trim()) == 0;
  }
}

class _Endpoint {
  const _Endpoint(this.port, this.token);

  final int port;
  final String token;
}
