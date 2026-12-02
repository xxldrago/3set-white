import "dart:async";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:dio/dio.dart";
import "package:drift/native.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/api/dio_client.dart";
import "package:mobile/core/api/endpoints.dart";
import "package:mobile/core/auth/auth_notifier.dart" show dioClientProvider;
import "package:mobile/core/connectivity/connectivity_service.dart";
import "package:mobile/core/db/app_database.dart";
import "package:mobile/core/ping/libbox_core.dart" show TrafficSnapshot;
import "package:mobile/core/vpn/captive_portal_probe.dart"
    show CaptiveProbeResult, captiveProbeProvider;
import "package:mobile/core/vpn/config_repository.dart";
import "package:mobile/core/vpn/connection_notifier.dart"
    show connectionNotifierProvider, connectionTransitionLogProvider;
import "package:mobile/core/vpn/connection_state.dart";
import "package:mobile/core/vpn/entitlement_monitor.dart";
import "package:mobile/core/vpn/error_mapping.dart";
import "package:mobile/core/vpn/vpn_bridge.dart";
import "package:mobile/features/servers/providers.dart"
    show ConnectController, ConnectOutcome, connectControllerProvider;
import "package:mobile/features/servers/server.dart" show PoolTab;
import "package:mobile/features/subscription/models/subscription.dart";
import "package:mobile/features/subscription/providers.dart"
    show userSubscriptionProvider;
import "package:mocktail/mocktail.dart";

const Map<String, dynamic> _opaqueConfig = <String, dynamic>{
  "inbounds": <Object?>[
    <String, Object?>{"type": "tun"},
  ],
};

class MockConnectivity extends Mock implements Connectivity {}

class MockDio extends Mock implements Dio {}

class MockDioClient extends Mock implements DioClient {}

class FakeSelection extends ConnectController {
  @override
  Future<ConnectOutcome> connect(
    PoolTab tab, {
    required bool auto,
    String? manualServerId,
  }) async =>
      const ConnectOutcome(ok: true, serverId: "srv-1");
}

class FakeConfig extends ConfigRepository {
  FakeConfig() : super(Dio());

  @override
  Future<Map<String, dynamic>> fetch(String serverId) =>
      Future<Map<String, dynamic>>.value(_opaqueConfig);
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

/// A [Timer] that only runs when the test fires it.
class ManualTimer implements Timer {
  bool _active = true;

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

class TimerSlot {
  TimerSlot(this.duration, this.callback, this.timer);

  final Duration duration;
  final void Function() callback;
  final ManualTimer timer;

  void fire() {
    if (!timer.isActive) return;
    callback();
  }
}

/// Queue of probe answers; an `Exception` entry makes the probe throw.
class FakeProbe {
  FakeProbe([List<Object>? answers]) : answers = answers ?? <Object>[];

  final List<Object> answers;
  int calls = 0;
  EntitlementStatus defaultAnswer = const EntitlementStatus(hasKey: true);

  Future<EntitlementStatus> call() async {
    calls++;
    final next = answers.isEmpty ? defaultAnswer : answers.removeAt(0);
    if (next is Exception) throw next;
    return next as EntitlementStatus;
  }
}

late AppDatabase db;
late FakeBridge bridge;
late FakeProbe probe;
late List<TimerSlot> timers;
late List<ErrorToast> toasts;
late List<Map<String, Object?>> logs;
late StreamController<List<ConnectivityResult>> changes;
late ProviderContainer container;
late int shopReads;

ProviderContainer buildContainer({bool realProbe = false, Dio? dio}) {
  changes = StreamController<List<ConnectivityResult>>.broadcast();
  final connectivity = MockConnectivity();
  when(() => connectivity.onConnectivityChanged)
      .thenAnswer((_) => changes.stream);
  when(connectivity.checkConnectivity)
      .thenAnswer((_) async => <ConnectivityResult>[ConnectivityResult.wifi]);

  bridge = FakeBridge();
  probe = FakeProbe();
  timers = <TimerSlot>[];
  toasts = <ErrorToast>[];
  logs = <Map<String, Object?>>[];
  shopReads = 0;

  final MockDioClient? dioClient = dio == null ? null : MockDioClient();
  if (dioClient != null) {
    when(() => dioClient.dio).thenReturn(dio!);
  }

  return ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider
          .overrideWithValue(ConnectivityService.internal(connectivity)),
      connectControllerProvider.overrideWith(FakeSelection.new),
      configRepositoryProvider.overrideWithValue(FakeConfig()),
      vpnBridgeProvider.overrideWithValue(bridge),
      connectionTransitionLogProvider.overrideWithValue(logs.add),
      connectionToastProvider.overrideWithValue(toasts.add),
      connectionErrorLogProvider.overrideWithValue((_) {}),
      captiveProbeProvider
          .overrideWithValue(() async => CaptiveProbeResult.none),
      // The Shop provider must never be touched by the watchdog; counting
      // builds proves that no re-check reloads the screen.
      userSubscriptionProvider.overrideWith((ref) async {
        shopReads++;
        return const SubscriptionStatus(ok: true);
      }),
      if (realProbe)
        dioClientProvider.overrideWithValue(dioClient!)
      else
        entitlementProbeProvider.overrideWithValue(probe.call),
      entitlementRecheckIntervalProvider
          .overrideWithValue(const Duration(minutes: 5)),
      entitlementTimerProvider.overrideWithValue((duration, callback) {
        final timer = ManualTimer();
        timers.add(TimerSlot(duration, callback, timer));
        return timer;
      }),
    ],
  );
}

