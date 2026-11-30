---
status: testing
phase: 18-foundation-auth-5-days
source: [18-01a-SUMMARY.md, 18-01b-SUMMARY.md, 18-01c-SUMMARY.md, 18-01d-SUMMARY.md, 18-01e-SUMMARY.md, 18-02-SUMMARY.md, 18-03-SUMMARY.md, 18-VERIFICATION.md]
started: 2026-11-27T10:35:00Z
updated: 2026-11-30T16:40:00Z
---

## Current Test

number: 3
name: Session restore across app restart
expected: |
  While logged in, kill and relaunch the app → it skips «Вход» and shows the home
  screen without asking for the password again.
awaiting: none — test 3 passed on rerun after the router fix (see G-18-3). Remaining
  tests 4–6 are blocked on external prerequisites (real Telegram account + deployed
  bot, real biometric hardware, release signing keys).

## Tests

### 1. Cold start smoke test

expected: Backend boots without errors, the app launches on the login screen, and `GET /api/mobile/subscription` without a token returns 401 (server is live).
result: pass — backend boots on `next start -p 3200` against the local `test` database (`/api/health` → `{status:"ok",worker:true}`), and `GET /api/mobile/subscription` without a token returns 401.

### 2. Email/password login and register

expected: Register with a fresh email + password ≥ 8 (confirm matches) → auto-login → home screen. Logout → «Вход». Wrong password → toast «Неверный email или пароль». Short password → inline «Пароль должен быть минимум 8 символов».
result: pass — run on the iOS 26.5 simulator against `http://localhost:3200` with real HTTP and real Postgres. `uat2_auth_local_test.dart`: register `uat18-local@example.com` → home («Простой VPN», greeting «Uat…»), logout via profile → confirm dialog → «Вход», wrong password → snackbar «Неверный email или пароль». `uat2b_login_local_test.dart`: correct email/password → home. Client-side validation (short password, invalid email, confirm mismatch) was already green in `auth_validation_test.dart`. Evidence: `All tests passed!` for both files; the user row exists in the `test` database (`users.email = uat18-local@example.com`).

### 3. Session restore across app restart

expected: While logged in, kill and relaunch the app → it skips «Вход» and shows the home screen without asking for the password again.
result: pass — after fixing the router redirect (G-18-3, defect F5), `uat3_restore_local_test.dart --dart-define=API_BASE_URL=http://localhost:3200` on a fresh app process prints `DIAG relaunch tokens: access=163 refresh=164 userId=16583` and lands on home (`All tests passed!`, 1/1). Root cause of the earlier «Вход»: GoRouter re-ran its redirect synchronously from `refreshListenable` before Riverpod recomputed the derived `authStateProvider`, so the redirect still saw `AuthState.loading` and bounced the restored session back to `/auth`; the redirect now reads `authNotifierProvider` (the source of truth) directly. Instrumented evidence from the failing build: `router.listener fired value=_Authenticated` immediately followed by `redirect loc=/auth auth=false value=_Loading notifier=_Authenticated`. Regression check: `flutter test test/widget/app/router_test.dart` — 6/6 pass (unauth → auth, auth → home, auth routes preserved).
reported: "relaunch → «Вход» при живых токенах в keychain и 200 на /subscription"
severity: blocker

### 4. Telegram deep-link round trip

expected: Tap «Войти через Telegram» → Telegram opens `t.me/set3vpn_bot?start=nonce_<nonce>` → press Start → return to the app → «Ожидание авторизации» resolves → home screen with an authenticated session.
result: partial — the bot-side handshake that blocked this test is implemented and green: `lib/bot.ts:256` parses the start payload with `parseNonceStartPayload` and calls `bindMobileNonce` (`lib/telegram-mobile-nonce.ts`), and `tests/integration/mobile-telegram-nonce.test.ts` passes 11/11 against real Postgres — nonce issued → `/start nonce_` binds `telegramId` → poll flips `202 pending` → `200 {tokenPair}`, plus single-use 409, expiry, re-aim rejection and "a cabinet `link_` token is never bound". NOT YET RUN: the same round trip from the real app with a real Telegram account pressing Start on the deployed bot.

### 5. Biometric unlock on resume

expected: With a session active, background the app and resume → Face ID / Touch ID / Android biometric prompt appears. Cancel → tokens are cleared and the app returns to «Вход». Success → session stays.
result: blocked — the iOS Simulator cannot present a real Face ID challenge for the gate, so the cancel/success branches cannot be exercised. Gating logic itself is unit-tested (`biometric_gate_test.dart`); device verification needs real hardware.

### 6. Signed deep links (Android App Links / iOS Universal Links)

expected: After release signing, `https://dash.3set.online/...` and `https://3set.online/...` open the installed app directly (no browser chooser). Requires the real `assetlinks.json` SHA-256 fingerprint and AASA Team ID.
result: blocked — `public/.well-known/assetlinks.json` still holds the placeholder fingerprint `AA:BB:CC:...` and `apple-app-site-association` holds `TEAMID.com.3set.mobile`. There is no release keystore (`mobile/android/app/*.jks` and `mobile/key.properties` absent) and no Apple Team ID in the project, so the real values cannot be produced.

### 7. Backend mobile auth curl suite

