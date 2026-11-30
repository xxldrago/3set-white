---
phase: "18"
slug: "foundation-auth-5-days"
# status lifecycle: draft (seeded by plan-phase) → validated (set by validate-phase §6)
status: validated
nyquist_compliant: true
wave_0_complete: true
created: "2026-11-30"
---

# Phase 18 — Validation Strategy

> Per-phase validation contract for feedback sampling during execution.
> Reconstructed in State B from the seven PLAN/SUMMARY pairs plus
> `18-RESEARCH.md`, `18-VERIFICATION.md`, `18-UAT.md`, `18-SECURITY.md` and
> direct execution of every command listed below. No `18-VALIDATION.md`
> existed at audit time.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | Flutter `flutter_test` (unit/widget) + Flutter `integration_test` (device/simulator); Node `vitest` 5.x (backend); `scripts/test-mobile-auth.sh` (curl + jq HTTP smoke) |
| **Config file** | `mobile/pubspec.yaml` (`flutter_test`, `integration_test`, `mocktail`); `vitest.config.ts`; no dedicated Flutter test config |
| **Quick run command** | `cd mobile && flutter test test/unit/core/auth/ test/unit/core/storage/ test/widget/features/auth/ test/widget/app/router_test.dart` |
| **Full suite command** | `cd mobile && flutter test` then `npx vitest run tests/unit` then `BASE_URL=<live> bash scripts/test-mobile-auth.sh` |
| **Estimated runtime** | ~5 min (focused Flutter suites ~25 s; vitest ~1 s; curl suite ~8 s against a local server); device integration runs add ~2–5 min |

**Environment:** Flutter 3.50.1 stable, Node 24, Postgres 17 local (`test` DB).
`flutter analyze` reports 2312 issues (pre-existing style infos/warnings);
**0 errors and 0 warnings in any Phase-18 file**. `npx tsc --noEmit` reports
**0 errors**; `npx prisma validate` passes.

---

## Sampling Rate

