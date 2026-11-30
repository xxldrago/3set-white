// 23.1 / WR-02 / UI blocker 2: a bounded Retry-After value from the config
// boundary must reach the FSM's toast as the frozen «Повторить через N с»
// copy with a real retry callback — never untimed generic copy and never
// provider text. No network, no native bridge, no sleep.
import "dart:async";

import "package:dio/dio.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/ping/libbox_core.dart" show TrafficSnapshot;
import "package:mobile/core/vpn/config_repository.dart";
import "package:mobile/core/vpn/connection_notifier.dart"
    show
        connectionNotifierProvider,
        connectionTransitionLogProvider;
import "package:mobile/core/vpn/error_mapping.dart";
import "package:mobile/core/vpn/vpn_bridge.dart";
import "package:mobile/features/servers/providers.dart"
    show ConnectController, ConnectOutcome, connectControllerProvider;
import "package:mobile/features/servers/server.dart" show PoolTab;

/// Selection seam returning one server id (no ping, no DB).
class FakeSelection extends ConnectController {
  @override
  Future<ConnectOutcome> connect(
    PoolTab tab, {
    required bool auto,
    String? manualServerId,
  }) async =>
      const ConnectOutcome(ok: true, serverId: "srv-1");
}

/// `/config` seam that fails with a stable code plus a bounded interval.
class FakeConfig extends ConfigRepository {
  FakeConfig(this.code, this.retryAfterSec) : super(Dio());

  final String code;
  final int retryAfterSec;

  @override
  Future<Map<String, dynamic>> fetch(String serverId) async {
    throw ConfigRepositoryException(code, retryAfterSec: retryAfterSec);
  }
}

class FakeBridge implements VpnBridge {
  final StreamController<VpnBridgeEvent> _events =
      StreamController<VpnBridgeEvent>.broadcast();
  final List<String> calls = <String>[];

  @override
  Stream<VpnBridgeEvent> get events => _events.stream;

  @override
  Future<void> prepare() async => calls.add("prepare");

  @override
  Future<void> start(String configJson) async => calls.add("start");

  @override
  Future<void> stop() async => calls.add("stop");

  @override
  Future<TrafficSnapshot> traffic() async => const TrafficSnapshot.zero();

  @override
  Future<bool> protect(int fd) async => true;

  @override
  void dispose() => _events.close();
}

Future<void> pumpUntil(bool Function() predicate) async {
  for (var i = 0; i < 300; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail("condition not met within 300ms");
}

Future<_Harness> runConnect(String code, int retryAfterSec) async {
  final config = FakeConfig(code, retryAfterSec);
  final bridge = FakeBridge();
  final toasts = <ErrorToast>[];
  final logs = <Map<String, Object?>>[];
  final container = ProviderContainer(
    overrides: [
      connectControllerProvider.overrideWith(() => FakeSelection()),
      configRepositoryProvider.overrideWithValue(config),
      vpnBridgeProvider.overrideWithValue(bridge),
      connectionToastProvider.overrideWithValue(toasts.add),
      connectionErrorLogProvider.overrideWithValue((fields) => logs.add(fields)),
      connectionTransitionLogProvider.overrideWithValue((_) {}),
    ],
  );
  final notifier = container.read(connectionNotifierProvider.notifier);
  await notifier.connect(PoolTab.simple, auto: true);
  await pumpUntil(() => toasts.isNotEmpty);
  return _Harness(container, toasts, logs, bridge);
}

class _Harness {
  const _Harness(this.container, this.toasts, this.logs, this.bridge);

  final ProviderContainer container;
  final List<ErrorToast> toasts;
  final List<Map<String, Object?>> logs;
  final FakeBridge bridge;
}

void main() {
  test("bounded retry seconds emit the frozen RU interval copy + real retry",
      () async {
    final harness = await runConnect("unreachable", 9);
    addTearDown(harness.container.dispose);
    addTearDown(harness.bridge.dispose);

    expect(harness.toasts, hasLength(1));
    expect(harness.toasts.single.message, "Повторить через 9 с");
    expect(harness.toasts.single.retry, isTrue);
    expect(harness.toasts.single.action, isNotNull);
    // No native start happened: the failure stayed at the config boundary.
    expect(harness.bridge.calls, isEmpty);
    // No provider text and no interval field can reach the structured log.
    expect(harness.logs.single.keys.toSet(),
        <String>{"code", "state", "durationMs"});
  });

  test("oversized seconds clamp to 60 in the frozen copy", () async {
    final harness = await runConnect("unreachable", 999);
    addTearDown(harness.container.dispose);
    addTearDown(harness.bridge.dispose);
    expect(harness.toasts.single.message, "Повторить через 60 с");
  });

  test("a zero interval keeps the fixed generic copy, still retryable", () async {
    final harness = await runConnect("unreachable", 0);
    addTearDown(harness.container.dispose);
    addTearDown(harness.bridge.dispose);
    expect(harness.toasts.single.message, "Сервер недоступен");
    expect(harness.toasts.single.retry, isFalse);
  });

  test("rate-limit wire code never leaks provider text into the toast", () async {
    final harness = await runConnect("unreachable", 7);
    addTearDown(harness.container.dispose);
    addTearDown(harness.bridge.dispose);
    const leakyFragments = <String>[
      "SUPERSECRET-CONFIG-FRAGMENT",
      "vless://",
      "Bearer eyJhbGciOi",
      "rate_limited",
      "Retry-After:",
    ];
    for (final fragment in leakyFragments) {
      expect(harness.toasts.single.message.contains(fragment), isFalse,
          reason: fragment);
    }
  });
}
