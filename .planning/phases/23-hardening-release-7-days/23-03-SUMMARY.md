---
phase: 23-hardening-release-7-days
plan: 03
subsystem: mobile
tags: [android, battery-optimization, method-channel, dart, riverpod, url_launcher, privacy, gpl-3.0, source-offer]
requires:
  - phase: 22-devices-settings-polish-5-days
    provides: "Injectable provider seam + frozen Russian copy pattern (auto_connect_listener.dart) reused by the battery requester"
  - phase: 23-hardening-release-7-days
    provides: "CONTEXT-locked target https://3set.online/privacy and nginx /privacy rewrite already served"
provides:
  - "Additive Android battery-exemption manifest permission and one stable-code method on the existing VPN channel"
  - "Single-shot Dart requester with fixed account-free Russian explanation and stable-code-only boundary"
  - "Real tappable privacy link in registration via an injectable url_launcher seam, with fixed failure copy"
  - "Source-level GPL-3.0 notice identifying sing-box v1.14.4/libbox, a dynamic-linking statement and a written source offer"
affects:
  - "23-hardening-release-7-days (remaining release plans inherit the source-only/BLOCKED discipline for external approvals)"
actuals:
  tokens: 6589
  tasks: 3
  commits: 3
tech-stack:
  added: []
  patterns:
    - "Additive native channel extension: one stable result code crosses the boundary; no fd, config, token or raw platform text"
    - "Claim-before-await single-shot guard prevents stacked OS dialogs under repeated or concurrent calls"
    - "Injectable launcher seam keeps widget tests browser-free while opening one fixed published URI"
    - "External acceptance halves stay source-only and BLOCKED — no simulated approval, publication or device measurement"
key-files:
  created:
    - mobile/lib/core/settings/battery_optimization.dart
    - mobile/test/unit/core/settings/battery_optimization_test.dart
    - mobile/test/unit/features/auth/privacy_link_test.dart
    - mobile/LICENSES/GPL-3.0-NOTICE
  modified:
    - mobile/android/app/src/main/AndroidManifest.xml
    - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt
    - mobile/lib/features/auth/screens/register_screen.dart
key-decisions:
  - "Battery permission is additive only: VPN/FGS declarations, tunnel, FSM, network-change and always-on kill-switch code are unchanged; no iOS UIBackgroundModes added"
  - "The battery channel method returns only granted/requested/unavailable stable codes; both the production caller and the requester whitelist results, discarding raw platform text"
  - "The single-shot flag is set before the first await so a concurrent second call returns already_requested instead of stacking the OS dialog"
  - "The privacy link opens the CONTEXT-locked https://3set.online/privacy via an injectable launcher; failures use fixed Russian copy, never the raw exception"
  - "GPL notice names sing-box v1.14.4/libbox, states dynamic linking with no static embedding or vendored GPL source, and uses a placeholder offer host — no fabricated sign-off or secret value"
patterns-established:
  - "Stable-code-only native boundary (T-23-09): whitelist at both Dart layers plus a single-shot guard"
  - "Browser-free widget test for external URIs: override the launcher seam and assert the exact Uri"
  - "Source-artifact-only legal deliverable: real text + placeholder host, with legal/store/device halves explicitly BLOCKED"