expected: `scripts/test-mobile-auth.sh` passes all 17 cases against a running server (login valid/invalid/malformed, register new/duplicate/mismatch, refresh valid/invalid, nonce, poll pending/expired, subscription valid/missing/invalid, well-known files).
result: pass — 33/33 assertions green earlier against a scratch database on port 3200; the auth routes themselves are unchanged since that run and were exercised again by the device tests above.

## Summary

total: 7
passed: 4
partial: 1
failed: 0
blocked: 2
pending: 0

## Defects found and fixed while running UAT 2

| # | Defect | Fix |
|---|--------|-----|
| F1 | The iOS app could not build at all: `PacketTunnelProvider.startTunnel` used `[String: Any]?`, which no longer overrides the iOS 26 signature (`[String: NSObject]?` + `@Sendable` completion) | Signature aligned with the SDK (`mobile/ios/PacketTunnel/PacketTunnelProvider.swift`) |
| F2 | `AppDelegate` re-declared `UNUserNotificationCenterDelegate`, which `FlutterAppDelegate` already conforms to → redundant-conformance build error | Conformance removed; the delegate assignment still compiles through the superclass |
| F3 | Simulator install failed: the `PacketTunnel` target built without `CFBundleVersion`/`CFBundleShortVersionString` (its build configs had no Flutter xcconfig base) and declared `CFBundlePackageType = APEX` | Added `Debug/Release.xcconfig` as the target's base configuration and set `$(PRODUCT_BUNDLE_PACKAGE_TYPE)` |
| F4 | **Every user-visible toast was silently dropped**: `MaterialApp.router` never received `ErrorToastService.scaffoldMessengerKey`, so `scaffoldMessengerKey.currentState` was always null (wrong password, no connection, copy failures) | `scaffoldMessengerKey` wired in `mobile/lib/main.dart` |
| F5 | **Session restore was overwritten by the router**: GoRouter re-runs `redirect` synchronously from `refreshListenable` (before Riverpod recomputes the derived `authStateProvider`), so the redirect still read `AuthState.loading` and a successfully restored session was sent back to `/auth` on every relaunch | `redirect` now reads `authNotifierProvider` instead of the derived provider (`mobile/lib/app/router.dart`) |

## Gaps

- gap_id: G-18-1
  truth: "Telegram deep-link login completes: /start nonce_ binds the app-issued nonce and the app's poll returns a token pair"
  status: resolved
  reason: "Previously failed: the bot parsed only login_ and link_, so poll stayed 202 until TTL expiry"
  severity: blocker
  test: 4
  root_cause: "Bot /start handler had no nonce_ branch"
  artifacts: ["lib/telegram-mobile-nonce.ts", "lib/bot.ts", "tests/integration/mobile-telegram-nonce.test.ts"]
  missing: []
  resolved_by: "out-of-band fix (no gap-closure plan): nonce-only bind, SEED-001 / REQ-AUTH-03"
  resolved_at: "2026-11-30"
- gap_id: G-18-2
  truth: "UAT 2 and 3 run against a non-production backend so login/restart can be exercised for real"
  status: resolved
  reason: "Previously blocked: the base URL was hardcoded to production with no override"
  severity: major
  test: 2
  root_cause: "No --dart-define override for the API base URL"
  artifacts: ["mobile/lib/app/constants.dart", "mobile/lib/core/api/dio_client.dart", "mobile/lib/core/api/auth_interceptor.dart"]
  missing: []
  resolved_by: "out-of-band fix (no gap-closure plan): API_BASE_URL dart-define"
  resolved_at: "2026-11-30"
- gap_id: G-18-3
  truth: "A relaunch with stored tokens restores the session and shows home instead of «Вход»"
  status: resolved
  reason: "Previously failed: relaunch → «Вход» при живых токенах в keychain и 200 на /subscription"
  severity: blocker
  test: 3
  root_cause: "GoRouter redirect read the derived `authStateProvider` while being re-run synchronously from `refreshListenable`; Riverpod had not recomputed it yet, so the redirect saw `AuthState.loading` and refused `/` although the notifier already held an authenticated state (instrumented: listener fired with `_Authenticated`, redirect read `_Loading`)."
  artifacts: ["mobile/lib/app/router.dart"]
  missing: []
  debug_session: "Instrumented `AuthNotifier._restoreSession` + router redirect on the iOS 26.5 simulator: tokens present (163/164 bytes, userId 16583), `/api/mobile/subscription` 200, `restore.AUTHENTICATED` reached, router listener fired with `_Authenticated`, redirect then read `_Loading` and stayed on `/auth`."
  resolved_by: "out-of-band fix (no gap-closure plan): redirect reads authNotifierProvider; verified by uat3_restore_local_test.dart (1/1) and router_test.dart (6/6)"
  resolved_at: "2026-11-30"
- gap_id: G-18-4
  truth: "The wrong-password notice «Неверный email или пароль» is visible to the user"
  status: resolved
  reason: "Found during UAT 2: the snackbar was never shown because the messenger key was not attached to MaterialApp"
  severity: major
  test: 2
  root_cause: "MaterialApp.router without scaffoldMessengerKey"
  artifacts: ["mobile/lib/main.dart"]
  missing: []
  resolved_by: "out-of-band fix (no gap-closure plan): scaffoldMessengerKey wiring"
  resolved_at: "2026-11-30"
