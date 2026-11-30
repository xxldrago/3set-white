---
phase: 23-hardening-release-7-days
plan: 02
subsystem: vpn
tags: [captive-portal, generate-204, dart-io, riverpod, fsm, generation-guard, artemida, stable-codes, retry-after, russian-copy, flutter-test]
requires:
  - phase: 20-vpn-core-connect-fsm-10-days
    provides: "Guarded ConnectionNotifier FSM with disconnect→idle, generation token, D-15 reconnect debounce, stable-code toast/retry and always-on kill switch"
  - phase: 19-server-pools-auto-ping-7-days
    provides: "Real tunnel HTTP GET seam (connected_stats.dart dartIoGet) reused for the generate_204 probe"
  - phase: 23-hardening-release-7-days
    provides: "23-01 locked D-02/D-03 decisions and the BFF stable-code envelope consumed here"
provides:
  - "Injectable real generate_204 captive-portal probe: redirects disabled, 302→http:// only, every other outcome fails open"
  - "Guarded FSM reaction: cancel D-15 debounce, await real disconnect→idle, one locked RU toast with a real retry callback and no auto-reconnect"
  - "Pure ARTEMIDA stable-code mapper for the 401/402/409/429/502/503 family with bounded numeric Retry-After and fail-closed defaults"
  - "Body-error-first config parsing so a 200 failure envelope never becomes a false tunnel-up"
affects:
  - "23-hardening-release-7-days (remaining plans inherit the stable-code/toast seams)"
  - "Manual-only UAT: real captive WiFi on a device with a live tunnel stays BLOCKED"
actuals:
  tokens: 8028
  tasks: 2
  commits: 2
tech-stack:
  added: []
  patterns:
    - "Injectable provider seam + deferred result: production dart:io HTTP path, tests supply deterministic outcomes with no network, sleep or timer waiting"
    - "Stable wire code → fixed RU copy boundary: only stable codes/numbers cross into toasts and logs; provider text, tokens, links and config never do"
    - "Generation + connected-phase guards repeated at every async step; D-15 debounce cancelled before any portal disconnect"
key-files:
  created:
    - mobile/lib/core/vpn/captive_portal_probe.dart
    - mobile/test/unit/core/vpn/captive_portal_test.dart
    - mobile/lib/core/api/api_error_map.dart
    - mobile/test/unit/core/api/api_error_map_test.dart
  modified:
    - mobile/lib/core/vpn/connection_notifier.dart
    - mobile/lib/core/vpn/error_mapping.dart
    - mobile/lib/core/vpn/config_repository.dart
    - mobile/test/unit/core/vpn/reconnect_test.dart
    - mobile/test/unit/core/vpn/connection_state_test.dart
    - mobile/test/unit/core/vpn/restart_backoff_test.dart
    - mobile/test/unit/core/vpn/cancel_test.dart
    - mobile/test/widget/features/servers/server_pool_screen_test.dart
key-decisions:
  - "Locked D-02/D-03 honoured verbatim: real HTTP probe only, 302 to a non-HTTPS Location is the sole portal signal; disconnect→idle with «Авторизуйтесь в Wi-Fi» + real «Повторить» callback; no auto-reconnect (races D-15)"
  - "Kill switch remains always-on and no native VPN source file was modified; the portal path reuses the existing disconnect() stop→idle path"
  - "Exactly one toast per portal event: disconnect() gained notifyKillSwitch=false so the pre-existing kill-switch notice is suppressed on the captive path"
  - "ARTEMIDA wire codes match by exact string equality; absent/null/empty/unknown inputs fail closed to config_invalid with no exception"
  - "retryAfterSec is consumed as a plain number only, clamped to 60s; no header string, request id, provider message or raw body is ever parsed or echoed"
  - "Exact product wording for payment_required/conflict/rate_limited is discretionary (flagged A4): fixed copy reuses existing allowlisted notices; product-voice confirmation is still owed"
patterns-established:
  - "ReconnectDebounceTimer provider seam makes async cancellation assertions deterministic without waiting 500 ms"
  - "Pure api_error_map.dart is idempotent and order-independent, with no shared mutable state"
