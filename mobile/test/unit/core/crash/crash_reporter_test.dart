// 23.9 / T-23-12 / T-23-13: exactly two crash events, each emitted only from
// a real guarded transition. No SDK, no DSN, no network, no simulated event.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/endpoints.dart';
import 'package:mobile/core/crash/crash_reporter.dart'
    show
        CrashReporter,
        NoOpCrashReporter,
        connectSuccessEvent,
        crashEventNames,
        crashReporterProvider,
        paymentCompleteEvent;
import 'package:mobile/core/payment/payment_flow.dart';
import 'package:mobile/core/ping/libbox_core.dart' show TrafficSnapshot;
import 'package:mobile/core/vpn/captive_portal_probe.dart'
    show CaptiveProbeResult, captiveProbeProvider;
import 'package:mobile/core/vpn/config_repository.dart';
import 'package:mobile/core/vpn/connection_notifier.dart'
    show
        connectionNotifierProvider,
        connectionTransitionLogProvider;
import 'package:mobile/core/vpn/connection_state.dart';
import 'package:mobile/core/vpn/error_mapping.dart';
import 'package:mobile/core/vpn/vpn_bridge.dart';
import 'package:mobile/features/servers/providers.dart'
    show ConnectController, ConnectOutcome, connectControllerProvider;
import 'package:mobile/features/servers/server.dart' show PoolTab;
import 'package:mocktail/mocktail.dart';

const Map<String, dynamic> _opaqueConfig = <String, dynamic>{
  "inbounds": <Object?>[<String, Object?>{"type": "tun"}],
  "secret_marker": "SUPERSECRET-CONFIG-FRAGMENT",
};

class RecordedEvent {
  const RecordedEvent(this.name, this.fields);

  final String name;
  final Map<String, Object?> fields;
}

/// Recorder injected through both seams; no platform channel or network.
class RecordingCrashReporter implements CrashReporter {
  final List<RecordedEvent> events = <RecordedEvent>[];

  @override
  Future<void> event(
    String name, {
    Map<String, Object?> fields = const <String, Object?>{},
  }) async {
    events.add(RecordedEvent(name, Map<String, Object?>.from(fields)));
  }
}

void expectNoSecrets(RecordingCrashReporter recorder) {
  final text = recorder.events
      .map((event) => "${event.name}:${event.fields}")
      .join("|")
      .toLowerCase();
  for (final fragment in const <String>[
    "vless://",
    "bearer ",
    "eyj",
    "supersecret",
    "fd=",
    "paymenturl",
    "https://",
    "token",
    "amount",
    "order-",
    "key-",
  ]) {
    expect(
      text.contains(fragment),
      isFalse,
      reason: "secret-like fragment leaked into a crash event: $fragment",
    );
  }
}

