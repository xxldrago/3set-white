---
status: partial
phase: 18-foundation-auth-5-days
source: [18-01a-SUMMARY.md, 18-01b-SUMMARY.md, 18-01c-SUMMARY.md, 18-01d-SUMMARY.md, 18-01e-SUMMARY.md, 18-02-SUMMARY.md, 18-03-SUMMARY.md, 18-VERIFICATION.md]
started: 2026-11-27T10:35:00Z
updated: 2026-11-30T10:33:41Z
---

## Current Test

[testing complete — 5 passed, 2 blocked on external prerequisites (biometric hardware, release signing keys)]

## Tests

### 1. Cold start smoke test

expected: Backend boots without errors, the app launches on the login screen, and `GET /api/mobile/subscription` without a token returns 401 (server is live).
result: pass — backend boots on `next start -p 3200` against the local `test` database (`/api/health` → `{status:"ok",worker:true}`), and `GET /api/mobile/subscription` without a token returns 401. Re-run 2026-11-30: backend on :3200 returned `{"status":"ok","uptime":6.65,"worker":true}` and the simulator tests launched against it.

### 2. Email/password login and register

expected: Register with a fresh email + password ≥ 8 (confirm matches) → auto-login → home screen. Logout → «Вход». Wrong password → toast «Неверный email или пароль». Short password → inline «Пароль должен быть минимум 8 символов».
result: pass — run on the iOS 26.5 simulator against `http://localhost:3200` with real HTTP and real Postgres. `uat2_auth_local_test.dart`: register `uat18-local@example.com` → home («Простой VPN», greeting «Uat…»), logout via profile → confirm dialog → «Вход», wrong password → snackbar «Неверный email или пароль». `uat2b_login_local_test.dart`: correct email/password → home. Client-side validation (short password, invalid email, confirm mismatch) was already green in `auth_validation_test.dart`. Re-run 2026-11-30 on iPhone 17 Pro simulator (iOS 26.5) against local backend :3200: `uat2_auth_local_test.dart` and `uat2b_login_local_test.dart` both green; the late Drift `ConnectionClosedException` in uat2b was a harness race and was fixed in quick task `261130-se5` (500 ms pump before teardown).. Evidence: `All tests passed!` for both files; the user row exists in the `test` database (`users.email = uat18-local@example.com`).

### 3. Session restore across app restart

expected: While logged in, kill and relaunch the app → it skips «Вход» and shows the home screen without asking for the password again.
result: pass — after fixing the router redirect (G-18-3, defect F5), `uat3_restore_local_test.dart --dart-define=API_BASE_URL=http://localhost:3200` on a fresh app process prints `DIAG relaunch tokens: access=163 refresh=164 userId=16583` and lands on home (`All tests passed!`, 1/1). Root cause of the earlier «Вход»: GoRouter re-ran its redirect synchronously from `refreshListenable` before Riverpod recomputed the derived `authStateProvider`, so the redirect still saw `AuthState.loading` and bounced the restored session back to `/auth`; the redirect now reads `authNotifierProvider` (the source of truth) directly. Instrumented evidence from the failing build: `router.listener fired value=_Authenticated` immediately followed by `redirect loc=/auth auth=false value=_Loading notifier=_Authenticated`. Regression check: `flutter test test/widget/app/router_test.dart` — 6/6 pass (unauth → auth, auth → home, auth routes preserved). Re-run 2026-11-30: `uat3_restore_local_test.dart` on the same simulator printed `DIAG relaunch tokens: access=163 refresh=164 userId=16583` and landed on home — `All tests passed!` (1/1).
reported: "relaunch → «Вход» при живых токенах в keychain и 200 на /subscription"
severity: blocker

### 4. Telegram deep-link round trip