requirements-completed: [23.1, 23.2]
coverage:
  - id: D1
    description: "Captive-portal classification accepts only 302 + http:// Location; 204/200/https/malformed results fail open with no portal"
    requirement: "23.2"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/vpn/captive_portal_test.dart#classifier — insecure 302 is a portal (2 tests)"
        status: pass
    human_judgment: false
  - id: D2
    description: "Portal result reaches idle via a real stop, emits one locked toast with retry flag and a real retry callback, and no auto-reconnect"
    requirement: "23.2"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/vpn/captive_portal_test.dart#insecure 302 → real disconnect to idle, one fixed toast + real retry"
        status: pass
    human_judgment: false
  - id: D3
    description: "D-15 debounce is cancelled and stale probe results cannot disconnect a newer session; no raw provider text reaches copy"
    requirement: "23.2"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/vpn/captive_portal_test.dart#a stale probe result cannot disconnect a newer session"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/vpn/captive_portal_test.dart#no raw provider text reaches the toast copy"
        status: pass
    human_judgment: false
  - id: D4
    description: "All six ARTEMIDA wire codes plus not_found/unknown map to stable ErrorCodes with frozen RU copy; fail-closed on empty/null/unknown"
    requirement: "23.1"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/api/api_error_map_test.dart#all six ARTEMIDA wire codes map to stable codes with frozen RU copy"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/api/api_error_map_test.dart#empty, null, absent and unknown codes fail closed without throwing"
        status: pass
    human_judgment: false
  - id: D5
    description: "Retry-After is consumed as a number, bounded to 60s, and leaky fragments never appear in copy, logs or mappings"
    requirement: "23.1"
    verification:
      - kind: unit
        ref: "mobile/test/unit/core/api/api_error_map_test.dart#retryAfterSec is consumed as a number and rendered bounded"
        status: pass
      - kind: unit
        ref: "mobile/test/unit/core/api/api_error_map_test.dart#no subscription link, token, config, descriptor or provider text leaks"
        status: pass
    human_judgment: false
  - id: D6
    description: "Real captive-portal behaviour on a device with a live tunnel and a real captive WiFi network"
    requirement: "23.2"
    verification: []
    human_judgment: true
    rationale: "D-04 manual-only UAT: requires a physical device, a live tunnel and a real OS WiFi portal. No synthetic 302 exists in production and CI simulation is explicitly forbidden."
  - id: D7
    description: "Product-voice sign-off on the fixed RU copy for payment_required / conflict / rate_limited"
    requirement: "23.1"
    verification: []
    human_judgment: true
    rationale: "Flagged assumption A4: the user discussed only VPN/DNS. Copy reuses existing allowlisted notices; no product owner confirmation exists yet."
duration: 27h wall clock (≈3h active; two provider timeouts)
completed: 2026-11-30
status: complete
---

# Phase 23: Hardening & Release — Plan 02 Summary

**Real generate_204 captive-portal detection with a guarded disconnect→idle/retry FSM reaction, plus a pure ARTEMIDA stable-code mapper that maps 401/402/409/429/502/503 and bounded numeric Retry-After without leaking provider text**

## Performance

- **Duration:** 27h wall clock (~3h active; two provider-timeout interruptions, resumed from committed state)
- **Started:** 2026-11-28T22:27:23Z
- **Completed:** 2026-11-30T01:50:37Z
- **Tasks:** 2 (both `type="auto"`, no checkpoints)
- **Files modified:** 12 (4 created, 8 modified)
- **Realized diff:** 32,110 added chars / 4 = 8,028 actuals tokens (plan estimate 58,000)

## Accomplishments

- `captive_portal_probe.dart` extends the proven `dartIoGet` seam with redirects disabled and a 2 s budget. Only a `302` to an `http://` Location classifies as a portal; `204`, `200`, secure redirects, timeouts and errors fail open. The body and raw Location value are never read into logs or UI.
- `_probeCaptivePortal(generation)` is launched only from the genuine tunnel-up transition, repeats the generation and connected-phase guards, cancels the D-15 debounce first, awaits the real `disconnect()` stop→idle path, and emits exactly one fixed toast with a real `retryLastAction()` callback. No auto-reconnect, no second disconnect path, no native/kill-switch change.
- `api_error_map.dart` is a pure, idempotent mapper for the ARTEMIDA wire family. Each of the six codes maps to an existing stable `ErrorCode`; absent/null/empty/unknown inputs fail closed to `config_invalid` without throwing. Retry seconds are consumed as a number only and clamped to 60 s.
- `config_repository.dart` now checks the body `error` before HTTP status, so a `200 {ok:false,error,retryAfterSec}` envelope is a stable failure rather than a false success. BFF's own `no_active_key`/`server_not_found` codes keep their existing wire values; no nested config is inspected and no raw exception text is rethrown.
- Deterministic tests cover probe classification, the portal FSM path, debounce cancellation, stale results, no-leak assertions, all six wire codes, Retry-After passthrough, fail-closed defaults, exact equality and idempotence. No network, sleep or timer waiting in any new test.

