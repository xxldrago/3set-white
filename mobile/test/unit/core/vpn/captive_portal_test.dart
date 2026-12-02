import "dart:async";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:dio/dio.dart";
import "package:drift/native.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/connectivity/connectivity_service.dart";
import "package:mobile/core/db/app_database.dart";
import "package:mobile/core/db/ping_cache_dao.dart";
import "package:mobile/core/ping/libbox_core.dart";
import "package:mobile/core/ping/ping_repository.dart" show PingCacheEntry;
import "package:mobile/core/vpn/captive_portal_probe.dart"
    show CaptiveProbeResult, captiveProbeProvider, CaptiveProbeResponse,
        isCaptiveRedirect;
import "package:mobile/core/vpn/config_repository.dart";
import "package:mobile/core/vpn/connection_notifier.dart"
    show
        ConnectionNotifier,
        connectionNotifierProvider,
        connectionReconnectListenerProvider,
        connectionTransitionLogProvider,
        reconnectDebounceTimerProvider;
import "package:mobile/core/vpn/connection_state.dart";
import "package:mobile/core/vpn/entitlement_monitor.dart"
    show EntitlementStatus, entitlementProbeProvider;
import "package:mobile/core/vpn/error_mapping.dart";
import "package:mobile/core/vpn/vpn_bridge.dart";
import "package:mobile/features/servers/providers.dart"
    show ConnectController, ConnectOutcome, connectControllerProvider;
import "package:mobile/features/servers/server.dart" show PoolTab;
import "package:mocktail/mocktail.dart";

const Map<String, dynamic> _opaqueConfig = <String, dynamic>{
  "inbounds": <Object?>[<String, Object?>{"type": "tun"}],
  "secret_marker": "SUPERSECRET-CONFIG-FRAGMENT",
};

class MockConnectivity extends Mock implements Connectivity {}

/// Selection seam returning one queued server id per call (no real ping).
class FakeSelection extends ConnectController {
  @override
  Future<ConnectOutcome> connect(
    PoolTab tab, {
    required bool auto,
    String? manualServerId,
  }) async =>
      const ConnectOutcome(ok: true, serverId: "srv-1");
}

/// `/config` seam returning an opaque config; never inspects nested secrets.
class FakeConfig extends ConfigRepository {
  FakeConfig() : super(Dio());

  @override
  Future<Map<String, dynamic>> fetch(String serverId) async => _opaqueConfig;
}

/// Bridge seam recording native calls in order.
class FakeBridge implements VpnBridge {
  final StreamController<VpnBridgeEvent> _events =
      StreamController<VpnBridgeEvent>.broadcast();
  final List<String> calls = <String>[];

  /// Optional gate so a test can start a newer attempt while the portal
  /// disconnect is still awaiting the native stop (WR-04 race).
  Completer<void>? stopGate;

  @override
  Stream<VpnBridgeEvent> get events => _events.stream;

  @override
  Future<void> prepare() async => calls.add("prepare");

  @override
  Future<void> start(String configJson) async => calls.add("start");

  @override
  Future<void> stop() async {
    calls.add("stop");
    if (stopGate != null) await stopGate!.future;
  }

  @override
  Future<TrafficSnapshot> traffic() async => const TrafficSnapshot.zero();

  @override
  Future<bool> protect(int fd) async => true;

  @override
  void dispose() => _events.close();
}

/// Deferred probe result: the test decides exactly when a classification lands
/// (no network, no sleep, no 2 s timeout waiting).
class FakeCaptiveProbe {
  final List<Completer<CaptiveProbeResult>> _completers =
      <Completer<CaptiveProbeResult>>[];
  int calls = 0;

  Future<CaptiveProbeResult> call() {
    calls++;
    final completer = Completer<CaptiveProbeResult>();
    _completers.add(completer);
    return completer.future;
  }

  void resolve(CaptiveProbeResult result) {
    if (_completers.isEmpty) return;
    _completers.removeAt(0).complete(result);
  }
}

late AppDatabase db;
late PingCacheDao dao;
late StreamController<List<ConnectivityResult>> changes;
late FakeSelection selection;
late FakeConfig config;
late FakeBridge bridge;
late FakeCaptiveProbe probe;
late List<Map<String, Object?>> logs;
late List<ErrorToast> toasts;
Timer? capturedDebounce;
late ProviderContainer container;
bool _containerBuilt = false;

