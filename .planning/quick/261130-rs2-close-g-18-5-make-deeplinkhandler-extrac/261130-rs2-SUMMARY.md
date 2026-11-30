---
phase: 18
plan: 261130-rs2
type: execute
status: complete
requirement: G-18-5
started_at: "2026-11-30T10:02:16Z"
completed_at: "2026-11-30T10:04:21Z"
duration: "~2 min"
commits:
  - "9277af5"
  - "8aaffe7"
---

# Quick 261130-rs2: Close G-18-5 — canonical `nonce_` wire token Summary

Made `DeepLinkHandler.extractNonce` the single source of the canonical
`nonce_`-prefixed wire token and aligned every affected test. Pure contract
fix — no polling behavior, wait-screen, or backend changes.

## What changed

### Task 1 — `extractNonce` normalization (commit `9277af5`)

`mobile/lib/core/deep_link/deep_link_handler.dart`:

- **Telegram (`t.me/set3vpn_bot?start=nonce_…`)**: returns the `start` value
  verbatim; removed the old `.substring('nonce_'.length)` that stripped the
  prefix and produced a bare token the poll endpoint rejected.
- **Custom scheme (`three-set-vpn://auth?nonce=…`)**: absent → `null`;
  already `nonce_`-prefixed → returned verbatim (no double prefix);
  otherwise → `'nonce_' + value`.
- Preserved URI matching conditions, final `return null`, `@visibleForTesting`,
  and all polling/timer/error logic untouched. Doc comment now states the
  canonical `nonce_`-prefixed wire-token contract.

### Task 2 — aligned tests (commit `8aaffe7`)

`mobile/test/unit/core/deep_link/deep_link_handler_test.dart`:

- `extractNonce` cases now assert `nonce_abc123` / `nonce_xyz789`; added a case
  proving `?nonce=nonce_xyz789` is returned verbatim; all three null cases kept.
- Cold-start mock + `currentNonce` now use `nonce_cold123`.
- Runtime mock, emitted link, and `currentNonce` now use `nonce_runtime456`.
- Polling mocks for expired/used/cancel now carry `nonce_expired_nonce`,
  `nonce_used_nonce`, `nonce_cancel_test`; `any(named: 'queryParameters')`
  mocks and all `isPolling` assertions unchanged.

`mobile/integration_test/deep_link_tracer_test.dart`:

- Two `extractNonce` expectations now `nonce_abc123` / `nonce_xyz789`; null
  cases unchanged.

No edit was needed in `mobile/test/integration/deep_link_tracer_test.dart`
(it feeds a prefixed t.me link and uses an `any(named: 'queryParameters')`
mock, so it asserts no bare nonce value).

## Verification

- `flutter test test/unit/core/deep_link/deep_link_handler_test.dart` → exit 0,
  15/15 tests passed.
- `flutter analyze --no-fatal-infos --no-fatal-warnings` → exit 0; 0 errors and
  0 warnings in any changed file (the only warnings are pre-existing, in
  `analysis_options.yaml` and `test/unit/features/devices/deferred_delete_test.dart`).
- Grep check: no bare-value nonce assertions remain in the two touched test
  files.
- Confirmed no edits to `telegram_wait_screen.dart` or
  `app/api/mobile/auth/telegram/poll/route.ts` (backend contract unchanged).

## Deviations from Plan

None — plan executed exactly as written.

## Files modified (committed, code only)

- `mobile/lib/core/deep_link/deep_link_handler.dart`
- `mobile/test/unit/core/deep_link/deep_link_handler_test.dart`
- `mobile/integration_test/deep_link_tracer_test.dart`

## Self-Check: PASSED

Both task commits exist (`9277af5`, `8aaffe7`), the three changed files are
present, the targeted test suite is green, and the analyzer reports no
errors/warnings in changed files.
