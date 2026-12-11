import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/vpn/vpn_bridge.dart";
import "package:mobile/core/vpn/windows_current_user_sid.dart";
import "package:mobile/core/vpn/windows_vpn_bridge.dart";

/// Records requests and answers from a scripted reply list.
class FakeHelperClient implements WindowsHelperClient {
  FakeHelperClient(this.replies);

  final List<Map<String, Object?>> replies;
  final List<Map<String, Object?>> requests = [];

  @override
  Future<Map<String, Object?>> call(
    Map<String, Object?> request, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    requests.add(request);
    if (replies.isEmpty) {
      return <String, Object?>{"ok": false, "error": "unreachable"};
    }
    return replies.removeAt(0);
  }
}

class FakeInstaller implements WindowsHelperInstaller {
  FakeInstaller(this.result);

  final bool result;
  int calls = 0;

  @override
  Future<bool> install() async {
    calls++;
    return result;
  }
}

void main() {
  test(
    "elevation passes the app SID so UAC admin credentials cannot take over",
    () {
      final script = ElevatedHelperInstaller.elevationScript(
        r"C:\3set\3setvpnhelper.exe",
        "S-1-5-21-1-2-3-1001",
      );

      expect(
        script,
        contains("-ArgumentList 'install','S-1-5-21-1-2-3-1001' -Verb RunAs"),
      );
      expect(script, contains(r"-FilePath 'C:\3set\3setvpnhelper.exe'"));
    },
  );

  test("the SID reader honors the test seam", () {
    windowsCurrentUserSidOverride = () => "S-1-5-21-9-9-9-1001";
    addTearDown(() => windowsCurrentUserSidOverride = null);

    expect(windowsCurrentUserSid(), "S-1-5-21-9-9-9-1001");
  });

  test(
    "prepare starts the service through the installer and waits for ping",
    () async {
      final client = FakeHelperClient(<Map<String, Object?>>[
        <String, Object?>{"ok": false, "error": "unreachable"},
        <String, Object?>{"ok": true, "version": 2},
      ]);
      final installer = FakeInstaller(true);
      final bridge = WindowsVpnBridge(client: client, installer: installer);
      addTearDown(bridge.dispose);

      await bridge.prepare();

      expect(installer.calls, 1);
      expect(client.requests.last["cmd"], "ping");
    },
  );

  test("prepare maps a declined UAC prompt to permission_denied", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[]);
    final bridge = WindowsVpnBridge(
      client: client,
      installer: FakeInstaller(false),
    );
    addTearDown(bridge.dispose);

    await expectLater(
      bridge.prepare(),
      throwsA(
        isA<VpnBridgeException>().having(
          (e) => e.code,
          "code",
          "permission_denied",
        ),
      ),
    );
    // One failed ping, then the installer declines; no start is attempted.
    expect(client.requests.single["cmd"], "ping");
    expect(client.requests.where((r) => r["cmd"] == "start"), isEmpty);
  });

  test("a working current service needs no elevation attempt", () async {
    // The first ping answers with the bundled version, so no UAC prompt can
    // appear and a tunnel that is already up is never disturbed by a declined
    // prompt.
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "version": 2},
    ]);
    final installer = FakeInstaller(false);
    final bridge = WindowsVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 0);
    expect(client.requests.single["cmd"], "ping");
  });

  test("prepare reinstalls a stale running helper", () async {
    // Old helper pings fine but reports an older version: the upgrade must
    // still run install so the new binary and ACL reach the machine.
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "version": 1},
      <String, Object?>{"ok": true, "version": 2},
    ]);
    final installer = FakeInstaller(true);
    final bridge = WindowsVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 1);
    expect(client.requests.last["cmd"], "ping");
  });

  test("prepare reinstalls a helper that predates the version field", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true},
      <String, Object?>{"ok": true, "version": 2},
    ]);
    final installer = FakeInstaller(true);
    final bridge = WindowsVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 1);
  });

  test(
    "a declined reinstall keeps using the reachable stale helper",
    () async {
      // The old helper answers, so a declined upgrade prompt must not break
      // the VPN: prepare returns and the tunnel can still start.
      final client = FakeHelperClient(<Map<String, Object?>>[
        <String, Object?>{"ok": true, "version": 1},
      ]);
      final installer = FakeInstaller(false);
      final bridge = WindowsVpnBridge(client: client, installer: installer);
      addTearDown(bridge.dispose);

      await bridge.prepare();

      expect(installer.calls, 1);
    },
  );

  test("start sends the opaque config and stop reaches the helper", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "running": true},
      <String, Object?>{"ok": true},
    ]);
    final bridge = WindowsVpnBridge(
      client: client,
      installer: FakeInstaller(true),
    );
    addTearDown(bridge.dispose);

    await bridge.start(jsonEncode(<String, Object?>{"inbounds": []}));
    await bridge.stop();

    expect(client.requests.first["cmd"], "start");
    expect(client.requests.first["config"], <String, Object?>{"inbounds": []});
    expect(client.requests.last["cmd"], "stop");
  });

  test("a failed start maps the helper error to a stable code", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": false, "error": "config_invalid"},
    ]);
    final bridge = WindowsVpnBridge(
      client: client,
      installer: FakeInstaller(true),
    );
    addTearDown(bridge.dispose);

    await expectLater(
      bridge.start("{}"),
      throwsA(
        isA<VpnBridgeException>().having(
          (e) => e.code,
          "code",
          "config_invalid",
        ),
      ),
    );
  });

  test("traffic reads live counters", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "down": 120, "up": 80, "available": true},
    ]);
    final bridge = WindowsVpnBridge(
      client: client,
      installer: FakeInstaller(true),
    );
    addTearDown(bridge.dispose);

    final traffic = await bridge.traffic();
    expect(traffic.down, 120);
    expect(traffic.up, 80);
    expect(traffic.available, isTrue);
  });

  test("losing the tunnel emits core_stopped", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "running": true},
      <String, Object?>{"ok": true, "running": false},
    ]);
    final bridge = WindowsVpnBridge(
      client: client,
      installer: FakeInstaller(true),
      pollInterval: const Duration(milliseconds: 10),
    );
    addTearDown(bridge.dispose);

    final event = bridge.events.first;
    await bridge.start("{}");
    expect(
      (await event.timeout(const Duration(seconds: 1))).code,
      "core_stopped",
    );
  });
}
