---
status: complete
phase: "23-hardening-release-7-days"
source: [23-VERIFICATION.md]
started: "2026-11-30T02:57:26Z"
updated: "2026-11-30T02:59:00Z"
---

## Current Test

[testing complete — all tests skipped by user]

## Tests

### 1. DNS-leak test on a real device with a live tunnel (dnsleaktest.com)
expected: No IPv4/IPv6 DNS leak; exit resolver IPv4-only 1.1.1.1/1.0.0.1; detour holds for WireGuard; ::/0 kill switch blocks off-tunnel traffic.
result: skipped
reason: "Live tunnel, exit IP and the ::/0 kill-switch shape are covered by `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md` (B4, B5, B6, C5); the dnsleaktest.com resolver check itself is not part of that run and still needs its own manual step."

### 2. iOS NE packet-tunnel fallback on a real TestFlight device
expected: Fallback dnsServers single IPv4 172.18.0.2, no IPv6 resolver, ::/0 route retained.
result: skipped
reason: "The iOS tunnel half is `23-DEVICE-UAT.md` section 4 (D1–D6): DNS list, `::/0` route and OnDemand reinstall. Still gated on the approved packet-tunnel-provider entitlement, so a signing failure is recorded as `iOS_ENTITLEMENT_APPROVED=no`, never as a pass."

### 3. WireGuard-pool DNS resolution / detour on device (WR-05)
expected: WireGuard DNS detours through paid WireGuard endpoint tag (not `direct`), route.final targets paid endpoint; no local-network DNS leak.
result: skipped
reason: "Routed-exit evidence comes from `23-DEVICE-UAT.md` D3 (single `172.18.0.2` resolver) plus B4/C5 (default route and `ip route get` through the tunnel); the WireGuard-specific pool still needs a WireGuard server selected during that run."

### 4. Captive portal on real captive Wi-Fi
expected: Real generate_204 probe sees 302→http:// → disconnect→idle with «Авторизуйтесь в Wi-Fi» + working «Повторить»; no fake 302, no auto-reconnect.
result: skipped
reason: "пропусти тесты"

### 5. Rapid connect after portal disconnect (WR-04)
expected: A new connect during awaited native stop owns the UI; no stale portal toast/retry from older generation.
result: skipped
reason: "пропусти тесты"

### 6. Retry-After toast on a real rate-limited session (WR-02)
expected: Bounded «Повторить через N с» reads naturally and retries real failed action; log stays `{code,state,durationMs}`; no provider text.
result: skipped
reason: "пропусти тесты"

### 7. Battery-optimization OS dialog + NFR-04 <2%/h idle drain (23.4)
expected: Android REQUEST_IGNORE_BATTERY_OPTIMIZATIONS dialog grants once; iOS background behaves; idle drain <2%/hour.
result: skipped
reason: "пропусти тесты"

### 8. Crash SDK legitimacy, DSN, dashboard events and NFR-07 (23.9)
expected: Only if owner supplies vetted DSN/package in a new gated plan: two events reach dashboard with >99.5% crash-free sessions.
result: skipped
reason: "пропусти тесты"

### 9. Product-voice sign-off on discretionary RU error copy (23.1)
expected: Frozen wording for payment_required/conflict/rate_limited and «Повторить через N с» approved by owner.
result: skipped
reason: "пропусти тесты"

### 10. Privacy URL publication + Play Console privacy field (23.5)
expected: https://3set.online/privacy is live and store privacy field points to it; legal compliance confirmed.
result: skipped
reason: "пропусти тесты"

### 11. GPL-3.0 legal sign-off + source-offer host (23.6)
expected: Counsel confirms c-shared FFI description compliant and `<SOURCE-OFFER-HOST>` resolves; store GPL question answered.
result: skipped
reason: "пропусти тесты"

### 12. Play Internal / TestFlight store submissions (23.7/23.8)
expected: Signed AAB on Play Internal and signed IPA on TestFlight after owner credentials and Apple entitlement approval.
result: skipped
reason: "пропусти тесты"

### 13. Store metadata/data-safety sign-off + real screenshots (23.11)
expected: Uploaded descriptions, data-safety answers and real screenshots pass store review.
result: skipped
reason: "пропусти тесты"

### 14. Recruit 5 testers (3 Android / 2 iOS), collect feedback, declare no-P0 (23.10)
expected: Five real testers run the checklist; owner concludes «no P0 bugs» from real reports.
result: skipped
reason: "пропусти тесты"

### 15. Version tag push / release publication (23.12)
expected: Owner pushes mobile/v2.0.0 and publishes release after all blockers close.
result: skipped
reason: "пропусти тесты"

### 16. Post-fix UI surfaces: BatteryOptimizationRow, amber rail, privacy target, «Понятно» (23-UI-REVIEW)
expected: On-device new profile row, captive amber rail and 48dp privacy target render with correct RU labels and no raw text; TalkBack/VoiceOver announce them.
result: skipped
reason: "пропусти тесты"

### 17. Inherited phase 19–22 UAT before milestone close
expected: Close open live-key, native tunnel, payment and visual UAT items in 19/20/21/22-VERIFICATION.md.
result: skipped
reason: "пропусти тесты"

## Summary

total: 17
passed: 0
issues: 0
pending: 0
skipped: 17
blocked: 0

## Gaps

The tunnel, kill-switch and traffic items (tests 1–3) now have one concrete run: `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md` (closes WINDOWS 24/27/28/30/33). Note that it records only real command output; the dnsleaktest resolver check and a WireGuard-server selection remain separate manual steps.

No gaps recorded — all 17 human/owner-gated items were explicitly skipped by the user ("пропусти тесты"). They remain unverified; `23-VERIFICATION.md` stays `human_needed` and the phase/milestone is NOT marked complete by these skips. Store submissions, DSN/legal sign-off, git push and inherited phase 19–22 UAT remain external blockers.
