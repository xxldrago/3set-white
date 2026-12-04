---
phase: 23-hardening-release-7-days
verified: 2026-11-30T02:55:44Z
status: human_needed
score: 33/33 must-haves verified
behavior_unverified: 0
overrides_applied: 0
decision_coverage:
  honored: 4
  total: 4
  not_honored: []
re_verification:
  previous_status: none
  previous_score: n/a
  gaps_closed: []
  gaps_remaining: []
  regressions: []
human_verification:
  - test: "DNS-leak test on a real device with a live tunnel (dnsleaktest.com)"
    expected: "No IPv4/IPv6 DNS leak; exit resolver is IPv4-only 1.1.1.1/1.0.0.1, detour holds for WireGuard pools; ::/0 kill switch still blocks off-tunnel traffic."
    why_human: "D-04 locks this as manual-only UAT — simulation is explicitly forbidden. Source/native vectors are proven by 23 vitest + 5 Go tests; real tunnel behavior needs a device."
  - test: "iOS NE packet-tunnel fallback on a real TestFlight device"
    expected: "Fallback dnsServers is single IPv4 172.18.0.2, IPv6 resolver ::2 absent, ::/0 included route retained."
    why_human: "Packet-tunnel entitlement is unapproved (Phase 20 D-07); no signed build/device evidence exists. Source contract is file-asserted by ios_dns_fallback_test.dart."
  - test: "WireGuard-pool DNS resolution / detour on device (WR-05)"
    expected: "WireGuard DNS detours through the paid WireGuard endpoint tag (not `direct`), route.final targets the paid endpoint; no DNS leak to the device's local network for «Обход белых списков»."
    why_human: "8ab788e changes a real config path; endpoint-tag resolution is proven by real libbox.CheckConfig + OutboundManager.Outbound probes in 23-SECURITY-FIX.md and by unit tests, but a live WireGuard pool/tunnel still needs a device."
  - test: "Captive portal on real captive Wi-Fi"
    expected: "Real generate_204 probe sees 302→http:// → disconnect→idle with «Авторизуйтесь в Wi-Fi» + working «Повторить»; no fake 302, no auto-reconnect."
    why_human: "D-02/D-03 and D-04 forbid a simulated portal; FSM/classifier are unit-proven (6/6), OS WiFi interception needs a device."
  - test: "Rapid connect after portal disconnect (WR-04)"
    expected: "A new connect started during the awaited native stop owns the UI; no stale portal toast or retry callback fires from the older generation."
    why_human: "732518f adds a post-await generation guard; a deterministic test covers it but on-device concurrency/timing must be confirmed by a human."
  - test: "Retry-After toast on a real rate-limited session (WR-02)"
    expected: "Bounded «Повторить через N с» reads naturally and retries the real failed action; log stays exactly {code,state,durationMs}; no provider text."
    why_human: "db77b9d threads a numeric interval to frozen RU copy; deterministic test covers 9s/60s clamp/zero, but natural copy on a real 429 needs a live session."
  - test: "Battery-optimization OS dialog + NFR-04 <2%/h idle drain (23.4)"
    expected: "Android REQUEST_IGNORE_BATTERY_OPTIMIZATIONS dialog grants once (single-shot); iOS background process behaves; idle drain measured <2%/hour."
    why_human: "The owner approved the additive request on 2026-12-04 (WINDOWS 48 waived), so the method is no longer an open deviation; the OS dialog (23-DEVICE-UAT.md step C7) and the physical <2%/h measurement still cannot be automated."
  - test: "Crash SDK legitimacy, DSN, dashboard events and NFR-07 (23.9)"
    expected: "Only if the owner supplies a vetted DSN/package in a new gated plan: connect_success/payment_complete arrive in a dashboard with >99.5% crash-free sessions."
    why_human: "No DSN/Firebase project; stay-no-op gate chosen by owner. No SDK installed, no fabricated event/dashboard claim; NFR-07 is unmeasured."
  - test: "Product-voice sign-off on discretionary RU error copy (23.1)"
    expected: "Frozen wording for payment_required/conflict/rate_limited and the «Повторить через N с» toast is approved by the owner."
    why_human: "Only VPN/DNS decisions were discussed by the owner; copy allowlists are in code but sign-off is external."
  - test: "Privacy URL publication + Play Console privacy field (23.5)"
    expected: "https://3set.online/privacy is live and the store privacy field points to it; legal compliance confirmed."
    why_human: "The in-app link is source-proven (2/2); web deployment and the store form are external."
  - test: "GPL-3.0 legal sign-off + source-offer host (23.6)"
    expected: "Counsel confirms the c-shared FFI description is compliant and <SOURCE-OFFER-HOST> resolves; store GPL question answered."
    why_human: "GPL-3.0-NOTICE is a source artifact that explicitly leaves the legal conclusion open; no fabricated approval."
  - test: "Play Internal / TestFlight store submissions (23.7/23.8)"
    expected: "Signed AAB on Play Internal and signed IPA on TestFlight after owner credentials and Apple entitlement approval."
    why_human: "Workflows are source-only BLOCKED templates with secret names only; no keystore, service account, App Store credentials or entitlement. No build was uploaded."
  - test: "Store metadata/data-safety sign-off + real screenshots (23.11)"
    expected: "Uploaded descriptions, data-safety answers and real screenshots pass store review."
    why_human: "Drafts are source-proven and IN-03 removed DRAFT/BLOCKED headers from uploadable bodies; locale/length/real screenshots and sign-off are owner-gated."
  - test: "Recruit 5 testers (3 Android / 2 iOS), collect feedback, declare no-P0 (23.10)"
    expected: "Five real testers run the checklist on devices; owner concludes «no P0 bugs» from real reports."
    why_human: "Checklist has exactly 5 empty BLOCKED slots (24 markers); no names, results, or P0 verdict were invented."
  - test: "Release publication after the tag push (23.12)"
    expected: "Owner publishes the GitHub release after all blockers close; the tag itself is already in origin."
    why_human: "Tag `mobile/v2.0.0` was pushed on 2026-12-04 (`refs/tags/mobile/v2.0.0` = e6b7787, ancestor of main; WINDOWS 46 closed), so only release publication is left, deliberately withheld while WINDOWS 41–45/47 stay open."
  - test: "Post-fix UI surfaces: BatteryOptimizationRow, amber warning rail, enlarged privacy target, «Понятно» action (23-UI-REVIEW)"
    expected: "On-device the new profile row, captive-portal amber rail and 48dp privacy target render with correct Russian labels and no raw text; TalkBack/VoiceOver announce them."
    why_human: "No screenshot/browser MCP was available; 23-UI-REVIEW was a static audit and widget tests assert semantics/copy, not rendered pixels or screen-reader output."
  - test: "Inherited phase 19–22 UAT before milestone close (inherited)"
    expected: "Close the open live-key, native tunnel, payment and visual UAT items recorded in 19/20/21/22-VERIFICATION.md."
    why_human: "Device, live-key and external-service items explicitly deferred by earlier phases; phase 23 does not own them."
