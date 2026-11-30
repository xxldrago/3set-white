// 23.3 / D-01 — CR-01 regression guard (2026-11-30).
//
// The native Android builder must mirror the backend's IPv4-only DNS shape.
// This is a source-level, file-readable contract: the single resolver is
// 172.18.0.2, the old IPv6 resolver (`fdfe:dcba:9876::2`) must not survive,
// and the IPv6 TUN address / ::/0 route MUST stay for the always-on kill
// switch. Real-device DNS-leak UAT remains manual-only; this only prevents
// the native builder from drifting back to an IPv6 resolver.
import "dart:io";

import "package:flutter_test/flutter_test.dart";

void main() {
  final service = File(
    "${Directory.current.path}/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt",
  ).readAsStringSync();

  test("Android TUN builder configures exactly one IPv4 DNS resolver", () {
    expect(service, contains('.addDnsServer(TUN_DNS_V4)'),
        reason: "the single IPv4 hijack resolver must be handed to the OS");
    expect(
      service.split('.addDnsServer(').length - 1,
      1,
      reason: "exactly one DNS server may be configured (D-01)",
    );
  });

  test("the removed IPv6 DNS resolver does not survive in native Android", () {
    expect(service.contains("fdfe:dcba:9876::2"), isFalse,
        reason: "IPv6 DNS resolver survived in VpnService.kt (D-01)");
    expect(service.contains("TUN_DNS_V6"), isFalse,
        reason: "IPv6 DNS constant survived in VpnService.kt (D-01)");
  });

  test("always-on kill switch IPv6 address and ::/0 route remain", () {
    expect(service, contains('private const val TUN_ADDRESS_V6 = "fdfe:dcba:9876::1"'),
        reason: "IPv6 TUN address must stay for the ::/0 kill switch");
    expect(service, contains('.addRoute(ALL_IPV6_ROUTE, ALL_IPV6_PREFIX)'),
        reason: "the ::/0 route must stay for the always-on kill switch");
    expect(service, contains('private const val ALL_IPV6_ROUTE = "::"'),
        reason: "the ::/0 route constant must stay");
  });
}