## Task Commits

Each task was committed atomically:

1. **Task 1: Real captive-portal probe and guarded FSM reaction (23.2)** — `2fe850e` (feat)
2. **Task 2: Shared ARTEMIDA stable-code error map with Retry-After (23.1)** — `90f6f32` (feat)

**Plan metadata:** committed together with this SUMMARY in `docs(23-02)`.

## Files Created/Modified

- `mobile/lib/core/vpn/captive_portal_probe.dart` — injectable real generate_204 GET, redirect disabled, strict 302→http:// classifier, fail-open result enum
- `mobile/lib/core/vpn/connection_notifier.dart` — guarded tunnel-up probe launch, `_probeCaptivePortal`, reconnect-debounce timer seam, `disconnect({notifyKillSwitch})`
- `mobile/lib/core/vpn/error_mapping.dart` — `ErrorCode.captivePortal` with locked copy; `retryAfterToast` fixed RU copy from a bounded number
- `mobile/lib/core/vpn/config_repository.dart` — body-error-first parsing, stable mapping delegation, bounded `retryAfterSec` on the exception
- `mobile/lib/core/api/api_error_map.dart` — pure wire-code → stable-code + bounded-retry mapper
- `mobile/test/unit/core/vpn/captive_portal_test.dart` — classifier + FSM portal tests with deferred probe and captured debounce
- `mobile/test/unit/core/api/api_error_map_test.dart` — six codes, frozen copy, retry bounds, fail-closed, leaky fragments
- `reconnect_test.dart`, `connection_state_test.dart`, `restart_backoff_test.dart`, `cancel_test.dart`, `server_pool_screen_test.dart` — probe override / fake signature kept network-free and compiling

## Decisions Made

- Locked D-02/D-03 were honoured verbatim: a real HTTP probe is the only portal signal; the reaction is disconnect→idle with the fixed toast and a real retry, never auto-reconnect (which would race D-15).
- Exactly one toast per portal event: the pre-existing kill-switch notice is suppressed on the captive path via an additive optional flag on `disconnect()`; all other callers keep the default.
- Retry copy is produced only from a bounded numeric interval, co-located with `errorToastFor` in `error_mapping.dart`; no provider string is ever a copy source.
- Fail-closed behaviour is uniform: unknown wire codes, non-numeric retry values and probe errors all collapse to a safe default with no exception and no UI text.

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Blocking] Dart 3.14 moved redirect control to `HttpClientRequest`**
- **Found during:** Task 1 (probe implementation)
- **Issue:** The research skeleton used `client.followRedirects = false`, but the installed Dart 3.14 SDK defines `followRedirects` on `HttpClientRequest`, not `HttpClient`; compilation failed.
- **Fix:** Set `request.followRedirects = false` after `client.getUrl(uri)` and before `request.close()`.
- **Files modified:** `mobile/lib/core/vpn/captive_portal_probe.dart`
- **Verification:** Focused test 6/6 passed; full `flutter test` passed; analyzer 0 errors.
- **Committed in:** `2fe850e`

**2. [Rule 2 - Missing Critical] Exactly one toast on the captive path**
- **Found during:** Task 1 (FSM portal test)
- **Issue:** Reusing `disconnect()` verbatim emitted the pre-existing kill-switch toast in addition to the locked portal toast, producing two toasts for one event and violating "exactly one toast with the fixed copy".
- **Fix:** Added `disconnect({bool notifyKillSwitch = true})` and call it with `false` from the portal branch; default behaviour is unchanged for all existing callers.
- **Files modified:** `connection_notifier.dart`, `captive_portal_test.dart`, `server_pool_screen_test.dart` (fake signature)
- **Verification:** Portal test asserts `toasts.length == 1` with the locked copy and a real action.
- **Committed in:** `2fe850e`

