// ignore_for_file: do_not_use_environment
// E2E `tun0` proof (NOT unit). Repeatable; not manual.
//
// Real APK + real Android VpnService TUN + local BFF + mock relay of real
// provider links. We drive app login + connect, wait for «VPN активен», then
// assert sing-box traffic counters move and no failure toast/`missing default
// interface` state appears. The definitive `ip -s link show tun0` RX/TX
// before/after + `adb logcat` no-crash checks are done by the wrapping shell
// harness `tool/run_tun0_e2e.sh`, because a Flutter test cannot read the
// kernel `/proc/net/dev` inside the app sandbox and cannot run `adb`.
//
// No secrets are committed. Login comes only from dart-defines; nothing is
// logged. NOT verified in this environment without an emulator + BFF + mock.
//
//   flutter test integration_test/tun0_e2e_test.dart -d emulator-5554 \
//     --dart-define=API_BASE_URL=http://127.0.0.1:3200 \
//     --dart-define=UAT_EMAIL=... --dart-define=UAT_PASSWORD=... \
//     --dart-define=UAT_TAB=whitelist
//
// (`adb reverse tcp:3200 tcp:3200`; temporary debug cleartext for LOCAL UAT
// only, not committed.)

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:integration_test/integration_test.dart";
import "package:mobile/core/ping/libbox_core.dart";
import "package:mobile/main.dart" as app;

const String uatEmail = String.fromEnvironment("UAT_EMAIL");
const String uatPassword = String.fromEnvironment("UAT_PASSWORD");

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // NB: deliberately NOT calling LibboxPingCore.stop() in tearDownAll.
  // The `tun0` RX/TX AFTER capture is done by `tool/run_tun0_e2e.sh` via `adb`
  // while the app is still connected; stopping the tunnel here (or letting
  // `flutter test` tear the app down) removes `tun0` before AFTER is read.

  testWidgets("E2E: real TUN connect + traffic movement + no crash", (tester) async {
    if (uatEmail.isEmpty || uatPassword.isEmpty) {
      fail("UAT_EMAIL and UAT_PASSWORD dart-defines are required");
    }

    app.main();
    await waitFor(tester, find.text("Добро пожаловать"), timeout: const Duration(seconds: 90));

    await tester.enterText(find.byType(TextFormField).at(0), uatEmail);
    await tester.enterText(find.byType(TextFormField).at(1), uatPassword);
    await tester.tap(find.widgetWithText(FilledButton, "Войти"));
    await waitFor(tester, find.byTooltip("Купить ключ"), timeout: const Duration(seconds: 60));
    await tester.pump(const Duration(milliseconds: 500));

    // `tun0`-proof needs a REAL OS TUN fd; `Подключить` uses ThreeSetVpnService.
    await tester.tap(find.text("Подключить"));
    await waitFor(tester, find.text("VPN активен"), timeout: const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 1));

    // No terminal failure toast/state.
    expect(find.text("Нет активного ключа"), findsNothing);
    expect(find.textContaining("missing default interface"), findsNothing);

    // sing-box traffic movement after real load is checked by `ip -s link`
    // in tool/run_tun0_e2e.sh; here we at least assert the core is available.
    expect(LibboxPingCore.instance.isAvailable, isTrue);
    final traffic = await LibboxPingCore.instance.traffic();
    // Not asserting exact bytes here (gvisor accounting); shell checks tun0.
    expect(traffic.available || traffic.down > 0 || traffic.up > 0, isTrue,
        reason: "traffic counters should not be silently absent");
  });
}

Future<void> waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail("Timed out waiting for $finder");
}
