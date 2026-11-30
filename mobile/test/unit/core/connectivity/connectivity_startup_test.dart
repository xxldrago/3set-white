// REQ-PING-05 / CR-01: the real ConnectivityService must not publish a
// synthetic connectivity change for its startup status check. Previously the
// startup check broadcast once, so a consumer's `.skip(1)` swallowed the first
// genuine WiFi↔LTE change. This test drives the production class through its
// injectable Connectivity seam with a controlled platform stream.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/connectivity/connectivity_service.dart';

class MockConnectivity extends Mock implements Connectivity {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockConnectivity connectivity;
  late StreamController<List<ConnectivityResult>> platformChanges;
  late ConnectivityService service;
  late StreamSubscription<List<ConnectivityResult>> subscription;
  late List<List<ConnectivityResult>> published;

  final wifi = <ConnectivityResult>[ConnectivityResult.wifi];
  final mobile = <ConnectivityResult>[ConnectivityResult.mobile];

  setUp(() {
    connectivity = MockConnectivity();
    platformChanges = StreamController<List<ConnectivityResult>>.broadcast();
    when(() => connectivity.onConnectivityChanged)
        .thenAnswer((_) => platformChanges.stream);
    when(() => connectivity.checkConnectivity()).thenAnswer((_) async => wifi);

    service = ConnectivityService.internal(connectivity);
    published = <List<ConnectivityResult>>[];
    subscription = service.connectivityStream.listen(published.add);
  });

  tearDown(() {
    subscription.cancel();
    platformChanges.close();
    service.dispose();
  });

  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  test('startup status check does not publish a synthetic change', () async {
    // The constructor calls checkConnectivity(); the stream subscriber is
    // attached before that Future resolves, so a stray broadcast is observable.
    await settle();

    expect(published, isEmpty,
        reason: 'startup must update status only, never invalidate the cache');
    expect(service.currentStatus, ConnectivityStatus.connected);
    verify(() => connectivity.checkConnectivity()).called(1);
  });

  test('the first real platform change is published, not swallowed', () async {
    await settle();
    expect(published, isEmpty);

    platformChanges.add(mobile);
    await settle();

    expect(published, hasLength(1));
    expect(published.single, same(mobile));
    expect(service.currentStatus, ConnectivityStatus.connected);
  });

  test('a disconnected platform change is published as-is', () async {
    await settle();

    platformChanges.add(<ConnectivityResult>[ConnectivityResult.none]);
    await settle();

    expect(published, hasLength(1));
    expect(published.single, contains(ConnectivityResult.none));
    expect(service.currentStatus, ConnectivityStatus.disconnected);
  });

  test('identical consecutive platform events are coalesced once', () async {
    await settle();

    // connectivity_plus deduplicates by value upstream; the service's own
    // distinct() guards the same stream instance emitted twice in a row.
    platformChanges.add(mobile);
    await settle();
    platformChanges.add(mobile);
    await settle();

    expect(published, hasLength(1));
  });
}