---

# Phase 23: Hardening & Release — Verification Report

**Phase Goal:** Production-ready apps on Play Store (Internal) + TestFlight.
**Verified:** 2026-11-30T02:55:44Z
**Status:** human_needed
**Re-verification:** No — initial verification (no prior 23-VERIFICATION.md existed)

**Evidence policy:** SUMMARY / VALIDATION / REVIEW / SECURITY claims were treated as narration. Every
artifact was re-read in the working tree, key links were traced through imports and call sites, artifacts
were re-checked with `gsd-tools query verify.artifacts` (25/25 pass) and `verify.key-links`, and focused
behavioral suites were executed in this session (23 vitest + 55 Dart + 5 Go tests, all green). No
implementation file was modified by this verification; `git status --short` shows only 13 pre-existing
untracked research cache files.

**Focused re-verification 2026-11-30:** after `8ab788e` (WireGuard DNS detour restored to the paid
endpoint tag; `mobile/.gitignore` ignores `/android/key.properties`) and its evidence report `99312fa`,
only the affected checks were re-run: `npx vitest run tests/unit/mobile-config-route.test.ts` → 23/23
pass; `SDKROOT=<Xcode26.5> go test -count=1 ./...` (libbox shim) → `ok`; artifact/wiring re-check →
`verify.artifacts` 4/4 pass, `dnsDetour = chosenTag ?? "direct"` at `mobile-config.ts:114`, both
resolvers detour to the paid tag, `buildMobileConfig` still the sole config source. Score and all 17
structured human-verification/BLOCKED items are unchanged; no new gap was introduced. The only report
edits are the updated WR-05 behavior description and the new commit references.