Future<void> pumpUntil(bool Function() predicate) async {
  for (var i = 0; i < 300; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail("condition not met within 3s");
}

Future<void> connectTunnel() async {
  container = buildContainer();
  final notifier = container.read(connectionNotifierProvider.notifier);
  await notifier.connect(PoolTab.simple, auto: true);
  expect(
    container.read(connectionNotifierProvider).phase,
    ConnPhase.connected,
  );
  // The immediate post-connect observation is async.
  await pumpUntil(() => probe.calls >= 1);
}

void main() {
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() {
    container.dispose();
    db.close();
    changes.close();
  });

  test("a live tunnel re-checks the entitlement on the interval", () async {
    await connectTunnel();

    final periodic = timers.first;
    expect(periodic.duration, const Duration(minutes: 5));
    expect(periodic.timer.isActive, isTrue);

    probe.answers.add(const EntitlementStatus(hasKey: true));
    periodic.fire();
    await pumpUntil(() => probe.calls >= 2);

    expect(
      container.read(connectionNotifierProvider).phase,
      ConnPhase.connected,
    );
    expect(bridge.calls.where((call) => call == "stop"), isEmpty);
    expect(toasts, isEmpty);
  });

  test("a revoked/expired key stops the tunnel and toasts once", () async {
    await connectTunnel();

    probe.answers.add(const EntitlementStatus(hasKey: false));
    timers.first.fire();
    await pumpUntil(
      () =>
          container.read(connectionNotifierProvider).phase == ConnPhase.idle,
    );

    // A real native stop precedes idle, and one fixed RU toast is shown.
    expect(bridge.calls, contains("stop"));
    expect(
      toasts.map((toast) => toast.message),
      <String>["Нет активного ключа"],
    );
    expect(
      logs.any(
        (event) =>
            event["to"] == "disconnecting" &&
            event["reason"] == "entitlement_periodic",
      ),
      isTrue,
    );
    // No auto-reconnect: only one native start for the session.
    expect(bridge.calls.where((call) => call == "start").length, 1);
    // The watchdog is gone with the tunnel.
    expect(timers.first.timer.isActive, isFalse);
  });

  test("an unknown probe fails open and keeps the tunnel", () async {
    await connectTunnel();

    probe.answers.add(StateError("network"));
    timers.first.fire();
    await pumpUntil(() => probe.calls >= 2);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(
      container.read(connectionNotifierProvider).phase,
      ConnPhase.connected,
    );
    expect(bridge.calls.where((call) => call == "stop"), isEmpty);
    expect(toasts, isEmpty);
  });

  test("the expiry instant is armed from the server deadline", () async {
    final expiresAt = DateTime.now().add(const Duration(hours: 2));
    await connectTunnel();

    // The deadline one-shot is armed from the server-reported instant.
    probe.answers.add(EntitlementStatus(hasKey: true, expiresAt: expiresAt));
    timers.first.fire();
    await pumpUntil(() => timers.length >= 2);

    // Two timers: the periodic interval and the exact-deadline one-shot.
    expect(timers.length, 2);
    final expiry = timers[1];
    expect(
      expiry.duration.inMinutes,
      closeTo(const Duration(hours: 2).inMinutes, 1),
    );

    probe.answers.add(const EntitlementStatus(hasKey: false));
    expiry.fire();
    await pumpUntil(
      () =>
          container.read(connectionNotifierProvider).phase == ConnPhase.idle,
    );

    expect(bridge.calls, contains("stop"));
    expect(
      logs.any(
        (event) =>
            event["to"] == "disconnecting" && event["reason"] == "key_expired",
      ),
      isTrue,
    );
  });

  test("a manual disconnect cancels the watchdog", () async {
    await connectTunnel();
    final periodic = timers.first;

    await container.read(connectionNotifierProvider.notifier).disconnect();
    expect(
      container.read(connectionNotifierProvider).phase,
      ConnPhase.idle,
    );
    expect(periodic.timer.isActive, isFalse);

    final callsAfterDisconnect = probe.calls;
    periodic.fire();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(probe.calls, callsAfterDisconnect);
    expect(bridge.calls.where((call) => call == "start").length, 1);
  });

  test("the watchdog reads /subscription itself, never the shop provider",
      () async {
    final dio = MockDio();
    var probeCalls = 0;
    var body = <String, dynamic>{"ok": true};
    when(() => dio.get<dynamic>(Endpoints.subscription)).thenAnswer((_) async {
      probeCalls++;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: Endpoints.subscription),
        statusCode: 200,
        data: body,
      );
    });

    container = buildContainer(realProbe: true, dio: dio);
    final notifier = container.read(connectionNotifierProvider.notifier);
    await notifier.connect(PoolTab.simple, auto: true);
    expect(
      container.read(connectionNotifierProvider).phase,
      ConnPhase.connected,
    );

    // The watchdog performs its own GET /api/mobile/subscription...
    await pumpUntil(() => probeCalls >= 1);
    // ...and never reads or invalidates the provider the Shop screen owns.
    expect(shopReads, 0);

    body = <String, dynamic>{"ok": false, "error": "no_active_key"};
    timers.first.fire();
    await pumpUntil(
      () =>
          container.read(connectionNotifierProvider).phase == ConnPhase.idle,
    );

    expect(shopReads, 0);
    expect(bridge.calls, contains("stop"));
    expect(toasts.map((toast) => toast.message), <String>[
      "Нет активного ключа",
    ]);
  });
}
