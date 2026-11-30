// ignore_for_file: do_not_use_environment, unnecessary_null_checks
// Runtime-supplied dart-defines are the deliberate UAT contract here: the JWT
// is never a source literal, and the explicit `!` asserts the real RTT sample.

// UAT #19 (tests 2 and 4) against a real Android device/emulator: a real
// outbound from the live backend produces a real, non-approximate libbox RTT.
//
// This is a service-level native probe, not a UI flow: it drives
// LibboxPingService with its DEFAULT LibboxCoreClient, so the real
// libboxshim.so is loaded and a real URLTest against generate_204 is measured.
// No fake LibboxPingClient, no fabricated clock and no simulated RTT.
//
//   cd mobile && flutter test integration_test/uat19_libbox_rtt_test.dart \
//     -d emulator-5554 \
//     --dart-define=UAT_API=http://10.0.2.2:3200 \
//     --dart-define=UAT_TOKEN="$UAT_TOKEN"
//
// 10.0.2.2 is the Android emulator's host loopback, so the backend reachable
// from the host at 127.0.0.1:3200 is reachable there. The JWT comes only from
// the UAT_TOKEN dart-define; no token, outbound or link is ever logged.

import "package:dio/dio.dart";
import "package:flutter/foundation.dart";
import "package:flutter_test/flutter_test.dart";
import "package:integration_test/integration_test.dart";
import "package:mobile/core/ping/libbox_core.dart";
import "package:mobile/core/ping/libbox_ping_service.dart";
import "package:mobile/features/servers/server.dart";

const String uatApi = String.fromEnvironment(
  "UAT_API",
  defaultValue: "http://10.0.2.2:3200",
);
const String uatToken = String.fromEnvironment("UAT_TOKEN");

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // Release the shim's single native command client after the probe, even when
  // the test fails. Guard on isAvailable (subsumes isStarted) so this is safe
  // even if init/start never completed. Only the exception type is reported.
  tearDownAll(() async {
    if (!LibboxPingCore.instance.isAvailable) return;
    try {
      await LibboxPingCore.instance.stop();
    } on Object catch (e) {
      debugPrint("UAT19 native cleanup failed: ${e.runtimeType}");
    }
  });

  testWidgets("UAT19: real libbox URLTest RTT on Android", (_) async {
    if (uatToken.isEmpty) {
      fail("UAT_TOKEN dart-define is required");
    }

    late final Response<Map<String, dynamic>> response;
    try {
      response = await Dio(BaseOptions(baseUrl: uatApi))
          .get<Map<String, dynamic>>(
            "/api/mobile/servers",
            options: Options(
              headers: <String, String>{"Authorization": "Bearer $uatToken"},
            ),
          );
    } on DioException catch (e) {
      // Status code only: the request options, headers and response body carry
      // the JWT, outbound secrets and subscription links.
      fail("GET /api/mobile/servers failed: status ${e.response?.statusCode}");
    }

    final pools = ServerPools.fromJson(response.data!);
    expect(
      pools.hasActiveKey,
      isTrue,
      reason: "backend reported no active key",
    );

    final server = pools.simple.isNotEmpty
        ? pools.simple.first
        : (pools.whitelist.isNotEmpty ? pools.whitelist.first : null);
    if (server == null) {
      fail("backend returned no servers");
    }

    // Default constructor is essential: LibboxCoreClient wraps
    // LibboxPingCore.instance, whose libboxshim.so path is the production one.
    final result = await LibboxPingService().ping(
      server.id,
      server.outbound,
      timeout: const Duration(seconds: 5),
    );

    expect(result, isNotNull);
    expect(result!.online, isTrue);
    expect(result.rttMs, isNotNull);
    expect(result.rttMs!, greaterThan(0));
    expect(result.approx, isFalse);

    // Safe facts only: id and observed RTT. Never token, outbound, host,
    // pools JSON, raw response or any subscription/share link.
    debugPrint("UAT19 probe server id=${server.id} rttMs=${result.rttMs}");
  });
}
