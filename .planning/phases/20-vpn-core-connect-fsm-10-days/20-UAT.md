---
status: complete
phase: 20-vpn-core-connect-fsm-10-days
source: [20-VERIFICATION.md]
started: 2026-11-27T06:30:00Z
updated: 2026-11-27T06:45:00Z
---

## Current Test

[testing complete — all tests deferred by user]

## Tests

### 1. Android native tunnel build + on-device connect
expected: arm64-v8a/armeabi-v7a .so artifacts build; real Builder.establish() fd is handed to libbox_start_with_tun; tunnel carries traffic through the selected server (CR-01 route fix), not direct; method channel and «VPN активен · 3set» notification work.
result: skipped
reason: "Covered by the single-run real-device checklist `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md` — Android build steps A3–A7, tunnel/fd steps B2–B5 and kill-switch steps C5–C6 close WINDOWS 24/27/30 in one run."

### 2. Foreground notification lifecycle + «Отключить»
expected: Notification «VPN активен · 3set» is ongoing/non-swipeable; tapping «Отключить» drives disconnecting → idle and stops the core before idle.
result: skipped
reason: "Same single run: `23-DEVICE-UAT.md` steps C3/C4 check the ongoing notification, the «Отключить» action, and that no tunnel or notification survives teardown."

### 3. Android kill-switch leak + unexpected core stop
expected: No traffic leaks on disconnect/revoke; kill-switch toast; no orphan tunnel; unexpected core stop emits onCoreStopped → 1/2/4 s backoff → terminal toast «VPN остановлен, попробуйте снова».
result: skipped
reason: "Route/kill-switch shape and revoke are in `23-DEVICE-UAT.md` steps B4, C2, C5, C6; the unexpected-stop backoff itself stays covered by the fake-bridge unit tests, since deliberately killing the native core is not part of the device run."

### 4. Real WiFi↔LTE reconnect
expected: 500 ms debounce; VPN-only self-changes ignored; ping cache + last-good cleared while selection/current_tab persist; best server reselected by RTT; /config refetched; exactly one «Сеть изменена — переподключение» toast.
result: skipped
reason: "Deferred by user — will be tested later"

### 5. iOS entitlement + tunnel UAT
expected: After Apple approves packet-tunnel-provider, build/sign the extension; NEPacketTunnelProvider starts with IPv4+IPv6 settings; installAlwaysOnRules() blocks non-VPN traffic; fd handoff viability confirmed.
result: skipped
reason: "The iOS half of the same run is `23-DEVICE-UAT.md` section 4 (D1–D6), still gated on Apple approving packet-tunnel-provider — D1 records `iOS_ENTITLEMENT_APPROVED=no` instead of a fake pass if signing fails."

### 6. Live IP-through-tunnel + 1 Hz counters
expected: Connected Panel IP matches the real in-tunnel address (or «—» on failure); ↓/↑ MB update once per second from libbox StatusMessage counters; timer resets on reconnect.
result: skipped
reason: "Covered by `23-DEVICE-UAT.md` steps B1/B6 (real exit IP vs pre-connect IP), B7/B8 (1 Hz panel counters plus `/proc/net/dev` growth) and B10 (no silent `approx` fallback during the run)."

### 7. Live ARTEMIDA links[] on a paid key
expected: `GET /api/mobile/config?serverId=...` resolves against the real links[] and returns a complete routed config; 401/403/no_active_key behave as specified; no secret in body or logs.
result: skipped
reason: "Deferred by user — will be tested later"

### 8. Phase 19 deferred UAT
expected: The 7 items in `19-VERIFICATION.md` (live links[], real ping/fallback, WiFi↔LTE invalidation, Android native build, shop-button decision, group URLTest, read-time TTL) are resolved before milestone close.
result: skipped
reason: "Deferred by user — will be tested later"

## Summary

total: 8
passed: 0
issues: 0
pending: 0
skipped: 8
blocked: 0

## Deferred Follow-Ups

Pointer: the tunnel, notification, kill-switch and traffic tests (1, 2, 3, 5, 6) are executed by the single-run checklist `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md`, which also closes WINDOWS 24/27/28/30/33.

- test: 1
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 2
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 3
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 4
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 5
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 6
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 7
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 8
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27

## Gaps

[none]