**Update 2026-12-04:** three facts superseded this report's snapshot. (1) `mobile/v2.0.0` was pushed to
origin (`refs/tags/mobile/v2.0.0` = `e6b7787`, ancestor of `main`; `origin/main...HEAD` = `0 0`), closing
WINDOWS 46 — no GitHub release was published while 41–45/47 stay open. (2) The additive
battery-exemption method (WINDOWS 48) was approved by the owner and waived, so the "open,
owner-unapproved" wording on WR-06 and on the battery human item no longer applies; the dialog and the
physical <2%/h measurement remain unmeasured. (3) 20-UAT #7 (live ARTEMIDA `links[]` on a paid key) is a
`pass` on 2026-11-30 live-provider data, which is the real payload this phase's DNS detour consumes. The
2026-12-04 checklist `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md` is the single run that
closes WINDOWS 24/27/28/30/33.

Phase mode is not `mvp` (ROADMAP `mode: null`) and the ROADMAP `success_criteria` array is empty, so
must-haves are the deduplicated union of the six PLAN frontmatter truth blocks (33 unique truths). Literal
ROADMAP task wording that conflicts with locked decisions and the source-only phase scope (23.7 "AAB on
Play Console", 23.8 "Build on TestFlight", 23.9 "Events in dashboard", 23.10 "No P0 bugs", 23.5/23.6 legal sign-off) is superseded by `23-CONTEXT.md` D-01–D-04, `COVERAGE.md` opt-outs,
`SECURITY.md` accepted risks AR-23-01/02 and the six PLAN scopes. Those external halves are recorded as
human-verification items below — never as fake passes and never as code gaps.

## Goal Achievement

### Observable Truths

| # | Truth | Status | Evidence |
|---|-------|--------|----------|
| 1 | Backend TUN config uses only IPv4 DNS 1.1.1.1 / 1.0.0.1 with `strategy: ipv4_only` | ✓ VERIFIED | `lib/mobile-config.ts:119-138`; 23 vitest vectors pass. |
| 2 | No IPv6 DNS resolver survives backend config, Go vector, iOS fallback or Android builder | ✓ VERIFIED | `mobile-config.ts` (no fdfe::2 resolver), `main_test.go`, `PacketTunnelProvider.swift:32`, `VpnService.kt:152` (TUN_DNS_V6 removed — CR-01 `59747b3`). |
| 3 | UDP DNS servers carry detour to paid outbound/tunnel; `hijack-dns` is first route rule | ✓ VERIFIED | `mobile-config.ts:114,130,137,148-149` — `dnsDetour = chosenTag ?? "direct"` (WR-05 re-fixed in `8ab788e`: WireGuard detours to the paid endpoint tag, not `direct`); 23 vitest pass. |
| 4 | Always-on kill switch still routes ::/0; no toggle, bypass or weakened strict_route | ✓ VERIFIED | `mobile-config.ts:65,70` (`fdfe:dcba:9876::1/126`, `strict_route: true`), `PacketTunnelProvider.swift:39` (`::/0`), `VpnService.kt:149`; no toggle in any phase-23 commit. |
| 5 | Config construction stays a pure backend builder; client assembles nothing | ✓ VERIFIED | `buildMobileConfig` pure (`:90-148`); sole call at `app/api/mobile/config/route.ts:113`. |
| 6 | Real HTTP probe classifies only a 302 with non-secure Location as portal | ✓ VERIFIED | `captive_portal_probe.dart:49-74` (`followRedirects=false`, body unread); `captive_portal_test.dart` 6/6 pass. |
| 7 | Portal detection disconnects to idle, fixed RU toast + real retry, never auto-reconnects | ✓ VERIFIED | `connection_notifier.dart:383-419`, `error_mapping.dart:108-111`; test asserts disconnect→idle + one toast + real callback. |
| 8 | Duplicate/concurrent captive results cannot produce a second disconnect/toast (gen + phase guards) | ✓ VERIFIED | `connection_notifier.dart:386,404`; post-await guard WR-04 `732518f`; duplicate-result tests pass. |
| 9 | Cancelling the D-15 reconnect debounce prevents a racing reconnect after portal disconnect | ✓ VERIFIED | `connection_notifier.dart:393-394`; debounce-race test passes. |
| 10 | Body codes 401/402/409/429/502/503 → stable ErrorCode with bounded retry, provider text discarded | ✓ VERIFIED | `api_error_map.dart:8-73`; `config_repository.dart:56-76`; 8/8 + 3/3 tests pass. |
| 11 | Missing/null/unknown wire codes fail closed with no exception and no provider copy | ✓ VERIFIED | `apiWireCodeFrom` `:27-33`, `mapApiError` `:70` → `configInvalid`; tests pass. |
| 12 | Wire codes matched by exact string equality; mapper pure, idempotent, no shared mutable state | ✓ VERIFIED | `api_error_map.dart:29-31,61-73` (enum equality, no normalization). |
| 13 | No config/link/token/fd/raw provider message reaches toast, log or UI string | ✓ VERIFIED | `error_mapping.dart:124-137` (`{code,state,durationMs}`), `crash_reporter.dart:24-35`; secrecy assertions pass. |
| 14 | Android declares battery exemption additively + one guarded method-channel call with fixed RU explanation | ✓ VERIFIED | `AndroidManifest.xml:18`; `battery_optimization.dart` (one stable method, frozen explanation); 4/4 tests pass. |
| 15 | Repeated/concurrent battery requests are single-shot guarded | ✓ VERIFIED | `battery_optimization.dart` `request()` claims `_requested` before await; widget test asserts exactly-once. |
| 16 | Registration screen links to real privacy URL via injectable launcher; no stub | ✓ VERIFIED | `register_screen.dart:14,84-92` (`https://3set.online/privacy`); `privacy_link_test.dart` 2/2 pass. |
| 17 | GPL-3.0 notice exists with written source offer and accurate dynamic-linking statement | ✓ VERIFIED | `GPL-3.0-NOTICE:1-63`; IN-01 `81bee67` replaced absolute claim with factual c-shared description, legal conclusion left open. |
| 18 | No iOS background-mode entitlement added; NE packet tunnel remains its own process | ✓ VERIFIED | `ios.yml:7-10` documents blocker; no `UIBackgroundModes` added; fallback is NE-only. |
| 19 | No account data, link, token or config in battery/privacy UI copy | ✓ VERIFIED | `battery_optimization.dart` frozen `batteryStatus*` constants fail closed; `register_screen.dart` fixed launch-error copy; tests assert no raw text. |
| 20 | CrashReporter interface + no-op provider exist with no third-party SDK | ✓ VERIFIED | `crash_reporter.dart:27-56`; no `sentry`/`firebase_crashlytics` in `pubspec.yaml`. |
| 21 | Exactly two event names emitted: connect_success from guarded tunnel-up; payment_complete from provisioned outcome | ✓ VERIFIED | `connection_notifier.dart:354-368`, `payment_flow.dart:294-316` (`result.isSuccess`); `crash_reporter_test.dart` 11/11 pass. |
| 22 | Event fields restricted to stable codes/durations; no config/token/link/amount/raw error | ✓ VERIFIED | fields at `connection_notifier.dart:364-367` and `payment_flow.dart:316`; `expectNoSecrets` test passes. |
| 23 | No Sentry DSN, Firebase project or fabricated event introduced | ✓ VERIFIED | No-op reporter; `COVERAGE.md:9-11` opt-outs; no DSN/credential in repo. |
| 24 | Installing any crash SDK requires a never-auto-approved blocking-human package gate | ✓ VERIFIED | 23-04 `stay-no-op` gate in 23-04-SUMMARY/STATE; no `pub add` in any phase commit. |
| 25 | Android + iOS workflows exist as valid source templates referencing secret names only | ✓ VERIFIED | `android.yml`, `ios.yml` BLOCKED headers + `secrets.*` names only; YAML load OK. |
| 26 | Fastlane lanes valid, no credential values, signing material or fabricated upload results | ✓ VERIFIED | `ruby -c` Syntax OK for both Fastfiles; ENV/secrets indirection only. |
| 27 | Store metadata / privacy manifest / data-safety drafts exist, no fabricated screenshots or sign-off | ✓ VERIFIED | 5 drafts + `STATUS.md`; `plutil -lint PrivacyInfo.xcprivacy` OK; IN-03 `0e2978f` moved DRAFT headers to sidecar. |
| 28 | No gem install, real store upload or iOS entitlement workaround performed | ✓ VERIFIED | Source-only templates with BLOCKED preflight gates; no install/upload commit; no UIBackgroundModes addition. |
| 29 | iOS workflow records the packet-tunnel entitlement blocker rather than fabricating a TestFlight build | ✓ VERIFIED | `ios.yml:53-58` hard gate on `IOS_ENTITLEMENT_APPROVED`. |
| 30 | `pubspec.yaml` + `package.json` set to 2.0.0 with build suffix preserved | ✓ VERIFIED | `pubspec.yaml:5` `2.0.0+1`; `package.json:3` `2.0.0`; lockfile root `2.0.0` (IN-02 `0a2fd3e`); `tsc --noEmit` exit 0. |
| 31 | Tag `mobile/v2.0.0` is in origin and no release publication was performed | ✓ VERIFIED (updated 2026-12-04) | `refs/tags/mobile/v2.0.0` = `e6b7787` (ancestor of main), tagged pubspec `2.0.0+1`; `origin/main...HEAD` = `0 0`; WINDOWS 46 closed; no GitHub release while 41–45/47 stay open. |
| 32 | Checklist has five placeholder tester slots and no fabricated names/accounts/sign-offs | ✓ VERIFIED | `23-TESTERS-CHECKLIST.md`: 5 empty slot rows (3 Android / 2 iOS), 24 BLOCKED markers. |
| 33 | Real tester recruitment / feedback / store submission remain BLOCKED on owner access | ✓ VERIFIED | Checklist `:55-63` all BLOCKED; no result pre-filled; every human step listed in frontmatter. |

**Score:** 33/33 truths verified (0 present-but-behavior-unverified, 0 overrides). Behavior-dependent
truths (6–9, 15, 21) are confirmed by passing deterministic tests, not by symbol presence.
**Status driver:** `human_needed` — no code truth failed, but the phase is user-facing and every external
acceptance half (device/store/DSN/legal/testers/push/visual) is explicitly BLOCKED and cannot be executed
here (Step 9 rule 2). None was faked or simulated.

### Required Artifacts

`gsd-tools query verify.artifacts` reported `all_passed: true` for all six plans (25/25 artifacts exist
and pass `contains` checks). Substance was re-checked by reading the files; all are non-trivial (e.g.
`mobile-config.ts` 166 lines, `connection_notifier.dart` 689+ lines, `error_mapping.dart` 191 lines).

| Artifact group | Expected | Status | Details |
|----------------|----------|--------|---------|
| `lib/mobile-config.ts`, `mobile-config-route.test.ts`, `main_test.go`, `PacketTunnelProvider.swift` | IPv4-only builder + TS/Go/Swift proof | ✓ VERIFIED | 4/4 pass; real `libbox.CheckConfig` test green with SDKROOT workaround. |
| `captive_portal_probe.dart`, `api_error_map.dart`, `connection_notifier.dart`, `error_mapping.dart` | Portal FSM + stable-code mapper | ✓ VERIFIED | 4/4 pass; guarded branches and frozen copy read in code. |
| `AndroidManifest.xml`, `battery_optimization.dart`, `register_screen.dart`, `GPL-3.0-NOTICE` | Battery/privacy/GPL source artifacts | ✓ VERIFIED | 4/4 pass; BatteryOptimizationRow wired at `profile_sheet.dart:97`. |
| `crash_reporter.dart`, `connection_notifier.dart`, `payment_flow.dart`, `crash_reporter_test.dart` | No-op crash seam + two real events | ✓ VERIFIED | 4/4 pass; both emit sites guarded. |
| `.github/workflows/*.yml`, 2× Fastfile, `data_safety.md`, `PrivacyInfo.xcprivacy` | Release templates + metadata drafts | ✓ VERIFIED | 6/6 pass; YAML/Ruby/plint valid. |
| `pubspec.yaml`, `package.json`, `23-TESTERS-CHECKLIST.md` | Version sync + honest checklist | ✓ VERIFIED | 3/3 pass. |
| Post-fix new/changed test files (12) | Prove every 23-REVIEW / 23-UI-REVIEW fix | ✓ VERIFIED | All present; 55 focused Dart tests pass in this session. |

### Key Link Verification

`gsd-tools query verify.key-links` reported 10/11 structured links verified. The single `verified:false`
result is a **stale pattern string**, not a broken link: PLAN 02 declares `pattern: "apiErrorMap"` while the
actual symbol is `mapApiError`. Manual trace confirms the link is wired (`config_repository.dart:4` imports
`mapApiError`, `:69` calls it; covered by `config_repository_wire_test.dart` 3/3).

| From | To | Via | Status | Details |
|------|----|-----|--------|---------|
| `mobile-config.ts` | `app/api/mobile/config/route.ts` | `buildMobileConfig` | ✓ WIRED | Imported at `:19`, called at `:113`. |
| `PacketTunnelProvider.swift` | `mobile-config.ts` | `dnsServers` mirror | ✓ WIRED (source) | Single IPv4 fallback; real-device UAT human-only. |
| `captive_portal_probe.dart` | `connection_notifier.dart` | `captiveProbeProvider` | ✓ WIRED | `:20` import, `:385` consume. |
| `config_repository.dart` | `api_error_map.dart` | `mapApiError` (plan pattern `apiErrorMap` stale) | ✓ WIRED | `:4` import, `:69` call; tool false-negative. |
| `connection_notifier.dart` | `error_mapping.dart` | `errorToastFor` | ✓ WIRED | `:408` stable code → frozen copy. |
| `battery_optimization.dart` | `VpnService.kt` | `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | ✓ WIRED | Method channel + manifest permission. |
| `register_screen.dart` | `https://3set.online/privacy` | injectable launcher | ✓ WIRED | `:84-92`; nginx route already served. |
| `connection_notifier.dart` / `payment_flow.dart` | `crash_reporter.dart` | `connect_success` / `payment_complete` | ✓ WIRED | Both emit sites guarded by generation / isSuccess. |
| `android.yml` / `ios.yml` | Fastlane Fastfiles | `fastlane` / `testflight` | ✓ WIRED (source) | Secrets names only; execution BLOCKED. |
| `pubspec.yaml` | `package.json` | `2.0.0` | ✓ WIRED | Both synced; local tag at version commit. |

### Data-Flow Trace (Level 4)

| Artifact | Data Variable | Source | Produces Real Data | Status |
|----------|---------------|--------|--------------------|--------|
| `GET /api/mobile/config` | `config`, `server` | `buildMobileConfig(server)` from selected server | ✓ real server outbound, no fabricated DNS | ✓ FLOWING |
| `ConfigRepository.fetch` | `error`, `retryAfterSec` | HTTP 200 `{ok:false,...}` body before status | ✓ real wire code → stable error, no provider text | ✓ FLOWING |
| Captive probe | `CaptiveProbeResult` | real `generate_204` through tunnel | ✓ real 302 scheme classification, body unread | ✓ FLOWING |
| Battery row | `_status` | stable native result → `batteryStatusText` | ✓ frozen copy, fail-closed | ✓ FLOWING |
| Privacy link | `uri` | fixed published URL via launcher | ✓ intentionally static URL by design | ✓ VERIFIED (static by design) |
| Crash events | `{reason,durationMs}` / `{outcome:"provisioned"}` | guarded tunnel-up / DB provisioned edge | ✓ real transition data, stable fields | ✓ FLOWING |
| Store templates | `secrets.*` names | CI encrypted variables | ✓ names only, no values | ✓ VERIFIED (BLOCKED template) |

### Behavioral Spot-Checks

| Behavior | Command | Result | Status |
|----------|---------|--------|--------|
| IPv4-only DNS + paid-tag WireGuard detour (23.3, WR-05 / `8ab788e`) | `npx vitest run tests/unit/mobile-config-route.test.ts` | 23/23 pass | ✓ PASS |
| Captive FSM, error map, repository wire, retry-after, crash events, iOS/Android DNS, battery, privacy, auth copy | `cd mobile && flutter test` on 11 focused phase-23 test files | 55/55 pass | ✓ PASS |
| Real `libbox.CheckConfig` IPv4-only vector (23.3) | `SDKROOT=<MacOSX26.5> go test -count=1 ./...` | `ok` (link warnings = baseline noise) | ✓ PASS |
| Workflow YAML + Fastlane Ruby syntax | YAML load + `ruby -c` | OK / Syntax OK | ✓ PASS |
| iOS privacy manifest | `plutil -lint PrivacyInfo.xcprivacy` | OK | ✓ PASS |
| Version sync, pushed tag, tester slots | grep + `git ls-remote --tags` + `git rev-list` | 2.0.0+1/2.0.0, tag `e6b7787` in origin, 0/0, 5 slots | ✓ PASS |
| GPL notice / no new SDK dependency | file assertion + grep | notice present; no sentry/firebase | ✓ PASS |

Per the spot-check constraint, the full workspace suite was not re-run: the working tree carries unrelated
research cache files and the recorded baseline noise (138 unrelated vitest failures, ~2028 flutter infos)
is out of phase. Only targeted phase suites were executed.

### Probe Execution

No `probe-*.sh` script is declared by any 23-NN PLAN/SUMMARY and none exists under `scripts/*/tests/`.
**SKIPPED — no probes declared.**

### Requirements Coverage

| Requirement | Source Plan(s) | Description | Status | Evidence |
|-------------|----------------|-------------|--------|----------|
| 23.1 | 02 | ARTEMIDA error map + Retry-After | ✓ SATISFIED (code); sign-off human | `api_error_map.dart`, `config_repository.dart`, 11/11 tests. |
| 23.2 | 02 | Captive portal detection | ✓ SATISFIED (code); real WiFi human | Probe + guarded FSM, 6/6 tests. |
| 23.3 | 01 | IPv4-only DNS / no leak | ✓ SATISFIED (source/native); device leak human | `mobile-config.ts`, Go/Swift/Android, 29 tests. |
| 23.4 | 03 | Battery optimization | ✓ SATISFIED (plumbing); OS dialog + NFR-04 human | Permission + single-shot row, 4/4 tests. |
| 23.5 | 03 | Privacy policy link | ✓ SATISFIED (link); publication human | `register_screen.dart`, 2/2 tests. |
| 23.6 | 03 | GPL-3.0 notice | ✓ SATISFIED (source); legal sign-off human | `GPL-3.0-NOTICE`. |
| 23.7 | 05 | CI/CD Android | ✓ SATISFIED (template); Play upload BLOCKED | `android.yml` + Fastfile, secret names only. |
| 23.8 | 05 | CI/CD iOS | ✓ SATISFIED (template); TestFlight BLOCKED | `ios.yml` + D-07 gate. |
| 23.9 | 04 | Crash reporting seam | ✓ SATISFIED (seam/2 events); DSN/NFR-07 BLOCKED | `crash_reporter.dart`, 11/11 tests. |
| 23.10 | 06 | Internal testing checklist | ✓ SATISFIED (artifact); real testers BLOCKED | 5 empty slots, 24 BLOCKED markers. |
| 23.11 | 05 | Store metadata drafts | ✓ SATISFIED (drafts); sign-off BLOCKED | 5 drafts + STATUS.md, plist OK. |
| 23.12 | 06 | Version bump + tag | ✓ SATISFIED (tag pushed); release publication BLOCKED | Synced 2.0.0, tag `e6b7787` in origin since 2026-12-04; publication withheld. |
| REQ-CONN-06 | 01/03 | Kill switch always-on, no toggle | ✓ SATISFIED | `::/0` + IPv6 TUN + strict_route retained in all files. |
| NFR-04 | 03 | Battery <2%/hour idle | ↳ BLOCKED (device) | Permission plumbing shipped; physical measurement human-only. |
| NFR-07 | 04 | Crash-free >99.5% | ↳ BLOCKED (no DSN) | No-op reporter; no dashboard; owner gate. |
| NFR-08 | 02/04/05 | Zero traffic logging, no unconsented analytics | ✓ SATISFIED | No SDK/DSN/Firebase; `data_safety.md` states real behavior. |

No orphaned requirement: the union of the six PLAN `requirements:` fields is exactly `23.1`–`23.12`.
REQ-CONN-06 / NFR-04 / NFR-07 / NFR-08 are cross-cutting constraints satisfied or honestly BLOCKED as noted.

### Decision Coverage

`gsd-tools query check.decision-coverage-verify` returned **4/4 honored, 0 not honored**: "All trackable
CONTEXT.md decisions are honored by shipped artifacts." Non-blocking gate; no status impact.

### Test Quality Audit

| Test group | Linked requirements | Skipped | Circular | Assertion level | Verdict |
|------------|--------------------|---------|----------|-----------------|---------|
| `mobile-config-route.test.ts` | 23.3 | 0 | none | exact-value + shape | ✓ PASS |
| Go `main_test.go` (real `CheckConfig`) | 23.3 | 0 | none | schema-validity of committed vector | ✓ PASS |
| `captive_portal_test.dart`, `retry_after_test.dart` | 23.2, WR-02/04 | 0 | none | behavioral (gen guards, disconnect, toast, fakeAsync) | ✓ PASS |
| `api_error_map_test.dart`, `config_repository_wire_test.dart` | 23.1 | 0 | none | value + fail-closed + bounded retry | ✓ PASS |
| `battery_optimization_test.dart`, `battery_optimization_row_test.dart` | 23.4 | 0 | none | behavioral (single-shot, status, no leak) | ✓ PASS |
| `crash_reporter_test.dart` | 23.9 | 0 | none | whitelist + `expectNoSecrets` | ✓ PASS |
| `ios_dns_fallback_test.dart`, `android_dns_fallback_test.dart` | 23.3, CR-01 | 0 | none | source-level value assertions | ✓ PASS |
| `privacy_link_test.dart`, `auth_notice_test.dart` | 23.5, UI-01 | 0 | none | value + no-raw-text | ✓ PASS |

Disabled tests on requirements: **0**. Circular patterns: **0**. Insufficient assertions: **0**.

### Anti-Patterns Found

| File / area | Pattern | Severity | Impact |
|-------------|---------|----------|--------|
| All 15 phase-23 implementation files | `TBD`/`FIXME`/`XXX`/`HACK`/`PLACEHOLDER`, empty impls, hardcoded empty UI data | ℹ️ none found | No debt-marker blocker. |
| `23-TESTERS-CHECKLIST.md`, store `STATUS.md`, GPL notice | `BLOCKED` / `SOURCE-ONLY` markers | ℹ️ Info | Intentional, plan-required honesty markers — not stubs. |
| `ios.yml` / `android.yml` | Source-only BLOCKED templates | ℹ️ Info | Explicitly scoped by plan 05; no fabricated upload. |
| `mobile/` analyzer | ~2085 pre-existing info lints | ℹ️ Info | Baseline; `--no-fatal-warnings` exits 0, 0 errors. |
| `crash_reporter.dart` `NoOpCrashReporter.event` | Empty body | ℹ️ Info | Intentional no-op seam under owner gate, not a stub (documented, injectable). |

All 10 findings in `23-REVIEW.md` (fixed in `23-REVIEW-FIX.md`) and the 6 fixed findings in
`23-UI-REVIEW.md` are present in code and covered by passing tests across commits `59747b3`, `50ec372`,
`db77b9d`, `732518f`, `c62eda4`, `f7847e1`, `b07020e`, `81bee67`, `0a2fd3e`, `0e2978f`, `35dbc75`,
`5eb971c`, `08e5668`, `1fcb900`. WR-05 was subsequently re-fixed in `8ab788e` (WireGuard DNS detour
restored to the paid endpoint tag) with probe evidence recorded in `23-SECURITY-FIX.md` (`99312fa`);
`mobile/.gitignore` now ignores `/android/key.properties`. The 6 skipped UI findings are documented,
cross-cutting/inherited deferrals, not phase-23 must-haves.

### Human Verification Required

See the frontmatter `human_verification` list for the structured items. None is a fake pass: the actual
store uploads, dashboard events, legal sign-offs, five-tester verdict, DSN, device UAT and tag push are
**not achieved**; only their automatable source halves are.

### Gaps Summary

No gaps. Every consolidated must-have, artifact, key link and data flow is satisfied in the working tree;
the 14 post-review fix commits plus the WR-05 re-fix `8ab788e` are present and tested (55 Dart + 23
vitest + 5 Go pass in this session).
The single stale key-link pattern (`apiErrorMap` vs `mapApiError`) is a tool false-negative confirmed wired
by manual trace. `deferred` is intentionally empty — phase 23 is the last phase of the milestone, so none
of the external BLOCKED items is scheduled in a later phase; they are owner-gated human verification, not
code gaps. Status is `human_needed` solely because the phase is user-facing and its external, device,
store, DSN, legal and visual acceptance items cannot be executed here — none was faked or simulated.

---

_Verified: 2026-11-30T02:55:44Z_
_Verifier: the agent (gsd-verifier)_
