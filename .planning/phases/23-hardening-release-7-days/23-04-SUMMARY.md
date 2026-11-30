---
phase: 23-hardening-release-7-days
plan: 04
subsystem: crash-reporting
tags: [riverpod, no-op-seam, event-whitelist, privacy, generation-guard, payment-outcome, flutter-test, blocking-human]
requires:
  - phase: 20-vpn-core-connect-fsm-10-days
    provides: "Guarded ConnectionNotifier FSM with generation token and a single connected transition"
  - phase: 21-subscription-purchase-7-days
    provides: "PaymentFlow with the single real PaymentOutcome.provisioned DB-status success edge"
  - phase: 23-hardening-release-7-days
    provides: "23-02 stable-code/no-leak seams and the D-08 no-Firebase constraint"
provides:
  - "Narrow fakeable CrashReporter with a no-op provider and closed two-name event vocabulary"
  - "connect_success emitted only from the generation-guarded tunnel-up transition with stable-code fields and a real measured duration"
  - "payment_complete emitted only from the real PaymentOutcome.provisioned isSuccess edge with a stable-code field"
  - "Deterministic no-network test proving the two-name whitelist, no stale/failed/non-provisioned emission and no secret-like field"
  - "Blocking-human package gate recorded and resolved as stay-no-op; no SDK, DSN, token or new dependency"
affects:
  - "23-hardening-release-7-days (any future crash SDK install needs a separate blocking-human package-legitimacy gate)"
  - "Manual dashboard verification of NFR-07 stays BLOCKED on DSN and package approval"
actuals:
  tokens: 4234
  tasks: 3
  commits: 2
tech-stack:
  added: []
  patterns:
    - "Narrow abstract seam + const no-op provider + Riverpod override: tests inject a recorder, no plugin/SDK/network is touched"
    - "Event field allowlist: only stable reason/outcome codes and a real measured durationMs cross the crash boundary; config, link, token, fd, amount and raw error never do"
    - "Emit from the single real guarded edge; reporter failure is swallowed so observability cannot alter FSM or purchase behaviour"
key-files:
  created:
    - mobile/lib/core/crash/crash_reporter.dart
    - mobile/test/unit/core/crash/crash_reporter_test.dart
  modified:
    - mobile/lib/core/vpn/connection_notifier.dart
    - mobile/lib/core/payment/payment_flow.dart
key-decisions:
  - "Human resolved the blocking-human package gate as stay-no-op: no crash SDK install, no invented DSN; any real install requires its own blocking-human package-legitimacy checkpoint (name, exact pin, publisher, SDK compatibility)"
  - "connect_success is emitted only after the generation guard and the real connected transition in _startTunnel; no timer, retry tick, demo flag or failed branch emits it"
  - "payment_complete uses the existing PaymentFlowResult.isSuccess semantics; paid/provisioning/canceled/refunded/timeout emit nothing"
  - "PaymentFlow takes an injectable no-op CrashReporter with a default silent instance, so no production call site outside this plan needed changing"
  - "Reporter errors are swallowed at both emit sites: crash reporting is best-effort and cannot change FSM state or a purchase result"
patterns-established:
  - "Two-name crash vocabulary as a const Set used by tests to enforce an exact whitelist"
  - "Real duration for a crash event measured from native bridge start only, on the current generation after the last guard"
requirements-completed: [23.9]
coverage:
  - id: D1
    description: "Narrow CrashReporter interface, silent no-op provider and a closed vocabulary of exactly two event names"
    requirement: "23.9"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/crash/crash_reporter_test.dart#no-op seam and closed vocabulary exposes exactly two names and a silent default provider"
        status: pass
    human_judgment: false
  - id: D2
    description: "connect_success emitted exactly once from the guarded tunnel-up transition with stable reason/durationMs fields"
    requirement: "23.9"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/crash/crash_reporter_test.dart#connect_success is guarded and real emitted once from the tunnel-up transition with safe fields"
        status: pass
    human_judgment: false
  - id: D3
    description: "No event from a failed config fetch or a stale-generation completion"
    requirement: "23.9"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/crash/crash_reporter_test.dart#connect_success is guarded and real a failed config fetch emits no event"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/crash/crash_reporter_test.dart#connect_success is guarded and real a stale-generation completion emits no event"
        status: pass
    human_judgment: false
  - id: D4
    description: "payment_complete emitted only from a real provisioned outcome; paid/failed/canceled/refunded/chargebacked/disputed emit nothing"
    requirement: "23.9"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/crash/crash_reporter_test.dart#payment_complete is provisioned-only emitted once from a real provisioned DB status"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/crash/crash_reporter_test.dart#payment_complete is provisioned-only $status emits no payment_complete (6 statuses)"
        status: pass
    human_judgment: false
  - id: D5
    description: "No crash SDK, DSN, token or new dependency is introduced; pubspec.yaml and .env.example are unchanged"
    requirement: "23.9"
    verification:
      - kind: other
        ref: "! grep -q sentry_flutter mobile/pubspec.yaml && ! grep -iE 'sentry|firebase|dsn' .env.example"
        status: pass
    human_judgment: false
  - id: D6
    description: "Real crash dashboard delivery and NFR-07 crash-free-session measurement"
    requirement: "23.9"
    verification: []
    human_judgment: true
    rationale: "Externally BLOCKED: no Sentry DSN/project exists and no SDK was installed (stay-no-op decision). No dashboard or live crash-free metric can be produced here; never marked passed."
