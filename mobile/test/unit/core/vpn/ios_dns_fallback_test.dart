// 23.3 / D-01 — Nyquist audit 2026-11-30.
//
// The 23-01 summary marks the iOS NE fallback DNS mirror as human-judgment /
// compile-only with NO automated verification, yet this is a source-level,
// file-readable contract: the fallback `dnsServers` must be IPv4-only and the
// old IPv6 resolver (`fdfe:dcba:9876::2`) must not survive. A regression that
// reintroduced the IPv6 resolver would produce an IPv6 DNS leak on TestFlight
// while Android/backend stayed clean — real device UAT is still required, but
// the source contract is automatable and was untested.
import "dart:io";

import "package:flutter_test/flutter_test.dart";

void main() {
  final provider = File(
    "${Directory.current.path}/ios/PacketTunnel/PacketTunnelProvider.swift",
  ).readAsStringSync();

  test("iOS fallback dnsServers is IPv4-only 172.18.0.2", () {
    expect(provider, contains('dnsServers: ["172.18.0.2"]'),
        reason: "iOS fallback must mirror the single IPv4 hijack resolver");
  });

  test("the removed IPv6 DNS resolver does not survive in the fallback", () {
    // Only the resolver ::2 was removed; the TUN address ::1 and the ::/0
    // route are intentionally retained for the always-on kill switch.
    expect(provider.contains("fdfe:dcba:9876::2"), isFalse,
        reason: "IPv6 DNS resolver survived in the iOS fallback (D-01)");
    expect(provider.contains("1.0.1.1"), isFalse,
        reason: "orchestrator-brief typo secondary address survived");
  });

  test("always-on kill switch IPv6 address and ::/0 route remain", () {
    expect(provider, contains('addressV6: "fdfe:dcba:9876::1"'),
        reason: "IPv6 TUN address must stay for the ::/0 kill switch");
    expect(provider, contains('includedRoutesV6: [(destination: "::", prefix: 0)]'),
        reason: "the ::/0 route must stay for the always-on kill switch");
  });
}