**3. [Rule 2 - Missing Critical] Deterministic debounce-cancellation seam**
- **Found during:** Task 1 (writing the debounce assertion)
- **Issue:** `_reconnectDebounce` was a private `Timer` with no seam, so cancellation could not be asserted without waiting 500 ms (forbidden by the test contract).
- **Fix:** Added `ReconnectDebounceTimer`/`reconnectDebounceTimerProvider` injectable factory; tests capture a long-lived timer and assert `isActive == false`.
- **Files modified:** `connection_notifier.dart`, `captive_portal_test.dart`
- **Verification:** Portal test asserts the captured debounce is cancelled and no `network_changed` reconnect occurs.
- **Committed in:** `2fe850e`

**4. [Rule 3 - Blocking] Existing FSM tests needed a network-free probe**
- **Found during:** Task 1 (full-suite verification)
- **Issue:** Tests driving the real `ConnectionNotifier` to tunnel-up would launch the new real HTTP probe, violating the project's no-network-in-unit-tests convention.
- **Fix:** Overrode `captiveProbeProvider` with a `none` result in the four FSM test containers; no production behaviour changed.
- **Files modified:** `reconnect_test.dart`, `connection_state_test.dart`, `restart_backoff_test.dart`, `cancel_test.dart`
- **Verification:** Full `flutter test` 418/418 passed with no real HTTP calls.
- **Committed in:** `2fe850e`

**5. [Rule 2 - Missing Critical] Fixed retry copy needs a copy producer**
- **Found during:** Task 2 (error-map implementation)
- **Issue:** The bounded `«Повторить через N с»` copy had no producer that both accepts only a number and stays inside the single copy module.
- **Fix:** Added `retryAfterToast(int seconds)` in `error_mapping.dart`, co-located with `errorToastFor`, clamping to 60 s and accepting no provider text.
- **Files modified:** `error_mapping.dart`, `api_error_map.dart`, `api_error_map_test.dart`
- **Verification:** Retry test asserts exact copy for 9 s and the 60 s bound.
- **Committed in:** `90f6f32`

---

**Total deviations:** 5 auto-fixed (1 Rule 3 SDK/API, 2 Rule 2 correctness, 2 Rule 3 test/compile blockers).
**Impact on plan:** All fixes were required for correctness, determinism or compilation. No scope creep, no new dependency, no native VPN change.

## Issues Encountered

- Two provider timeouts interrupted the session after Task 1 was committed. Execution resumed from the committed state; no committed work was redone and no gate or checkpoint was re-run.
- `flutter analyze` reports ~2,000 baseline `info` findings (deprecations, line length, etc.) across the project with **0 errors** in 23-02 files. These are pre-existing noise and out of scope.
- Drift emits a benign "database created multiple times" debug warning in the captive-portal test (fresh in-memory DB per test); no corrupt state and all tests pass.

## Known Stubs

None — every new module is wired to production seams and exercised by deterministic tests. Real captive-WiFi behaviour is intentionally manual-only UAT, not a stub.

## Threat Flags

None — all registered mitigations are present: strict 302→http:// classification (T-23-05), debounce cancel + generation/phase guards with no auto-reconnect (T-23-06), a dedicated stable-code mapper discarding provider message/requestId/body (T-23-07), `connectionErrorFields` restricted to code/state/durationMs (T-23-08), and no package install (T-23-SC). No new network endpoint, auth path, file access or schema surface was introduced.

## User Setup Required

None — no external service configuration was added by this plan.

## Next Phase Readiness

- Both client-side hardening behaviours are committed at source level and ready for the remaining phase-23 plans to inherit.
- BLOCKED manual-only UAT carried forward: real captive portal on a device with a live tunnel (D-04); product-voice confirmation for discretionary RU copy (A4). Neither is marked passed.
- Kill switch remains always-on; no native VPN file, no second issuer and no simulated portal/payment/store artefact was introduced.

## Self-Check: PASSED

- `mobile/lib/core/vpn/captive_portal_probe.dart`, `mobile/lib/core/vpn/captive_portal_test.dart`, `mobile/lib/core/api/api_error_map.dart`, `mobile/test/unit/core/api/api_error_map_test.dart` exist on disk.
- Commits `2fe850e` and `90f6f32` exist in git.
- Focused tests: captive 6/6, error-map 8/8; full `flutter test` 418/418; `flutter analyze` 0 errors.

---
*Phase: 23-hardening-release-7-days*
*Completed: 2026-11-30*