requirements-completed: [23.4, 23.5, 23.6]
coverage:
  - id: D1
    description: "Android manifest declares REQUEST_IGNORE_BATTERY_OPTIMIZATIONS additively and VpnMethodChannel exposes one stable-code request method using application context"
    requirement: "23.4"
    verification:
      - kind: automated_ui
        ref: "grep -q 'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS' mobile/android/app/src/main/AndroidManifest.xml"
        status: pass
      - kind: unit
        ref: "flutter test test/unit/core/settings/battery_optimization_test.dart (4 tests pass); flutter analyze exit 0, 0 errors"
        status: pass
    human_judgment: false
  - id: D2
    description: "Single-shot Dart requester invokes the channel exactly once, suppresses repeated and concurrent calls, and carries fixed Russian explanation free of account data"
    requirement: "23.4"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/settings/battery_optimization_test.dart#invokes the channel caller exactly once and suppresses a second call"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/settings/battery_optimization_test.dart#a concurrent second call cannot stack the OS dialog"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/settings/battery_optimization_test.dart#the explanation is fixed Russian copy free of account data"
        status: pass
    human_judgment: false
  - id: D3
    description: "Registration screen links to the real published privacy URL through an injectable launcher, with no stub sentence and no raw exception on failure"
    requirement: "23.5"
    verification:
      - kind: automated_ui
        ref: "mobile/test/unit/features/auth/privacy_link_test.dart#tapping privacy text launches exactly the published URL"
        status: pass
      - kind: automated_ui
        ref: "mobile/test/unit/features/auth/privacy_link_test.dart#launch failure shows fixed copy, never the raw exception"
        status: pass
      - kind: unit
        ref: "flutter test test/widget/features/auth/register_screen_test.dart (10 tests still pass, no regression)"
        status: pass
    human_judgment: false
  - id: D4
    description: "GPL-3.0 notice file exists with a source-offer statement, a dynamic-linking statement and no fake approval or secret value"
    requirement: "23.6"
    verification:
      - kind: other
        ref: "test -f mobile/LICENSES/GPL-3.0-NOTICE && grep -qi 'source' && grep -qi 'dynamic' -> PASS"
        status: pass
    human_judgment: false
  - id: D5
    description: "Real Android PowerManager dialog behaviour and NFR-04 <2%/hour battery-drain measurement"
    requirement: "23.4"
    verification: []
    human_judgment: true
    rationale: "Device-only UAT: needs a physical Android device and a live tunnel; no OS dialog or battery measurement is simulated in source or CI."
  - id: D6
    description: "Privacy page publication confirmation and Play Console privacy-field completion"
    requirement: "23.5"
    verification: []
    human_judgment: true
    rationale: "External blocker: the nginx route and landing page exist, but publication/deploy and store-form completion require owner credentials and legal approval; never claimed here."
  - id: D7
    description: "Legal sign-off of the GPL notice, confirmation of the source-offer host and store GPL compliance answers"
    requirement: "23.6"
    verification: []
    human_judgment: true
    rationale: "External blocker: the notice is a source artifact with a placeholder endpoint; legal review and live-host verification have not happened."
duration: 6 min
completed: 2026-11-29
status: complete
---

# Phase 23: Hardening & Release — Plan 03 Summary

**Additive Android battery-exemption channel with a single-shot Dart requester, a real in-app privacy link to https://3set.online/privacy, and a source-only GPL-3.0 notice with written source offer**

## Performance

- **Duration:** 6 min
- **Started:** 2026-11-28T22:01:02Z
- **Completed:** 2026-11-28T22:07:08Z
- **Tasks:** 3 (all `type="auto"`, fully autonomous — no checkpoint in this plan)
- **Files modified:** 7 (4 created, 3 modified)

## Accomplishments

- `AndroidManifest.xml` gained only `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; the VPN service, foreground service, App Links and notifications declarations are byte-identical to before.
- `VpnService.kt` mirrors the existing `VpnMethodChannel` with one additive `requestIgnoreBatteryOptimizations` method that runs on the application context, uses `FLAG_ACTIVITY_NEW_TASK` for the OS dialog, and returns only `granted` / `requested` / `unavailable` — no fd, config, token or raw platform text.
- `battery_optimization.dart` provides an injectable caller seam, a fixed account-free Russian explanation, and a claim-before-await single-shot guard; both Dart layers whitelist results so an unexpected value degrades to `unavailable`.
- Registration replaced the stub terms/privacy sentence with a tappable link that opens the CONTEXT-locked `https://3set.online/privacy` through an injectable `url_launcher` seam; launch failure shows fixed Russian copy and never the raw exception.
- `mobile/LICENSES/GPL-3.0-NOTICE` identifies sing-box v1.14.4/libbox, states dynamic linking (no static embedding, no vendored GPL source), and includes a written source offer with a placeholder host — with legal/store/host halves explicitly recorded as BLOCKED.

## Task Commits

Each task was committed atomically (normal hooks, no `--no-verify`):

1. **Task 1: Additive Android battery-optimization request (23.4)** — `02c7a3e` (feat)
2. **Task 2: Real in-app privacy link (23.5, source-level)** — `5b84348` (feat)
3. **Task 3: GPL-3.0 source-level notice and source offer (23.6)** — `8abc7d4` (docs)

**Plan metadata:** committed together with this SUMMARY in `docs(23-03)`.

## Files Created/Modified

- `mobile/android/app/src/main/AndroidManifest.xml` — additive battery permission only; VPN/FGS blocks untouched
- `mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt` — additive stable-code battery method + imports/constants
- `mobile/lib/core/settings/battery_optimization.dart` — injectable caller, fixed RU copy, single-shot guarded requester
- `mobile/test/unit/core/settings/battery_optimization_test.dart` — exactly-once, concurrent guard, fixed copy and zero-leak assertions
- `mobile/lib/features/auth/screens/register_screen.dart` — real privacy link seam, `_openPrivacy`, fixed failure copy; stub sentence removed
- `mobile/test/unit/features/auth/privacy_link_test.dart` — exact URI, absent stub, fixed failure copy and no real browser
- `mobile/LICENSES/GPL-3.0-NOTICE` — source artifact: components, dynamic linking, written source offer, blockers, no secrets