- **After every task commit:** Run `cd mobile && flutter test test/unit/core/auth/ test/unit/core/storage/ test/widget/features/auth/` (or the focused suite named in the task row below).
- **After every plan wave:** Run `cd mobile && flutter test`, `npx tsc --noEmit`, `npx prisma validate`, and `npx vitest run tests/unit`.
- **Before `/gsd-verify-work`:** Full suite must be green; backend curl suite must be green against a live local server with clean `login_attempts` rows.
- **Max feedback latency:** 60 seconds (focused suites measured 4–8 s).

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Threat Ref | Secure Behavior | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|------------|-----------------|-----------|-------------------|-------------|--------|
| 18-01a-01 | 01a | 1 | REQ-AUTH-01/04, REQ-BE-01 | T-18-SC | JWT expiry parsed from signed payload; 4 routes registered; freezed models serialize | unit | `cd mobile && flutter test test/unit/utils/jwt_utils_test.dart` | ✅ | ✅ green (20/20) |
| 18-01b-01 | 01b | 1 | REQ-AUTH-01/04, REQ-BE-01 | T-18-02/04/05/06 | Tokens persisted in secure storage; biometric-gated read; Bearer header attached; 401 → single-flight refresh → retry; failure clears tokens | unit + integration | `cd mobile && flutter test test/unit/core/storage/token_store_test.dart test/unit/core/auth/session_refresh_flow_test.dart --dart-define=API_BASE_URL=http://127.0.0.1:43219` | ✅ (refresh test added by this audit) | ✅ green (16 + 5) |
| 18-01c-01 | 01c | 1 | REQ-AUTH-01/02/04/05, REQ-BE-01/03 | T-18-03/04/05 | Session restore validates via `/subscription`; 401 → refresh → authenticated; refresh failure → clear + unauthenticated; login/register/logout state transitions | unit | `cd mobile && flutter test test/unit/core/auth/auth_notifier_test.dart test/unit/core/auth/session_refresh_flow_test.dart --dart-define=API_BASE_URL=http://127.0.0.1:43219` | ✅ (refresh test added by this audit) | ✅ green (10 + 5) |
| 18-01d-01 | 01d | 1 | REQ-AUTH-01 | T-18-06 | Resume triggers gate when tokens exist; cancel/error clears tokens and locks out | unit | `cd mobile && flutter test test/unit/core/auth/biometric_gate_test.dart` | ✅ | ✅ green (7/7); hardware prompt is Manual-Only |
| 18-01d-02 | 01d | 1 | REQ-PING-05 (consumer) | — | Connectivity stream emits distinct network changes, helper statuses correct | unit | `cd mobile && flutter test test/unit/core/connectivity/connectivity_service_test.dart` | ✅ | ✅ green (6/6) |
| 18-01d-03 | 01d | 1 | REQ-AUTH-03/04 | T-18-01 | Canonical `nonce_` prefix; cold-start + runtime deep links; poll 202 → 200 → persist → restore; 409/410/cancel stop polling | unit + integration | `cd mobile && flutter test test/unit/core/deep_link/deep_link_handler_test.dart test/integration/deep_link_tracer_test.dart` | ✅ | ✅ green (15 + 2); real Telegram messenger leg is Manual-Only |
| 18-01e-01 | 01e | 2 | REQ-AUTH-01/03/04/05 | T-18-01/02/06 | Native App Links `autoVerify`, Universal Links entitlement, VPN permissions; on-device vertical slice | smoke + config | `grep -q autoVerify mobile/android/app/src/main/AndroidManifest.xml && grep -q FlutterDeepLinkingEnabled mobile/ios/Runner/Info.plist && cd mobile && flutter test integration_test/deep_link_tracer_test.dart` | ✅ | ✅ green (config + 6 host tests); signed-link verification is Manual-Only |
| 18-02-01 | 02 | 1 | REQ-AUTH-01, REQ-BE-01 | T-18-07/08/09/10 | Login validates input, rate-limits, returns 15m/30d JWT pair; generic 401 | integration (HTTP) | `BASE_URL=http://localhost:3200 bash scripts/test-mobile-auth.sh` | ✅ | ✅ green (33/33 assertions, re-run this audit) |
| 18-02-02 | 02 | 1 | REQ-AUTH-02/03, REQ-BE-01/03 | T-18-08/10/11/12/13 | Register/refresh/nonce/poll/subscription routes; one-time 10-min nonce; rotation + watermark; well-known files served | unit + integration | `npx vitest run tests/integration/mobile-telegram-nonce.test.ts tests/unit/mobile-subscription-route.test.ts tests/unit/auth-rate-limit.test.ts && npx prisma validate && BASE_URL=http://localhost:3200 bash scripts/test-mobile-auth.sh` | ✅ | ✅ green (30/30 vitest + 33/33 curl + valid schema) |
| 18-02-03 | 02 | 1 | REQ-AUTH-01..04 | T-18-07..13 | Script asserts every endpoint's status code and response shape, exits 0 only when all pass | smoke | `BASE_URL=http://localhost:3200 bash scripts/test-mobile-auth.sh` | ✅ | ✅ green (33/33 this audit; requires clean `login_attempts` in local DB) |
| 18-03-01 | 03 | 3 | REQ-AUTH-01/04/05 | T-18-14/15/17/18 | Login form min-8/email validation, loading state, navigation, allowlisted RU error copy | widget | `cd mobile && flutter test test/widget/features/auth/login_screen_test.dart test/widget/app/router_test.dart` | ✅ | ✅ green (10 + 6) |
| 18-03-02 | 03 | 3 | REQ-AUTH-02/03/04/05 | T-18-14/19/20 | Register confirm match, Telegram wait screen cancel, logout clears tokens, router redirects on restore, providers resolve | widget + integration | `cd mobile && flutter test test/widget/features/auth/register_screen_test.dart test/widget/app/router_test.dart && flutter test integration_test/auth_validation_test.dart` | ✅ | ✅ green (10 + 6 + 4); `auth_validation_test.dart` flaked once headless, green on rerun |
| 18-03-03 | 03 | 3 | REQ-AUTH-01..05 | T-18-14..20 | Semantic labels, dynamic type, contrast, localized notices; biometric resume cancel/fail | widget + unit | `cd mobile && flutter test test/widget/app/accessibility_test.dart test/widget/features/auth/ test/unit/core/auth/auth_notice_test.dart && flutter test integration_test/auth_validation_test.dart` | ✅ | ✅ green (12 + 20 widget/unit); 8 on-device scenarios live in Manual-Only/UAT harness |

*Status: ⬜ pending · ✅ green · ❌ red · ⚠️ flaky*

---

## Wave 0 Requirements

