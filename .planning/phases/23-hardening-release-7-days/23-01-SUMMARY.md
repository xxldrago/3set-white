---
phase: 23-hardening-release-7-days
plan: 01
subsystem: api
tags: [sing-box, libbox, dns, ipv4-only, tun, kill-switch, typescript, go, swift, checkconfig]
requires:
  - phase: 20-vpn-core-connect-fsm-10-days
    provides: "Backend sole config source: GET /api/mobile/config builds the complete TUN config from serverId; the client assembles nothing"
  - phase: 19-server-pools-auto-ping-7-days
    provides: "parsePools/server-pool outbound tags used as DNS detour and route targets"
provides:
  - "Single authoritative IPv4-only sing-box v1.14.4 TUN config builder: UDP 1.1.1.1/1.0.0.1, ipv4_only, detour, leading hijack-dns rule"
  - "TypeScript assertions pinning the exact DNS/route shape and retaining all no-leak invariants"
  - "Go shim fullTUNConfig vector validated by real libbox.CheckConfig (never the TUN-start export)"
  - "iOS NE fallback mirror with a single IPv4 resolver and unchanged ::/0 kill switch"
affects:
  - "23-hardening-release-7-days (captive-portal, error-map and release plans inherit this config path)"
actuals:
  tokens: 2233
  tasks: 2
  commits: 2
tech-stack:
  added: []
  patterns:
    - "Backend-owned opaque config: DNS assembly stays server-side; the native fallback only mirrors values when options are absent"
    - "Real-schema validation: libbox.CheckConfig gates the committed config vector, exact-shape unit tests cover schema-only gaps"
    - "IPv4-only DNS with detour to the paid outbound and hijack-dns first; IPv6 TUN address retained solely for the always-on kill switch"
key-files:
  created: []
  modified:
    - lib/mobile-config.ts
    - tests/unit/mobile-config-route.test.ts
    - mobile/native/libbox_shim/main_test.go
    - mobile/ios/PacketTunnel/PacketTunnelProvider.swift
key-decisions:
  - "Blocking decision gate resolved before code: user selected proceed-locked for D-01/D-02/D-03; no implementation file was written by the gate"
  - "D-01 uses Cloudflare secondary 1.0.0.1 verbatim from CONTEXT; the orchestrator-brief 1.0.1.1 was treated as a typo and is asserted absent"
  - "detour falls back to the declared 'direct' outbound only for the malformed/no-outbound case; real selections always detour through the chosen paid tag"
  - "IPv6 TUN address and ::/0 route remain in all four files; no kill-switch toggle, bypass or strict_route weakening"
  - "Real dnsleaktest.com and WireGuard-pool detour checks stay BLOCKED manual-only UAT (D-04), never simulated"
patterns-established:
  - "Exact-shape DNS unit tests are mandatory because libbox.CheckConfig is schema-only and accepted IPv6/no-hijack vectors in research probes"
requirements-completed: [23.3]
coverage:
  - id: D1
    description: "Backend builder emits exactly two new-format UDP DNS servers (1.1.1.1/1.0.0.1, server_port 53) detoured to the selected outbound, ipv4_only strategy, single IPv4 hijack address and hijack-dns as the first route rule"
    requirement: "23.3"
    verification:
      - kind: unit
        ref: "tests/unit/mobile-config-route.test.ts#builds IPv4-only DNS with detour and a leading hijack rule (D-01 / T-23-01/02/03)"
        status: pass
      - kind: unit
        ref: "npx vitest run tests/unit/mobile-config-route.test.ts (21 tests passed)"
        status: pass
    human_judgment: false
  - id: D2
    description: "The real sing-box v1.14.4 libbox.CheckConfig accepts the committed IPv4-only full TUN vector"
    requirement: "23.3"
    verification:
      - kind: unit
        ref: "mobile/native/libbox_shim/main_test.go#TestCheckConfigAcceptsFullTUNConfig; go test ./... -> ok"
        status: pass
    human_judgment: false
  - id: D3
    description: "Existing no-leak invariants (no subscription link, secret marker, load or links array in body or logs) are retained"
    verification:
      - kind: unit
        ref: "tests/unit/mobile-config-route.test.ts#returns the CheckConfig-shaped config with no raw link, load, or secret"
        status: pass
    human_judgment: false
  - id: D4
    description: "iOS NE packet-tunnel fallback mirrors the single IPv4 resolver while keeping addressV6/includedRoutesV6"
    verification: []
    human_judgment: true
    rationale: "Compile-only source: not built, signed or run until Apple approves the packet-tunnel entitlement (Phase 20 D-07); no device evidence exists."
  - id: D5
    description: "No IPv6 DNS leak and real WireGuard-pool detour behaviour on a live tunnel"
    requirement: "23.3"
    verification: []
    human_judgment: true
    rationale: "D-04 manual-only UAT: requires a physical device, a live tunnel and dnsleaktest.com; simulation in CI is explicitly forbidden."
  - id: D6
    description: "Blocking D-01/D-02/D-03 decision confirmed before any code was written"
    verification:
      - kind: other
        ref: "checkpoint:decision proceed-locked confirmed by the user; recorded in STATE.md decisions"
        status: pass
    human_judgment: false