## Decisions Made

- Battery plumbing stays additive: no new pub/Ruby/npm package, no iOS background-mode entitlement, no tunnel/FSM/kill-switch change.
- Result codes are whitelisted twice (production caller + requester) so even a fake raw platform string degrades to `unavailable`.
- The launcher is a Riverpod provider seam so widget tests assert the exact `Uri` without opening a browser; the published URL is a constant, never assembled from input.
- The GPL offer host is an explicit placeholder; the file neither claims legal/store approval nor asserts the endpoint is live.
- External acceptances are carried as BLOCKED rather than simulated: Play policy justification, NFR-04 device measurement, page publication/store form, GPL legal review.

## Deviations from Plan

None - plan executed exactly as written. All three tasks were `type="auto"`; no security-relevant surface outside the declared threat model was introduced.

## Issues Encountered

- The new privacy-link test initially failed to compile because `dioClientProvider` needed its defining import (`core/auth/auth_notifier.dart`); added that import and the focused test then passed. No production source changed for this fix.
- `flutter analyze --no-fatal-infos --no-fatal-warnings` reports the project's pre-existing baseline of 1927 infos (style/deprecation) but **0 errors**; none of the new files introduce an error. `flutter test` reports 404/404 passing, with one pre-existing hit-test warning in `test/widget/features/servers/server_pool_screen_test.dart:405` unrelated to this plan.
- `go`/backend checks (`npx tsc --noEmit`, `npx prisma validate`) were not run because no backend or Go file was touched by this plan.
- `requirements.mark-complete` reported `not_found` for `23.4`/`23.5`/`23.6`: per 23-CONTEXT these are task IDs used as requirement IDs, not REQ-ID checkbox rows in `REQUIREMENTS.md`, so there is no checkbox to tick. The canonical record is `requirements-completed: [23.4, 23.5, 23.6]` in this frontmatter.

## Known Stubs

| File | Line | Reason |
|------|------|--------|
| `mobile/LICENSES/GPL-3.0-NOTICE` | 38 | `https://<SOURCE-OFFER-HOST>/source-offer` is an intentional placeholder endpoint required by the locked plan constraint; owner must confirm/publish the real host. Also appended to `.planning/WINDOWS.md` as an open stub. |

## User Setup Required

None - no external service configuration is created by this plan. The external blockers below need owner/legal action, not code configuration.

## Next Phase Readiness

- Ready for the next phase-23 plan (`23-04` crash-reporting seam); all three source artifacts exist and their focused tests pass.
- Carried-forward BLOCKED items (never marked passed): real Android `PowerManager` dialog + NFR-04 `<2%/hour` device UAT; privacy page publication and Play Console privacy field; GPL legal sign-off, source-offer host verification and store compliance answers.
- Threat mitigations delivered: T-23-09 (stable code + single-shot guard), T-23-10 (fixed URL + injectable seam + exact-URI test), T-23-11 (source-only notice with BLOCKED sign-off), T-23-SC (no new package install).

## Post-review scope note (23-REVIEW WR-06, 2026-11-30)

This is a factual record of an existing deviation, **not** an approval or a
change to the locked phase scope:

- Plan 23-03 added `requestIgnoreBatteryOptimizations` to the existing
  `VpnMethodChannel` in `mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt`
  (plus the additive `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` manifest permission).
  It is additive: it does not touch the tunnel builder, the FSM, reconnect or
  the always-on kill switch, and it returns only the stable codes
  `granted` / `requested` / `unavailable` (no fd, config, token, link or raw
  platform text crosses the channel).
- The phase review boundary allowed native VPN edits only for the iOS DNS
  fallback. This Android method is therefore recorded as a **known deviation**
  in `.planning/WINDOWS.md` rather than silently treated as in-scope. It is not
  a forbidden VPN/kill-switch change, but it is also not owner-approved.
- Owner-gated items remain BLOCKED and unsimulated: Play policy acceptance of
  `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, and real-device NFR-04 `<2%/hour`
  battery measurement. No dialog, grant, measurement or store review is
  claimed as done. The post-review fix wires a user-initiated row
  (`BatteryOptimizationRow`) to the requester; that changes only the UI call
  site, not the native boundary.

## Self-Check: PASSED

---
*Phase: 23-hardening-release-7-days*
*Completed: 2026-11-29*