- [x] `mobile/test/unit/utils/jwt_utils_test.dart` — REQ-AUTH-01/04 JWT expiry claims
- [x] `mobile/test/unit/core/storage/token_store_test.dart` — REQ-AUTH-01/04 token CRUD + biometric read options
- [x] `mobile/test/unit/core/auth/auth_notifier_test.dart` — REQ-AUTH-01/02/04/05 state machine
- [x] **`mobile/test/unit/core/auth/session_refresh_flow_test.dart`** — NEW this audit; closes the research Wave 0 item "`test/unit/api/` — dio client, interceptors tests" and the two PLAN 01c refresh branches that had **no** test. Real HTTP round trip against a loopback stub server.
- [x] `mobile/test/unit/core/deep_link/deep_link_handler_test.dart` + `mobile/test/integration/deep_link_tracer_test.dart` — REQ-AUTH-03 poll/persist/biometric/logout slice
- [x] `mobile/test/widget/features/auth/{login,register}_screen_test.dart` + `mobile/test/widget/app/router_test.dart` — UI + redirect regressions (F4/F5/G-18-3/G-18-4)
- [x] `scripts/test-mobile-auth.sh` — backend HTTP coverage (substitute for research's never-created `tests/unit/mobile-auth-routes.test.ts`; 33/33 green against a live local server)
- [x] Framework install — `flutter_test`, `integration_test`, `mocktail`, `vitest` all present in `mobile/pubspec.yaml` / `package.json`
- [x] No `18-CONTEXT.md` exists for this phase (research §"User Constraints" records agent discretion); no artifact missing

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions |
|----------|-------------|------------|-------------------|
| Real biometric prompt on resume; cancel/success branches on hardware | REQ-AUTH-01 | iOS Simulator cannot present a Face ID challenge; no biometric hardware/enrolment in host environment. Gate decision logic is unit-tested (7 tests). | On a real iPhone/Android device, log in, background the app for >1 s, resume: Face ID / Touch ID / Android Biometric must appear. Cancel → «Вход» and empty keychain; success → stay on home. |
| Signed Android App Links / iOS Universal Links | REQ-AUTH-03 | `public/.well-known/assetlinks.json` still has placeholder `AA:BB:CC:...` and AASA has placeholder `TEAMID`; no release keystore or Apple Team ID in the project. | After release signing, replace both placeholders with the real SHA-256 fingerprint and Team ID, then open `https://dash.3set.online` and `https://3set.online` on a device: the installed app must open without a browser chooser. |
| Real Telegram messenger leg of the deep-link round trip | REQ-AUTH-03 | Telegram is not installed on the simulator. The nonce route, webhook secret, bot `/start`, `bindMobileNonce`, poll route and client polling are production code and were exercised with a local Telegram stub (`uat4_telegram_local_test.dart`, 1/1). | On a device with Telegram, tap «Войти через Telegram» → Start in the bot → return to the app; expect 202 → 200, token pair stored, home screen. |
| Full 8-scenario device integration matrix (cold launch, login, register, deep link, biometric, logout, restore×2) | REQ-AUTH-01..05 | `integration_test/*_test.dart` are host smoke tests; the real-device scenarios are driven by the UAT harness (`uat2*`, `uat3`, `uat4`) against a local backend. Five of seven UAT cases passed; the two blocked cases are the hardware/signing items above. | Run `flutter test integration_test/uat2_auth_local_test.dart`, `uat2b_login_local_test.dart`, `uat3_restore_local_test.dart`, `uat4_telegram_local_test.dart` with `--dart-define=API_BASE_URL=http://<host>:3200 -d <device>` (see `18-UAT.md`). |

---

## Validation Sign-Off

- [x] All tasks have `<automated>` verify or Wave 0 dependencies
- [x] Sampling continuity: no 3 consecutive tasks without automated verify
- [x] Wave 0 covers all MISSING references (interceptor/session-refresh gap closed by the new test)
- [x] No watch-mode flags
- [x] Feedback latency < 60s (measured 4–8 s for focused suites)
- [x] `nyquist_compliant: true` set in frontmatter

**Approval:** approved 2026-11-30

---

## Validation Audit 2026-11-30

**State B reconstruction.** No `18-VALIDATION.md` existed. Coverage was rebuilt from all seven plan/summary pairs, the requirement register, research, verification, UAT, security and coverage artifacts, then checked by executing the automated commands. No implementation file was modified.

### Genuine gaps found and filled

| Gap | Requirement | Evidence it was uncovered | Resolution | Iterations |
|-----|-------------|---------------------------|------------|------------|
| No automated test for `AuthInterceptor` Bearer attachment, 401 single-flight refresh, retry with rotated token, or token clearing on refresh failure | REQ-AUTH-01/04, T-18-05 | `18-01b-SUMMARY.md` D4 marked `human_judgment: true` ("unit tests cover TokenStore but not full interceptor flow"); `mobile/test/unit/core/api/dio_client_test.dart` tests only log redaction; research Wave 0 listed `test/unit/api — dio client, interceptors tests` as missing | 3 behavioral tests in `mobile/test/unit/core/auth/session_refresh_flow_test.dart` | 3/3 (see below) |
| No automated test for session restore with an expired access token (401 → refresh → authenticated) or for refresh failure (clear tokens → unauthenticated) | REQ-AUTH-04, T-18-04/08 | `18-01c-SUMMARY.md` lists only one `build` test ("no tokens → unauthenticated"); `auth_notifier_test.dart` confirms no refresh branch test although PLAN 01c required four; `18-VERIFICATION.md` marked both truths PASS by code inspection only | 2 behavioral tests in the same new file | 3/3 (shared debug loop) |

Debug iterations for the new test file:

| Iteration | Error type | Action | Result |
|-----------|------------|--------|--------|
| 1 | Compile errors (`Override` type, `Object` vs `Object?` map values) | Fixed test-only types | Compiles |
| 2 | flutter_test's global `HttpOverrides` faked every request with 400 | Disabled the override in `setUpAll` so the loopback stub server is reached | 4/5 green |
| 3 | `MissingPluginException` from the fresh client's `flutter_secure_storage` read | Mocked the platform method channel with an in-memory token map; tightened the server to require `Bearer access_new` on re-validation | 5/5 green |

### Verification commands executed (all on 2026-11-30)

| Command | Result |
|---------|--------|
| `cd mobile && flutter test <9 focused phase-18 suites>` | **104/104 passed** |
| `cd mobile && flutter test test/unit/core/auth/session_refresh_flow_test.dart --dart-define=API_BASE_URL=http://127.0.0.1:43219` | **5/5 passed** (new) |
| `cd mobile && flutter test test/widget/app/accessibility_test.dart test/unit/core/auth/auth_notice_test.dart` | **12/12 passed** |
| `cd mobile && flutter test integration_test/auth_validation_test.dart` | **4/4 passed on rerun** (first headless run 2/4 — timing flake; deterministic widget suites cover the same assertions) |
| `cd mobile && flutter analyze` | 2312 pre-existing style issues; **0 errors/warnings in Phase-18 files** |
| `npx tsc --noEmit` | **0 errors** |
| `npx prisma validate` | schema valid |
| `npx vitest run tests/integration/mobile-telegram-nonce.test.ts tests/unit/mobile-subscription-route.test.ts tests/unit/auth-rate-limit.test.ts` | **30/30 passed** |
| `BASE_URL=http://localhost:3200 bash scripts/test-mobile-auth.sh` | **33/33 assertions passed** (local Next server + local `test` Postgres) |

### Requirement classification

| Requirement | Classification | Justification |
|-------------|----------------|---------------|
| REQ-AUTH-01 Email/Password Login | COVERED | Widget form validation + JWT utils + token store + new interceptor Bearer/refresh tests; hardware biometric prompt is Manual-Only. |
| REQ-AUTH-02 Register Flow | COVERED | `register_screen_test.dart` (10) + backend curl suite (409/400 cases) + UAT device case 2. |
| REQ-AUTH-03 Telegram Deep-Link Auth | COVERED (code) / PARTIAL (external leg) | 15 handler tests + 2 tracer tests + vitest nonce round trip + UAT case 4 with local Telegram stub; real messenger and signed-link legs are Manual-Only. |
| REQ-AUTH-04 Session Restore | COVERED | `auth_notifier_test.dart` + 2 new refresh tests exercise valid/expired/invalid paths with real HTTP round trip; UAT case 3 on device. |
| REQ-AUTH-05 Logout | COVERED | Notifier logout test verifies `clearAll` + unauthenticated; router tests verify redirect; UAT cases 2/4 verify on device. VPN teardown is a documented Phase-20 stub. |
| REQ-BE-01/REQ-BE-03 Backend auth | COVERED | 30 vitest tests + 33 curl assertions + `prisma validate`; no need for the research's uncreated `tests/unit/mobile-auth-routes.test.ts`. |

### Caveats

- The curl suite is order-sensitive to rate-limit state: a prior UAT run leaves `login_attempts` rows for `test_login@example.com` and `__register__`, yielding 429 and a false FAIL. Delete those local test-DB rows before re-running (done for this audit). This is a harness/environment condition, not an implementation defect.
- `integration_test/auth_validation_test.dart` flaked once headless (2/4, then 4/4); it is a device-oriented harness. Its assertions are duplicated by deterministic widget tests, so no requirement is left without a stable automated test.
- `18-VERIFICATION.md` frontmatter reports `score: 36/36` while the task brief cited 36/37; its table contains 36 numbered truths. No unaccounted 37th truth was found in any PLAN `must_haves` block.

### Files for commit

- `.planning/phases/18-foundation-auth-5-days/18-VALIDATION.md`
- `mobile/test/unit/core/auth/session_refresh_flow_test.dart`