expected: Tap «Войти через Telegram» → Telegram opens `t.me/set3vpn_bot?start=nonce_<nonce>` → press Start → return to the app → «Ожидание авторизации» resolves → home screen with an authenticated session.
result: pass (local, Telegram network simulated at the webhook boundary) — new harness `uat4_telegram_local_test.dart` drives the whole round trip on the iOS 26.5 simulator: tap «Войти через Telegram» → app issues a real nonce → the app's t.me URL is captured (`https://t.me/set3vpn_bot?start=nonce_bf82…`) → one real Telegram `Update` (`/start nonce_…`, id `900000001`) is POSTed to the real bot webhook with the real secret header → the bot's `/start` handler binds the nonce and answers «✅ Вход подтверждён…» (via a local `TELEGRAM_API_ROOT` stand-in, so nothing leaves the machine) → the app's own 3 s poll flips `202 → 200 {tokenPair}` → «Ожидание авторизации» resolves → home («Простой VPN») with `access=169 refresh=171 userId=16584` persisted. `All tests passed!` (1/1). Telegram itself is not installed on the simulator, so the messenger leg is the only simulated part; nonce route, webhook secret check (403 without the header, verified by curl), bot handler, `bindMobileNonce`, poll route and `DeepLinkHandler`/`AuthNotifier` are production code. This run found and fixed defect F6 (double `nonce_` prefix), which is why a real Start press could never bind. Re-run 2026-11-30 with the local Telegram stub on :3199 and backend :3200: `DIAG telegram nonce length=38` (`nonce_` + 32 hex) and `DIAG telegram login landed on home: access=169 refresh=171 userId=16584` — `All tests passed!` (1/1). This confirms G-18-5's prefixed `nonce_` form end-to-end.

### 5. Biometric unlock on resume

expected: With a session active, background the app and resume → Face ID / Touch ID / Android biometric prompt appears. Cancel → tokens are cleared and the app returns to «Вход». Success → session stays.
result: blocked — the iOS Simulator cannot present a real Face ID challenge for the gate, so the cancel/success branches cannot be exercised. Gating logic itself is unit-tested (`biometric_gate_test.dart`); device verification needs real hardware.

### 6. Signed deep links (Android App Links / iOS Universal Links)

expected: After release signing, `https://dash.3set.online/...` and `https://3set.online/...` open the installed app directly (no browser chooser). Requires the real `assetlinks.json` SHA-256 fingerprint and AASA Team ID.
result: blocked — `public/.well-known/assetlinks.json` still holds the placeholder fingerprint `AA:BB:CC:...` and `apple-app-site-association` holds `TEAMID.com.3set.mobile`. There is no release keystore (`mobile/android/app/*.jks` and `mobile/key.properties` absent) and no Apple Team ID in the project, so the real values cannot be produced.

### 7. Backend mobile auth curl suite

expected: `scripts/test-mobile-auth.sh` passes all 17 cases against a running server (login valid/invalid/malformed, register new/duplicate/mismatch, refresh valid/invalid, nonce, poll pending/expired, subscription valid/missing/invalid, well-known files).
result: pass — 33/33 assertions green earlier against a scratch database on port 3200; the auth routes themselves are unchanged since that run and were exercised again by the device tests above. Re-run 2026-11-30 against backend :3200: **33/33 assertions passed** after quick task `261130-se5` replaced the stale `.keys` check with the current `/subscription` contract.

## Summary

total: 7
passed: 5
partial: 0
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
| F6 | **Telegram login could never bind**: the server-issued token is already `nonce_<32 hex>`, but `TelegramWaitScreen` prefixed it again, so the t.me link carried `start=nonce_nonce_…` and the bot's `/^nonce_[0-9a-f]{32}$/` parser rejected it — a real Start press left the app polling 202 until cancel | Deep-link payload built from the nonce verbatim (prefix only added when missing) in `mobile/lib/features/auth/screens/telegram_wait_screen.dart` |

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
- gap_id: G-18-5
  truth: "Every nonce handed to the poll endpoint carries the `nonce_` prefix the server requires"
  status: resolved
  reason: "Latent inconsistency found while closing test 4: `DeepLinkHandler.extractNonce` strips `nonce_` from a t.me start payload and starts polling with the bare hex, while `GET /api/mobile/auth/telegram/poll` requires `nonce_…` and answers 400 otherwise. The production bot never sends the custom-scheme/t.me link back to the device, so no user-facing failure is proven; the unit tests currently assert the stripped value (`deep_link_handler_test.dart`)"
  severity: minor
  test: 4
  root_cause: "Two conventions for the nonce token in the same handshake: the prefixed form is the wire token, the stripped form was assumed by the deep-link parser"
  artifacts: ["mobile/lib/core/deep_link/deep_link_handler.dart", "app/api/mobile/auth/telegram/poll/route.ts"]
  resolution: "Quick task 261130-rs2: `extractNonce` now always returns the canonical `nonce_`-prefixed wire token (t.me payload verbatim; custom scheme prefixed only when missing, never double-prefixed; unsupported/missing → null). `deep_link_handler_test.dart` and the deep-link tracer expectations now assert prefixed tokens and prefixed poll mocks. Verified 15/15 unit tests and analyzer clean; commits 9277af5, 8aaffe7."
  resolved_by: "quick task 261130-rs2"
  resolved_at: "2026-11-30"