duration: 16 min 56 s
completed: 2026-11-30
status: complete
---

# Phase 23: Hardening & Release — Plan 04 Summary

**No-op CrashReporter seam with a closed two-event vocabulary emitted only from the guarded tunnel-up and real provisioned-payment transitions, no SDK or DSN installed**

## Performance

- **Duration:** 16 min 56 s
- **Started:** 2026-11-30T01:55:43Z
- **Completed:** 2026-11-30T02:12:39Z
- **Tasks:** 3 (2 auto code tasks + 1 blocking-human checkpoint resolved by the owner)
- **Files modified:** 4 (2 created, 2 modified)
- **Realized diff:** 16,937 added chars / 4 = 4,234 actuals tokens (plan estimate 46,000)

## Checkpoint Resolution

Task 2 was `type="checkpoint:human-verify"` with `gate="blocking-human"` — never auto-approved. Execution stopped there; the owner explicitly chose **Path A: stay-no-op** — keep the crash reporter a no-op seam, do not install any crash SDK and do not invent a DSN. No `flutter pub add` was run, no substitute or beta package was considered, and no SDK legitimacy was assumed. Any future install (e.g. `sentry_flutter`) requires a separate blocking-human checkpoint confirming the exact package name, version pin, publisher/source repository, compatibility with Flutter 3.50.1 / Dart 3.14.0, and DSN provenance.

## Accomplishments

- `crash_reporter.dart` defines `abstract class CrashReporter` with one `event(name, {fields})` method, a `const NoOpCrashReporter` that never emits or delivers, a closed `crashEventNames` set of exactly `connect_success` / `payment_complete`, and an overridable `crashReporterProvider`. Its header states that no link, token, amount, entitlement, config or payment effect crosses the boundary and that no remote SDK is present.
- `connection_notifier.dart` emits `connect_success` at the single guarded tunnel-up site — after the generation check and the `connected` transition — with fields `{reason: completionReason, durationMs}` where the duration is a real measurement from native bridge start on the current generation. Failed config, permission/bridge errors, stale generations, timers and demo branches emit nothing.
- `payment_flow.dart` emits `payment_complete` through `PaymentFlowResult.isSuccess`, i.e. only when a real DB-written `provisioned` status is observed in both fresh-purchase and resume paths. `paid`, `provisioning`, `canceled`, `refunded`, `chargebacked`, `disputed` and timeout emit nothing; the field is the stable code `{outcome: provisioned}`.
- The reporter is injected via Riverpod override in the FSM and via an optional constructor parameter on `PaymentFlow` (default no-op), so no production call site outside this plan changed. Both emit sites swallow reporter failures so observability cannot change FSM state or a purchase result.
- `crash_reporter_test.dart` mirrors the established fakeable-seam convention: 11 deterministic tests assert the exact two-name whitelist, one event per real edge, no emission on stale/failed/non-provisioned paths, and no secret-like field fragment. No network, sleep or SDK.

## Task Commits

1. **Task 1: CrashReporter interface and no-op provider** — `de4b7ca` (feat)
2. **Task 2: Blocking-human package legitimacy gate** — no code commit; owner selected `stay-no-op` and the decision is recorded here and in STATE.md
3. **Task 3: Emit two whitelisted events from real transitions** — `4815b86` (feat)

**Plan metadata:** committed together with this SUMMARY in `docs(23-04)`.

## Files Created/Modified

