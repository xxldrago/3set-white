---
status: complete
phase: "23-hardening-release-7-days"
source: [23-VERIFICATION.md]
started: "2026-11-30T02:57:26Z"
updated: "2026-12-04T02:40:00Z"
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
reason: "Not verified: needs a real captive Wi-Fi network. The probe and FSM branch are source-covered by the 23-02 tests, and `23-DEVICE-UAT.md` section 7 deliberately leaves portals out of the run."

### 5. Rapid connect after portal disconnect (WR-04)
expected: A new connect during awaited native stop owns the UI; no stale portal toast/retry from older generation.
result: skipped
reason: "Not verified: same captive-portal prerequisite as test 4. The generation guard (WR-04) is proven only by `connection_notifier` unit tests, never on a real portal."

### 6. Retry-After toast on a real rate-limited session (WR-02)
expected: Bounded «Повторить через N с» reads naturally and retries real failed action; log stays `{code,state,durationMs}`; no provider text.
result: skipped
reason: "Not verified: needs a real provider 429 carrying `Retry-After`. The bounded copy is source-verified in `lib/core/vpn/error_mapping.dart` (`retryAfterToast`, clamped to 60 s) and never seen live."

### 7. Battery-optimization OS dialog + NFR-04 <2%/h idle drain (23.4)
expected: Android REQUEST_IGNORE_BATTERY_OPTIMIZATIONS dialog grants once; iOS background behaves; idle drain <2%/hour.
result: skipped
reason: "Half decided, nothing measured: the owner accepted the additive request on 2026-12-04 (WINDOWS 48 waived) and `23-DEVICE-UAT.md` step C7 opens the OS dialog, but the dialog itself, the iOS background behaviour and the `<2%/h` idle drain (NFR-04) still need a real-device measurement."

### 8. Crash SDK legitimacy, DSN, dashboard events and NFR-07 (23.9)
expected: Only if owner supplies vetted DSN/package in a new gated plan: two events reach dashboard with >99.5% crash-free sessions.
result: skipped
reason: "Not planned, not merely pending: no vetted DSN/Firebase project exists and 23-04 recorded the owner's no-op decision (D-08), so NFR-07 crash-free sessions stay unmeasured by decision; reopening it needs a new gated plan."

### 9. Product-voice sign-off on discretionary RU error copy (23.1)
expected: Frozen wording for payment_required/conflict/rate_limited and «Повторить через N с» approved by owner.
result: skipped
reason: "Not verified: the strings are frozen in `lib/core/vpn/error_mapping.dart`, but the owner has not signed off the discretionary RU copy (payment_required/conflict/rate_limited, «Повторить через N с»)."

### 10. Privacy URL publication + Play Console privacy field (23.5)
expected: https://3set.online/privacy is live and store privacy field points to it; legal compliance confirmed.
result: skipped
reason: "Not verified: the app links to the CONTEXT-locked `https://3set.online/privacy` (23-03), but publication of that page and the Play privacy field are owner-side (WINDOWS 44) and nobody has opened the URL or the console field."

### 11. GPL-3.0 legal sign-off + source-offer host (23.6)
expected: Counsel confirms c-shared FFI description compliant and `<SOURCE-OFFER-HOST>` resolves; store GPL question answered.
result: skipped
reason: "Blocked, not tested: `https://<SOURCE-OFFER-HOST>/source-offer` is still a placeholder (WINDOWS 41) and no legal review has happened, so neither the host nor the store GPL question can be answered today."

### 12. Play Internal / TestFlight store submissions (23.7/23.8)
expected: Signed AAB on Play Internal and signed IPA on TestFlight after owner credentials and Apple entitlement approval.
result: skipped
reason: "Blocked: `android.yml` fails on purpose without release signing (WINDOWS 42, the tag-triggered run `47249880724` failed exactly there) and `ios.yml` needs the approved packet-tunnel entitlement (WINDOWS 43); no upload was attempted."

### 13. Store metadata/data-safety sign-off + real screenshots (23.11)
expected: Uploaded descriptions, data-safety answers and real screenshots pass store review.
result: skipped
reason: "Blocked: the data-safety draft and the iOS privacy manifest still wait for owner/legal sign-off (WINDOWS 44/45), so there is no final material to upload or review."

### 14. Recruit 5 testers (3 Android / 2 iOS), collect feedback, declare no-P0 (23.10)
expected: Five real testers run the checklist; owner concludes «no P0 bugs» from real reports.
result: skipped
reason: "Not verified: zero of five slots are filled (`23-TESTERS-CHECKLIST.md` keeps every slot BLOCKED, WINDOWS 47) and no feedback exists; no result may be declared without real reports."

### 15. Version tag push / release publication (23.12)
expected: Owner pushes mobile/v2.0.0 and publishes release after all blockers close.
result: skipped
reason: "Half done on 2026-12-04: the tag is in origin (`refs/tags/mobile/v2.0.0` = e6b7787, an ancestor of main) and WINDOWS 46 was closed. GitHub release publication was deliberately not performed while 41–45/47 stay open, so the test as written is not complete."

### 16. Post-fix UI surfaces: BatteryOptimizationRow, amber rail, privacy target, «Понятно» (23-UI-REVIEW)
expected: On-device new profile row, captive amber rail and 48dp privacy target render with correct RU labels and no raw text; TalkBack/VoiceOver announce them.
result: skipped
reason: "Not verified on device: `BatteryOptimizationRow`, the captive amber rail and the 48dp privacy target are source/test-covered (23-UI-REVIEW), but real rendering and TalkBack/VoiceOver announcements need a handset pass — `23-DEVICE-UAT.md` C7 only opens the battery dialog."

### 17. Inherited phase 19–22 UAT before milestone close
expected: Close open live-key, native tunnel, payment and visual UAT items in 19/20/21/22-VERIFICATION.md.
result: skipped
reason: "Not closed: 19-UAT finished 5 of 7 on 2026-12-02 and 20-UAT #7 is a pass, but 20's device items now run through `23-DEVICE-UAT.md`, phases 21/22 UAT were never run, and the payment/visual items stay external."

## Summary

total: 17
passed: 0
issues: 0
pending: 0
skipped: 17
blocked: 0

## Gaps

The tunnel, kill-switch and traffic items (tests 1–3) now have one concrete run: `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md` (closes WINDOWS 24/27/28/30/33). Note that it records only real command output; the dnsleaktest resolver check and a WireGuard-server selection remain separate manual steps.

No gaps recorded — the human/owner-gated items were skipped by the user ("пропусти тесты") and each now states what is actually known: source-level coverage, owner decisions, or a hard external blocker. They remain unverified; `23-VERIFICATION.md` stays `human_needed` and the phase/milestone is NOT marked complete by these skips. Store submissions, data-safety/privacy sign-off, the GPL source-offer host, release publication and the inherited phase 19–22 UAT remain external blockers.