ProviderContainer buildContainer() {
  _containerBuilt = true;
  changes = StreamController<List<ConnectivityResult>>.broadcast();
  final connectivity = MockConnectivity();
  when(() => connectivity.onConnectivityChanged)
      .thenAnswer((_) => changes.stream);
  when(connectivity.checkConnectivity)
      .thenAnswer((_) async => <ConnectivityResult>[ConnectivityResult.wifi]);
  final service = ConnectivityService.internal(connectivity);

  selection = FakeSelection();
  config = FakeConfig();
  bridge = FakeBridge();
  probe = FakeCaptiveProbe();
  logs = <Map<String, Object?>>[];
  toasts = <ErrorToast>[];
  capturedDebounce = null;

  return ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider.overrideWithValue(service),
      connectControllerProvider.overrideWith(() => selection),
      configRepositoryProvider.overrideWithValue(config),
      vpnBridgeProvider.overrideWithValue(bridge),
      connectionTransitionLogProvider.overrideWithValue(logs.add),
      connectionToastProvider.overrideWithValue(toasts.add),
      connectionErrorLogProvider.overrideWithValue((_) {}),
      captiveProbeProvider.overrideWithValue(probe.call),
      entitlementProbeProvider.overrideWithValue(() async => const EntitlementStatus.unknown()),
      reconnectDebounceTimerProvider.overrideWithValue((duration, callback) {
        // Long-lived real timer: the test inspects cancellation, never waits.
        final timer = Timer(const Duration(hours: 1), callback);
        capturedDebounce = timer;
        return timer;
      }),
    ],
  );
}

Future<void> seedState() async {
  final now = DateTime.now().millisecondsSinceEpoch;
  await dao.setSelection("simple", "srv-1");
  await dao.setCurrentTab("simple");
  await dao.upsert(
    PingCacheEntry(
      serverId: "srv-1",
      tab: "simple",
      rttMs: 12,
      online: true,
      approx: false,
      tsMs: now,
    ),
  );
}

/// Brings the FSM to `connected` with a baseline WiFi event; the tunnel-up
/// probe is pending and resolved only by the test.
Future<ConnectionNotifier> startConnected() async {
  container = buildContainer();
  final notifier = container.read(connectionNotifierProvider.notifier);
  container.read(connectionReconnectListenerProvider);
  changes.add(<ConnectivityResult>[ConnectivityResult.wifi]);
  await Future<void>.value();
  await seedState();
  await notifier.connect(PoolTab.simple, auto: true);
  expect(
    container.read(connectionNotifierProvider).phase,
    ConnPhase.connected,
  );
  expect(probe.calls, 1); // the tunnel-up probe was launched
  return notifier;
}

