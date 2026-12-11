import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/vpn/linux_current_user.dart";
import "package:mobile/core/vpn/linux_vpn_bridge.dart";
import "package:mobile/core/vpn/vpn_bridge.dart";

/// Records requests and answers from a scripted reply list.
class FakeHelperClient implements LinuxHelperClient {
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

class FakeInstaller implements LinuxHelperInstaller {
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
  test("the elevation call passes the app uid, not the admin account", () {
    final argv = PolkitHelperInstaller.installCommand(
      "/opt/3set/3setvpnhelper",
      1001,
    );

    expect(argv, <String>[
      "pkexec",
      "/opt/3set/3setvpnhelper",
      "install",
      "1001",
    ]);
  });

  test("the uid reader honors the test seam", () {
    linuxCurrentUserUidOverride = () => 4242;
    addTearDown(() => linuxCurrentUserUidOverride = null);

    expect(linuxCurrentUserUid(), 4242);
  });

  test("prepare installs the service and waits for a ping", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": false, "error": "unreachable"},
      <String, Object?>{"ok": true, "version": "2"},
    ]);
    final installer = FakeInstaller(true);
    final bridge = LinuxVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 1);
    expect(client.requests.last["cmd"], "ping");
  });

  test("prepare maps a declined polkit prompt to permission_denied", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[]);
    final bridge = LinuxVpnBridge(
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
  });

  test("prepare skips the install when the running helper is current",
      () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "version": "2"},
    ]);
    final installer = FakeInstaller(true);
    final bridge = LinuxVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 0);
  });

  test("prepare reinstalls a stale running helper", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "version": "1"},
      <String, Object?>{"ok": true, "version": "2"},
    ]);
    final installer = FakeInstaller(true);
    final bridge = LinuxVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 1);
    expect(client.requests.last["cmd"], "ping");
  });

  test("a declined reinstall keeps using the reachable stale helper", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": true, "version": "1"},
    ]);
    final installer = FakeInstaller(false);
    final bridge = LinuxVpnBridge(client: client, installer: installer);
    addTearDown(bridge.dispose);

    await bridge.prepare();

    expect(installer.calls, 1);
  });

  test("start reports a sanitized code for a refused config", () async {
    final client = FakeHelperClient(<Map<String, Object?>>[
      <String, Object?>{"ok": false, "error": "config_invalid"},
    ]);
    final bridge = LinuxVpnBridge(
      client: client,
      installer: FakeInstaller(true),
    );
    addTearDown(bridge.dispose);

    await expectLater(
      bridge.start('{"inbounds":[]}'),
      throwsA(
        isA<VpnBridgeException>().having(
          (e) => e.code,
          "code",
          "config_invalid",
        ),
      ),
    );
  });
}