- `mobile/lib/core/crash/crash_reporter.dart` — interface, no-op provider, closed event vocabulary, injectable provider
- `mobile/lib/core/vpn/connection_notifier.dart` — guarded `connect_success` emit site, real start duration, silent emit helper
- `mobile/lib/core/payment/payment_flow.dart` — injectable reporter and guarded `payment_complete` emit on the provisioned edge
- `mobile/test/unit/core/crash/crash_reporter_test.dart` — 11 tests for whitelist, guarded edges, stale/non-success silence and field privacy

## Decisions Made

- The blocking-human gate was resolved by the owner as stay-no-op. No SDK, DSN, token, beta or substitute package was introduced; real delivery remains an external BLOCKED item.
- The emit site for `connect_success` is the one existing generation-guarded tunnel-up transition, not a new timer or path. A real duration replaces any synthetic metric.
- `payment_complete` reuses `isSuccess` so the event cannot be triggered by a poll tick, a return URL or a non-provisioned terminal status.
- Reporter failures are swallowed; crash reporting is best-effort and never alters money or tunnel behaviour.

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Blocking] `TrafficSnapshot` import missing in the new test**
- **Found during:** Task 3 (first focused test run)
- **Issue:** The copied bridge fake used `TrafficSnapshot.zero()`, defined in `core/ping/libbox_core.dart`, not in `vpn_bridge.dart`; the test failed to load.
- **Fix:** Added the explicit `show TrafficSnapshot` import.
- **Files modified:** `mobile/test/unit/core/crash/crash_reporter_test.dart`
- **Verification:** Focused suite then loaded and passed 11/11.
- **Committed in:** `4815b86`

**2. [Rule 3 - Blocking] Transition-log provider not imported into the test**
- **Found during:** Task 3 (first focused test run)
- **Issue:** `connectionTransitionLogProvider` was referenced in the container overrides but omitted from the `connection_notifier.dart` show-list.
- **Fix:** Added it to the show-list; dropped the unused `ConnectionNotifier` name.
- **Files modified:** `mobile/test/unit/core/crash/crash_reporter_test.dart`
- **Verification:** Focused 11/11, full suite 429/429, analyzer 0 errors/warnings.
- **Committed in:** `4815b86`

---

**Total deviations:** 2 auto-fixed (2 Rule 3 compile blockers, both in the new test).
**Impact on plan:** No production behaviour changed; no scope creep, no dependency, no native/kill-switch/FSM/payment change.

## Issues Encountered

- Analyzer reports ~2,004 baseline `info` findings across the project (pre-existing deprecations, line length, etc.); 0 errors and 0 warnings, and 0 findings in files touched by this plan. Out of scope.
- No provider timeout interrupted this run; no work was redone.

## Known Stubs

None — the no-op provider is the human-approved deliverable (Path A), not an unfinished stub. Real dashboard delivery is an external BLOCKED item recorded in coverage D6, not simulated.

## Threat Flags

None. All registered mitigations are present: T-23-12 (stable-code/duration allowlist plus no-secret-fragment test), T-23-13 (guarded tunnel-up and provisioned edges only, exact two-name whitelist test, no timer/demo path), T-23-SC (no install; blocking-human gate resolved stay-no-op). No new network endpoint, auth path, file access or schema surface was introduced.

## User Setup Required

None — no external service configuration was added; the DSN is deliberately absent by owner decision.

## Next Phase Readiness

- All three tasks are complete; requirement 23.9 is satisfied at source level and the crash event vocabulary is testable without an SDK.
- BLOCKED external: Sentry DSN/project, package legitimacy and dashboard verification of NFR-07 — never marked passed. Any future SDK install needs a new blocking-human package-legitimacy checkpoint.
- Kill switch remains always-on; no native VPN code, second key issuer or client→ARTEMIDA call was added.

## Self-Check: PASSED

- `mobile/lib/core/crash/crash_reporter.dart` and `mobile/test/unit/core/crash/crash_reporter_test.dart` exist on disk; both modified files exist.
- Commits `de4b7ca` and `4815b86` exist in git; no unintended file deletions.
- Focused `flutter test test/unit/core/crash/crash_reporter_test.dart`: 11/11 pass.
- `dart run build_runner build --delete-conflicting-outputs`: exit 0. `flutter analyze --no-fatal-infos --no-fatal-warnings`: exit 0, 0 errors/warnings.
- Full `flutter test`: 429/429 pass. `mobile/pubspec.yaml` and `.env.example` unchanged; no `sentry_flutter`, DSN or Firebase entry.

---
*Phase: 23-hardening-release-7-days*
*Completed: 2026-11-30*