Future<void> pumpUntil(bool Function() predicate) async {
  for (var i = 0; i < 300; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail("condition not met within 300ms");
}

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUp(() {
    _containerBuilt = false;
    db = AppDatabase(NativeDatabase.memory());
    dao = PingCacheDao(db);
  });

  tearDown(() {
    capturedDebounce?.cancel();
    if (_containerBuilt) container.dispose();
    db.close();
    if (_containerBuilt) changes.close();
  });

  group("classifier — only insecure 302 is a portal", () {
    test("204 / 200 / secure-302 / malformed all fail open", () {
      expect(
        isCaptiveRedirect(const CaptiveProbeResponse(statusCode: 204)),
        isFalse,
      );
      expect(
        isCaptiveRedirect(const CaptiveProbeResponse(statusCode: 200)),
        isFalse,
      );
      expect(
        isCaptiveRedirect(
          const CaptiveProbeResponse(
            statusCode: 302,
            location: "https://portal.example/login",
          ),
        ),
        isFalse,
      );
      expect(
        isCaptiveRedirect(const CaptiveProbeResponse(statusCode: 302)),
        isFalse,
      );
      expect(
        isCaptiveRedirect(
          const CaptiveProbeResponse(statusCode: 302, location: "ftp://x"),
        ),
        isFalse,
      );
    });

    test("302 to an http:// Location is the single portal case", () {
      expect(
        isCaptiveRedirect(
          const CaptiveProbeResponse(
            statusCode: 302,
            location: "http://portal.example/login.html?next=generate_204",
          ),
        ),
        isTrue,
      );
    });
  });

  test("insecure 302 → real disconnect to idle, one fixed toast + real retry",
      () async {
    await startConnected();
    // Schedule (and capture) a genuine D-15 debounce before the portal lands.
    changes.add(<ConnectivityResult>[ConnectivityResult.mobile]);
    await pumpUntil(() => capturedDebounce != null && capturedDebounce!.isActive);
    toasts.clear();

    probe.resolve(CaptiveProbeResult.portal);
    await pumpUntil(
      () => container.read(connectionNotifierProvider).phase == ConnPhase.idle,
    );
    await settle();

    final state = container.read(connectionNotifierProvider);
    expect(state.phase, ConnPhase.idle);
    // A real native stop completed before idle; no second tunnel was started.
    expect(bridge.calls, <String>["prepare", "start", "stop"]);
    expect(
      logs.map((event) => event["reason"]),
      containsAll(<String>["disconnect_requested", "disconnected"]),
    );
    // Exactly one toast with the locked copy, retry flag and real callback.
    expect(toasts.length, 1);
    expect(toasts.single.message, "Авторизуйтесь в Wi-Fi");
    expect(toasts.single.retry, isTrue);
    expect(toasts.single.warning, isTrue); // frozen amber status rail
    expect(toasts.single.action, isNotNull);
    // T-23-06: the queued network-change reconnect debounce was cancelled.
    expect(capturedDebounce!.isActive, isFalse);
    // D-03: no auto-reconnect — no extra ping/connect, no second toast.
    expect(bridge.calls.where((call) => call == "start").length, 1);
    expect(logs.where((event) => event["reason"] == "network_changed"),
        isEmpty);
    expect(toasts.length, 1);

    // The «Повторить» callback re-runs the SAME connect exactly once.
    toasts.single.action!();
    await pumpUntil(() => probe.calls == 2); // the retry's tunnel-up probe
    probe.resolve(CaptiveProbeResult.none);
    await pumpUntil(
      () =>
          container.read(connectionNotifierProvider).phase ==
          ConnPhase.connected,
    );
    expect(bridge.calls.where((call) => call == "start").length, 2);
  });

  test("non-portal result keeps the tunnel up and emits no toast", () async {
    await startConnected();
    toasts.clear();
    // 204/200/timeout/secure redirect all collapse to `none` in the probe.
    probe.resolve(CaptiveProbeResult.none);
    await settle();

    expect(
      container.read(connectionNotifierProvider).phase,
      ConnPhase.connected,
    );
    expect(toasts, isEmpty);
    expect(bridge.calls, <String>["prepare", "start"]);
  });

  test("a stale probe result cannot disconnect a newer session", () async {
    final notifier = await startConnected();
    // A genuine disconnect bumps generation and leaves idle + kill-switch toast.
    await notifier.disconnect();
    toasts.clear();
    final callsAfterDisconnect = List<String>.from(bridge.calls);

    // The in-flight tunnel-up probe now lands with a portal result.
    probe.resolve(CaptiveProbeResult.portal);
    await settle();

    expect(
      container.read(connectionNotifierProvider).phase,
      ConnPhase.idle,
    );
    expect(bridge.calls, callsAfterDisconnect); // no second stop/connect
    expect(toasts, isEmpty); // no phantom portal toast
  });

  test("no raw provider text reaches the toast copy", () async {
    await startConnected();
    probe.resolve(CaptiveProbeResult.portal);
    await pumpUntil(
      () => container.read(connectionNotifierProvider).phase == ConnPhase.idle,
    );
    const leakyFragments = <String>[
      "vless://",
      "SUPERSECRET-CONFIG-FRAGMENT",
      "Bearer eyJhbGciOi",
      "fd=42",
      "http://portal.example",
    ];
    for (final toast in toasts) {
      for (final fragment in leakyFragments) {
        expect(toast.message.contains(fragment), isFalse, reason: fragment);
      }
    }
  });

  test("a newer attempt during the awaited portal stop suppresses the stale toast",
      () async {
    final notifier = await startConnected();
    toasts.clear();
    final stopGate = Completer<void>();
    bridge.stopGate = stopGate;

    probe.resolve(CaptiveProbeResult.portal);
    await pumpUntil(() => bridge.calls.contains("stop"));

    // A fresh connect starts while the native stop is still pending. It bumps
    // the generation and owns the UI; the portal event is now stale (WR-04).
    unawaited(notifier.connect(PoolTab.simple, auto: true));
    await settle();
    stopGate.complete();
    await settle();

    expect(
      toasts.where((toast) => toast.message == "Авторизуйтесь в Wi-Fi"),
      isEmpty,
      reason: "stale portal toast emitted after a newer connect began",
    );
    // No phantom retry callback bound to the newer attempt either.
    expect(toasts.where((toast) => toast.retry), isEmpty);
  });
}