duration: 10 min
completed: 2026-11-29
status: complete
---

# Phase 23: Hardening & Release — Plan 01 Summary

**Backend-built IPv4-only sing-box DNS config (1.1.1.1/1.0.0.1 with detour and hijack-dns) proved across TypeScript tests, a real libbox.CheckConfig vector and the iOS fallback, with the always-on kill switch untouched**

## Performance

- **Duration:** ~10 min
- **Started:** 2026-11-29T07:48:23+10:00
- **Completed:** 2026-11-29T07:59:03+10:00
- **Tasks:** 2 (Task 1 blocking decision gate + Task 2 tracer)
- **Files modified:** 4

## Accomplishments

- Blocking decision gate resolved before code: the user confirmed proceed-locked for D-01/D-02/D-03; no file was written by the gate.
- `lib/mobile-config.ts` now emits exactly two UDP Cloudflare resolvers using `server`/`server_port`, each `detour`ed to the paid outbound, with `strategy: "ipv4_only"`, `final: "cf-v4-1"`, a single IPv4 `dns_address`, and `{action:"hijack-dns"}` as the first route rule. The IPv6 TUN address (`fdfe:dcba:9876::1/126`) is retained for the always-on ::/0 kill switch.
- TS unit tests pin the exact DNS/route shape, assert no IPv6 resolver and no `1.0.1.1` typo survive, and retain all existing no-leak assertions (subscription link, `SUPERSECRET`, `load`, `links`, logs).
- Go shim `fullTUNConfig` carries the same vector; `libbox.CheckConfig` validates it (the TUN-start export is never called).
- iOS fallback `dnsServers` is now `["172.18.0.2"]` only; `addressV6`/`includedRoutesV6` and the compile-only header are unchanged.

## Task Commits

1. **Task 1: Confirm locked costly decisions D-01/D-02/D-03** — no commit (blocking gate; decision recorded in STATE.md, no source/test file written)
2. **Task 2: End-to-end IPv4-only DNS hardening** — `9de15fe` (feat)

**Plan metadata:** committed together with this SUMMARY in `docs(23-01)`.

## Files Created/Modified

- `lib/mobile-config.ts` — widened `MobileConfig` dns/route types; IPv4-only DNS section; single IPv4 hijack address; leading hijack-dns rule
- `tests/unit/mobile-config-route.test.ts` — exact DNS/route assertions, no-IPv6-resolver and no-leak guards
- `mobile/native/libbox_shim/main_test.go` — `fullTUNConfig` vector and assertions updated to the verified IPv4-only shape
- `mobile/ios/PacketTunnel/PacketTunnelProvider.swift` — single-IPv4 fallback resolver; IPv6 TUN route kept

`app/api/mobile/config/route.ts` was intentionally **unchanged** — the stable-code envelope and Retry-After behaviour are untouched.

## Decisions Made

- **proceed-locked** selected at the blocking decision gate for D-01/D-02/D-03 — honours the user's 2026-11-29 decisions verbatim.
- Secondary resolver is `1.0.0.1` from CONTEXT D-01; `1.0.1.1` is treated as an orchestrator-brief typo and is asserted absent in tests.
- For the malformed/no-outbound fallback (no `chosenTag`), DNS `detour` falls back to the declared `direct` outbound so the config never dials an undeclared target; real selections always detour to the chosen paid tag.
- Kill switch remains always-on: no toggle, no bypass, no `strict_route` weakening, IPv6 `::/0` route retained in the builder, Go vector and Swift fallback.
- Real DNS-leak and WireGuard-detour verification stay BLOCKED manual-only UAT (D-04); no simulation added.

## Deviations from Plan

None - plan executed exactly as written. (One environmental verification workaround is recorded under Issues Encountered; no source deviation.)

## Issues Encountered

- `go test ./...` initially failed at link time with `tapi error: malformed file ... arm64e.x1-macos` from the default CommandLineTools macOS 27.2 SDK. This is a toolchain/SDK mismatch, not a code failure. Re-running with `SDKROOT=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk` (and the matching Xcode clang) returned `ok github.com/3set-white/mobile/native/libbox_shim` with real `libbox.CheckConfig` validation. No repository file was changed for this workaround.

## User Setup Required

None - no external service configuration required by this plan.

## Next Phase Readiness

- The IPv4-only config path is proven end-to-end at source level and can be inherited by the remaining phase-23 plans (captive-portal probe, ARTEMIDA error map, release artifacts).
- BLOCKED external/manual items carried forward: real `dnsleaktest.com` + WireGuard-detour device UAT (D-04), iOS entitlement-gated tunnel verification (Phase 20 D-07). Neither is marked passed.

## Self-Check: PASSED

---
*Phase: 23-hardening-release-7-days*
*Completed: 2026-11-29*