Future<void> settle() async {
  for (var i = 0; i < 40; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

// ---- VPN FSM seams (mirror reconnect_test.dart, no network, no timer wait) --

class FakeSelection extends ConnectController {
  FakeSelection(this.serverId);

  final String serverId;

  @override
  Future<ConnectOutcome> connect(
    PoolTab tab, {
    required bool auto,
    String? manualServerId,
  }) async =>
      ConnectOutcome(ok: true, serverId: serverId);
}

class FakeConfig extends ConfigRepository {
  FakeConfig({this.failWithNoActiveKey = false, this.gate})
      : super(Dio());

  final bool failWithNoActiveKey;
  final Completer<Map<String, dynamic>>? gate;
  final List<String> fetches = <String>[];

  @override
  Future<Map<String, dynamic>> fetch(String serverId) {
    fetches.add(serverId);
    final pending = gate;
    if (pending != null) return pending.future;
    if (failWithNoActiveKey) {
      throw const ConfigRepositoryException("no_active_key");
    }
    return Future<Map<String, dynamic>>.value(_opaqueConfig);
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

ProviderContainer buildFsmContainer(
  RecordingCrashReporter recorder, {
  bool failWithNoActiveKey = false,
  Completer<Map<String, dynamic>>? gate,
}) {
  return ProviderContainer(
    overrides: [
      connectControllerProvider.overrideWith(
        () => FakeSelection("srv-1"),
      ),
      configRepositoryProvider.overrideWithValue(
        FakeConfig(failWithNoActiveKey: failWithNoActiveKey, gate: gate),
      ),
      vpnBridgeProvider.overrideWithValue(FakeBridge()),
      connectionTransitionLogProvider.overrideWithValue((_) {}),
      connectionToastProvider.overrideWithValue((_) {}),
      connectionErrorLogProvider.overrideWithValue((_) {}),
      captiveProbeProvider.overrideWithValue(
        () async => CaptiveProbeResult.none,
      ),
      crashReporterProvider.overrideWithValue(recorder),
    ],
  );
}

// ---- Payment flow seams (mirror payment_flow_test.dart, mocktail, no net) --

class MockDio extends Mock implements Dio {}

class MockPendingOrderStore extends Mock implements PendingOrderStore {}

class MockWebViewLauncher extends Mock implements PaymentWebViewLauncher {}

Response<dynamic> reply(String path, int statusCode, Object? body) =>
    Response<dynamic>(
      statusCode: statusCode,
      data: body,
      requestOptions: RequestOptions(path: path),
    );

const String _paymentUrl = "https://pay.platega.io/?id=abc";

PaymentFlow buildPaymentFlow(
  List<String> statuses,
  RecordingCrashReporter recorder,
) {
  final dio = MockDio();
  final store = MockPendingOrderStore();
  final launcher = MockWebViewLauncher();

  when(() => dio.post(Endpoints.paymentCreate, data: any(named: "data")))
      .thenAnswer((_) async => reply(
            Endpoints.paymentCreate,
            200,
            <String, dynamic>{
              "ok": true,
              "orderId": "order-1",
              "paymentUrl": _paymentUrl,
            },
          ));
  var calls = 0;
  when(() => dio.get(Endpoints.paymentStatus("order-1"))).thenAnswer((_) async {
    final status = statuses[calls.clamp(0, statuses.length - 1)];
    calls++;
    return reply(
      Endpoints.paymentStatus("order-1"),
      200,
      <String, dynamic>{"ok": true, "status": status},
    );
  });
  when(() => store.save(any())).thenAnswer((_) async {});
  when(() => store.read()).thenAnswer((_) async => null);
  when(() => store.clear()).thenAnswer((_) async {});
  when(() => launcher.openPaymentPage(any())).thenAnswer((_) async {});

  return PaymentFlow(
    dio: dio,
    store: store,
    launcher: launcher,
    pollInterval: const Duration(milliseconds: 1),
    maxAttempts: 5,
    crashReporter: recorder,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerFallbackValue("");

  group("no-op seam and closed vocabulary", () {
    test("exposes exactly two names and a silent default provider", () async {
      expect(crashEventNames, <String>{connectSuccessEvent, paymentCompleteEvent});
      expect(crashEventNames.length, 2);

      // The shipped provider is a no-op: neither name causes delivery.
      final noop = NoOpCrashReporter();
      await noop.event(connectSuccessEvent);
      await noop.event(
        paymentCompleteEvent,
        fields: const <String, Object?>{"outcome": "provisioned"},
      );
    });
  });

  group("connect_success is guarded and real", () {
    test("emitted once from the tunnel-up transition with safe fields",
        () async {
      final recorder = RecordingCrashReporter();
      final container = buildFsmContainer(recorder);
      addTearDown(container.dispose);

      await container.read(connectionNotifierProvider.notifier).connect(
            PoolTab.simple,
            auto: true,
          );
      expect(
        container.read(connectionNotifierProvider).phase,
        ConnPhase.connected,
      );
      await settle();

      expect(recorder.events.length, 1);
      expect(recorder.events.single.name, connectSuccessEvent);
      expect(
        recorder.events.single.fields.keys,
        unorderedEquals(<String>{"reason", "durationMs"}),
      );
      expect(recorder.events.single.fields["reason"], "tunnel_up");
      expect(recorder.events.single.fields["durationMs"], isA<int>());
      expectNoSecrets(recorder);
    });

    test("a failed config fetch emits no event", () async {
      final recorder = RecordingCrashReporter();
      final container = buildFsmContainer(
        recorder,
        failWithNoActiveKey: true,
      );
      addTearDown(container.dispose);

      await container.read(connectionNotifierProvider.notifier).connect(
            PoolTab.simple,
            auto: true,
          );
      expect(container.read(connectionNotifierProvider).phase, ConnPhase.error);
      await settle();

      expect(recorder.events, isEmpty);
    });

    test("a stale-generation completion emits no event", () async {
      final recorder = RecordingCrashReporter();
      final gate = Completer<Map<String, dynamic>>();
      final container = buildFsmContainer(recorder, gate: gate);
      addTearDown(container.dispose);
      final notifier = container.read(connectionNotifierProvider.notifier);

      final pending = notifier.connect(PoolTab.simple, auto: true);
      await settle();
      await notifier.cancel();
      gate.complete(_opaqueConfig);
      await pending;
      await settle();

      expect(container.read(connectionNotifierProvider).phase, ConnPhase.idle);
      expect(recorder.events, isEmpty);
    });
  });

  group("payment_complete is provisioned-only", () {
    test("emitted once from a real provisioned DB status", () async {
      final recorder = RecordingCrashReporter();
      final flow = buildPaymentFlow(
        const <String>["pending", "provisioned"],
        recorder,
      );

      final result = await flow.start(
        const PaymentRequest(kind: "new", days: 7, devices: 2),
      );
      await settle();

      expect(result.isSuccess, isTrue);
      expect(recorder.events.length, 1);
      expect(recorder.events.single.name, paymentCompleteEvent);
      expect(
        recorder.events.single.fields,
        <String, Object?>{"outcome": "provisioned"},
      );
      expectNoSecrets(recorder);
    });

    for (final status in <String>[
      "paid",
      "failed",
      "canceled",
      "refunded",
      "chargebacked",
      "disputed",
    ]) {
      test("$status emits no payment_complete", () async {
        final recorder = RecordingCrashReporter();
        final flow = buildPaymentFlow(<String>[status], recorder);

        final result = await flow.start(
          const PaymentRequest(kind: "new", days: 7, devices: 2),
        );
        await settle();

        expect(result.isSuccess, isFalse);
        expect(recorder.events, isEmpty);
      });
    }
  });
}
