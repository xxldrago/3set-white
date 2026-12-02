---
gsd_state_version: 1.0
milestone: v2.0
milestone_name: Мобильный клиент
current_phase: 23
current_phase_name: Hardening & Release
status: verifying
stopped_at: Completed 23-04-PLAN.md
last_updated: "2026-11-30T02:13:54.677Z"
last_activity: 2026-11-29
last_activity_desc: Phase 23 execution started
state_head: 4815b862d886b8b8d0b16f8bc59821ba05e28d35
progress:
  total_phases: 6
  completed_phases: 1
  total_plans: 39
  completed_plans: 39
  percent: 17
---

# Project State

## Project Reference

See: .planning/PROJECT.md (updated 2026-11-25)

**Core value:** Пользователь за пару кликов покупает или продлевает VPN-подписку через бота или кабинет и сразу получает рабочую ссылку подписки.
**Current focus:** Phase 23 — Hardening & Release

## Current Position

Phase: 23 (Hardening & Release) — EXECUTING
Plan: 6 of 6
Status: Phase complete — ready for verification
**Progress:** [██░░░░░░░░] 17% (1 of 6 phases verification-passed; 39 of 39 plans executed)
Last activity: 2026-12-02 - Closed phase 19 UAT 2/4/6 on a real Android device: per-user HWID unlocks 40 real ARTEMIDA outbounds, sing-box 1.14 schema + libbox lifecycle fixed, real RTT 357-706 ms

## Per-Milestone Progress

| Milestone | Phases | Completed | Status |
|-----------|--------|-----------|--------|
| v1.0 MVP | 6 | 6 | Shipped |
| v1.1 Расширенная аналитика | 5 | 5 | Shipped |
| v1.2 Стабилизация и качество | 5 | 5 | Completed |
| **v2.0 Мобильный клиент** | **6** | **1** | **Executing** |

## Active Workstreams

None (flat mode)

## Blockers

- Apple NetworkExtension entitlement (apply ASAP)
- Platega test credentials (requested)
- GPL-3.0 legal review (schedule)
- Phase 18 UAT: signed App Links/Universal Links (assetlinks fingerprint + AASA Team ID), biometric hardware
- Phase 18 UAT is closed locally (#1–#4 pass on the simulator; #4 simulates only Telegram's delivery — the real bot webhook, nonce route and poll are production code), so only #5 biometric hardware and #6 release signing keys remain; the Telegram leg on the deployed bot with a real account is still worth a smoke run before release
- REQ-NOTIF-02 (FCM token registration) deferred by D-08: no Firebase project, credentials or backend token route exist; no fake token/route added. Requires owner decision before a future scoped task.
- Phase 23-05: Play Console / App Store credentials, Android release signing and store form sign-off are external blockers; iOS TestFlight is additionally BLOCKED on the unapproved packet-tunnel entitlement (Phase 20 D-07). Source templates exist but no submission was performed.
- 23-06: git push of branch/tag mobile/v2.0.0 is BLOCKED on owner authorization; branch ahead of origin by 6, origin untouched.
- 23-06: five real testers (3 Android, 2 iOS) and store/TestFlight distribution remain BLOCKED on owner access; checklist slots unfilled and no results fabricated.

### Quick Tasks Completed

| # | Description | Date | Commit | Directory |
|---|-------------|------|--------|-----------|
| 261130-rs2 | Close G-18-5: make DeepLinkHandler.extractNonce return prefixed nonce_ form and update its unit tests | 2026-11-30 | 8aaffe7 | [261130-rs2-close-g-18-5-make-deeplinkhandler-extrac](./quick/261130-rs2-close-g-18-5-make-deeplinkhandler-extrac/) |
| 261130-se5 | Fix stale phase-18 UAT harness: subscription keys assertion and uat2b late Drift async | 2026-11-30 | 5dbaeec | [261130-se5-fix-stale-phase-18-uat-harness-subscript](./quick/261130-se5-fix-stale-phase-18-uat-harness-subscript/) |
| 261130-pd1 | Partner proxy domains: own domain → automatic Let's Encrypt cert → referral redirect | 2026-11-30 | 86f852d | [261130-pd1-partner-proxy-domains](./quick/261130-pd1-partner-proxy-domains/) |
| 261130-pd2 | Admin impersonation, partner filter, referral list fix, per-code stats, IP docs | 2026-11-30 | 68bd3ab | [261130-pd2-admin-partner-batch](./quick/261130-pd2-admin-partner-batch/) |
| 261130-pd3 | Domain binding on partner links page + zero IlyaESIM balance | 2026-12-01 | d0c5b9b | [261130-pd3-links-domain-balance](./quick/261130-pd3-links-domain-balance/) |
| 261130-w2w | Add Android integration test for real libbox RTT and urltest (phase 19 UAT 2 and 4) | 2026-11-30 | 5a3b1e1 | [261130-w2w-add-android-integration-test-for-real-li](./quick/261130-w2w-add-android-integration-test-for-real-li/) |
| 261130-wrw | Fix Android Kotlin build errors found during phase 19 emulator verification | 2026-11-30 | 60ceec2 | [261130-wrw-fix-android-kotlin-build-errors-found-du](./quick/261130-wrw-fix-android-kotlin-build-errors-found-du/) |
| 261130-x9c | Fix libbox ping config: strip ARTEMIDA legacy encryption field rejected by sing-box 1.14 | 2026-12-01 | b830fc3 | [261130-x9c-fix-libbox-ping-config-strip-artemida-le](./quick/261130-x9c-fix-libbox-ping-config-strip-artemida-le/) |
| 261201-0cf | Pin AGP 9.3.1 with compileSdk 37 and desugaring for Android builds | 2026-12-01 | d144b5d | [261201-0cf-pin-agp-8-13-and-compilesdk-37-with-desu](./quick/261201-0cf-pin-agp-8-13-and-compilesdk-37-with-desu/) |
| 261202-hwd | Per-user HWID + real sing-box 1.14 schema + libbox lifecycle so mobile pings return real RTT | 2026-12-02 | 4199d4e | — |

## Next Actions

1. Phase 19 UAT 2/4/6 closed on a real Android device with real RTT; phase 19 verification now `passed` (37/37)
2. Remaining formal closure blockers: phase 18 tests 5/6 (biometric hardware, release signing), phases 20–23 UAT, external credentials/legal, 47 open WINDOWS items, and the broken `our.3set.online` whitelabel DNS

## Decisions

- [Phase 18]: Flutter project scaffold created with Riverpod 3.4+, flutter_secure_storage 11.2+, dio 5.9+, app_links 6.4+, freezed + json_serializable, go_router 15+, Material 3 theme
- [Phase 18]: All 20 JwtUtils unit tests pass; flutter analyze clean (0 errors); flutter build ios --debug --no-codesign succeeds; build_runner generates freezed/json_serializable code without conflicts
- [Phase 18]: Used flutter_secure_storage v11 API with storageNamespace instead of deprecated encryptedSharedPreferences/keyAlias
- [Phase 18]: AuthInterceptor uses single-flight refresh pattern with Completer-based request queue
- [Phase 18]: Biometric reads for access token only; refresh token reads without biometric for background refresh
- [Phase 18]: TokenPair.fromJson used directly in refresh flow; userId extracted from TokenPair
- [Phase 18-01c]: AuthNotifier uses AsyncNotifierProvider for async session restore on app launch; session restore validates tokens via /api/mobile/subscription, attempts refresh on 401; login/register save tokens then re-trigger restore; logout clears storage
- [Phase 18-01d]: BiometricGate (WidgetsBindingObserver) triggers on app resume when tokens exist; ConnectivityService emits distinct connectivity stream; DeepLinkHandler parses Telegram deep links (t.me/set3vpn_bot, three-set-vpn://) and polls /api/mobile/auth/telegram/poll; unit tests cover all three providers
- [Phase 18-02]: All 6 mobile auth API routes implemented (login, register, refresh, telegram nonce, telegram poll, subscription); JWT access 15m / refresh 30d with rotation; Telegram nonce/poll flow with 10min TTL; credentialsChangedAt watermark for token revocation; assetlinks.json & apple-app-site-association served from /.well-known/; Prisma schema includes TelegramLinkToken; curl test suite validates all endpoints
- [Phase 18-01e]: Android App Links with autoVerify for dash.3set.online/3set.online; iOS Universal Links with associated domains; Android VPN/foreground permissions declared; integration test covers cold start deep link → polling → authenticated → biometric resume → logout vertical slice; DeepLinkHandler.extractNonce unit tests for Telegram and custom scheme formats; flutter analyze clean (0 errors); iOS build succeeds
- [Phase 18-03]: Flutter auth UI layer complete with LoginScreen, RegisterScreen, TelegramWaitScreen; AuthForm widget with validation; ErrorToast service; Riverpod providers for auth, home, subscription; GoRouter with auth-based redirects; home screen with bottom navigation and logout; widget tests for auth screens; flutter analyze clean (0 errors); all 83 unit tests pass; iOS build succeeds
- [Phase 18 verification]: 36/36 must-haves implemented; 103 tests pass; 0 analyzer errors; iOS build OK; on-device smoke 2/2. Status `human_needed` until UAT.
- [Phase 18 verification]: Fixed Telegram auth end to end — poll 200 body is `{tokenPair}`, token pair is persisted before `restoreSession()`, bot opens via `url_launcher`; DeepLinkHandler + biometric resume gate instantiated at app root; GoRouter refreshes redirects on auth changes.
- [Phase 18 verification 2026-11-30]: P0 gap closed out of band — bot `/start` now parses `nonce_` (`lib/telegram-mobile-nonce.ts`, `lib/bot.ts`), handshake proven by `tests/integration/mobile-telegram-nonce.test.ts` (11/11, real Postgres); `API_BASE_URL` dart-define added; `COVERAGE.md` added so the api-coverage verify gate passes
- [Phase 18 verification]: Biometric lock is a resume gate (`local_auth`) rather than a storage ACL read, so Face ID is not requested on every HTTP request; the interceptor reads tokens non-biometrically.
- [Phase 18 verification]: Session restore persists `userId` from the validated subscription user (backend token pair carries no `userId`), keeping the fast path alive.
- [Phase 19-server-pools-auto-ping-7-days]: D-01 gate confirmed locked: /api/mobile/servers source = getSubscriptionForUserId -> artemida.getSubscriptionLinks (NOT /pricing, NOT getKeyWithLinks); no load; no_active_key 403
- [Phase 19-server-pools-auto-ping-7-days]: 19-01: active-key gate adds explicit raw-status exclusion (expired/revoked/disabled/trial-expired) alongside deriveStatusKind; secrets confined to machine-only outbound
- [Phase 19]: 19-02: D-08 confirmed own-shim — own C-shared Go shim + ffigen on sing-box v1.14.4; NOT gomobile-via-ffigen, NOT sing-ffi, NOT community pkg, NOT URLTest C symbol
- [Phase 19]: 19-02: URLTest(outboundTag) returns error only; RTT async via WriteGroups URLTestDelay/URLTestTime (CommandGroup=2), 0,0 => offline; no-TUN config + CheckConfig + WG endpoint + NEW DNS; no secrets logged
- [Phase 19-server-pools-auto-ping-7-days]: 19-03: D-06 gate confirmed locked — ping primary = libbox.urltest HTTP-through-outbound via real URLTest(srv-<id>) + async WriteGroups URLTestDelay, NOT ICMP/NOT libbox_urltest/NOT sync RTT
- [Phase 19-server-pools-auto-ping-7-days]: 19-03: silent approx TCP fallback owned by PingRepository; LibboxPingService null on unavailable/0,0; no UI indication, no secrets logged
- [Phase 19-server-pools-auto-ping-7-days]: 19-03: 0,0 => offline fallback; online 0ms sample kept; no load field; rankBest is separate stable RTT-only ranking (REQ-PING-06 deferred)
- [Phase 19]: 19-04: Drift ping_cache PK(server_id,tab) with inclusive 60s TTL; re-ping only after expiry, manual refresh or network change
- [Phase 19]: 19-04: network-change clearPingCacheAndLastGood clears ping_cache + last_good but keeps per-tab selection and current_tab (D-11)
- [Phase 19]: 19-04: last_good PK(tab,server_id) dedupe most-recent-first capped at 5; current_tab singleton defaults to simple
- [Phase 19]: 19-04: PingCacheLookup.fresh made async so a Drift DAO can implement the cache seam; 19-03 fake cache and tests updated
- [Phase 19]: 19-05: D-16 gate confirmed locked - AppTheme.dark app-wide with ThemeMode.dark, M3 kept, AppTheme.light unused; no light toggle, no load, min password 8
- [Phase 19]: 19-05: bundled official OFL variable TTFs (Manrope/Unbounded/JetBrains Mono) instead of google_fonts - offline-safe, no new dependency
- [Phase 19]: 19-05: pingOffline=dim distinct from pingBad=red; pingColor thresholds 60/110/180, no load colors and no simulation
- [Phase 19]: 19-06: connect(mode) is server selection only (D-18) - quick 800ms last-good then 2000ms full ping, no tunnel/core.start/FSM
- [Phase 19]: 19-06: REQ-POOL-04 load bar remains deferred (D-04); best-server ranking is RTT-only with stable input order
- [Phase 19]: 19-06: currentTabProvider now persists PoolTab; bottomNavIndexProvider keeps phase-18 router compiling until 19-07
- [Phase 19]: 19-07: full prototype ServerPoolScreen composed from 7 widgets; no bottom nav in the screen (router swap is 19-08), no load bar and no simulation
- [Phase 19]: 19-07: single scrollable main column with pinned connect panel; fixes nested-flex overlap that collapsed the pool list and made tabs untappable
- [Phase 19]: 19-07: offline/retry banner outranks the no-key banner; refresh outcomes (no serverId) never announce a phantom server selection
- [Phase 19]: 19-07: segmented tabs use Semantics(selected/button/label) for aria-selected; IP/timer/traffic are dashes with a phase-20 note (no fake data)
- [Phase 19-server-pools-auto-ping-7-days]: D-15 gate confirmed locked: full prototype layout — remove bottom NavigationBar, home / renders ServerPoolScreen, add /shop stub, preserve auth routes/redirect/refreshListenable and deep-link/biometric listeners — User explicitly selected locked at the 19-08 decision checkpoint; matches the locked prototype layout decisions D-15/D-19 in 19-CONTEXT.md
- [Phase 20-01]: D-01 backend-full-config confirmed at blocking gate: GET /api/mobile/config builds the complete TUN config from serverId; client sends only serverId and never assembles config — User selected the locked option explicitly; secrets stay server-side and one contract serves the FSM, native tunnel and reconnect
- [Phase 20-01]: D-08 WireGuard stays a sing-box 1.14 endpoint, never an outbound; chosen outbound copied verbatim into endpoints (WG) or outbounds (others) — Must-have and CheckConfig smoke shape require WG as endpoint; all other protocols stay outbounds
- [Phase 20-01]: Per-request JWT + active-key gate on /config; unknown or malformed serverId returns 200 {ok:false,error:server_not_found}; provider errors degrade to 200 stable codes + Retry-After — D-03 requires expiry to drop the tunnel on reconnect; uniform domain-error envelope avoids 5xx and client transport exceptions
- [Phase 20]: D-05 confirmed at blocking gate as own-c-shared: TUN fd enters libbox through our own C-shared Go shim, regenerated via build.sh header + ffigen; no gomobile/sing-ffi/community package/libbox_urltest — Locked costly decision; smoke-proven ABI and one shim two modes
- [Phase 20]: 20-02: one shim, two config modes - no-TUN generate_204 ping path stays functional alongside the TUN path — D-08 additive TUN extension, no regression to phase-19 ping
- [Phase 20]: 20-02: fd stays platform-owned and libbox dups it internally; no reset export before CI evidence; no dummy-fd test — Non-TUN fd aborts with SIGABRT, cannot be caught in Dart
- [Phase 20]: 20-02: traffic {down,up,available} from libbox StatusMessage via WriteStatus + CommandStatus; no fabricated bytes — REQ-CONN-07 live counters, distinct from ping RTT fields
- [Phase 20]: 20-02: stop any existing no-TUN service before libbox_start_with_tun so the fd-carrying platform is used — Reload into the inert ping platform cannot supply a TUN fd (Rule 2)
- [Phase 20-03]: D-06 confirmed by the user at the blocking gate as kotlin-service: Kotlin VpnService + foreground service + method channel; no background-service plugin — Locked costly decision; correct OS lifecycle and fd ownership, rollback returns to no-TUN shim
- [Phase 20-03]: D-09 confirmed by the user at the blocking gate as always-on: kill switch permanently enabled, no toggle, no bypass — Locked costly decision; REQ-CONN-06 no leaks, no stale UI state, simpler FSM
- [Phase 20]: Phase 20-04 D-07 gate confirmed at blocking checkpoint: user explicitly selected compile-only — prepare NEPacketTunnelProvider + NEOnDemandRuleConnect + entitlements/embedded target as source-only; no tunnel build, sign or UAT until Apple approves packet-tunnel-provider entitlement; iOS fd KVC stays [ASSUMED], no private-API workaround or fake connected state. — Locked costly decision D-07 (CONTEXT.md); iOS compile-only, Android remains the verifiable tunnel path; Apple entitlement approval is an external blocker recorded in user_setup and STATE blockers.
- [Phase 20]: 20-04: iOS kill switch is source-level always-on via NEOnDemandRuleConnect for all interfaces, no toggle and no excluded routes; fd KVC stays [ASSUMED] risk T-20-13 with no private-API workaround or fake connected state; existing packet-tunnel-provider entitlement retained unchanged.
- [Phase 20]: 20-05: ConnectionState carries only phase/serverId/connectedAt/rtt/ip/down/up/errorCode; config and fd never enter FSM state — D-05/D-19 privacy boundary
- [Phase 20]: 20-05: cancel/revoke/disconnect await native bridge.stop() before idle with a generation token guarding stale callbacks — D-11/D-14 no orphan tunnel
- [Phase 20]: 20-05: config fetched opaquely from backend /config via shared Dio; connect calls phase-19 selection then prepare then bridge.start — D-01/D-03/D-10 client never assembles config
- [Phase 20]: 20-05: ten stable error codes map to exact locked RU toasts; logs carry only {code,state,durationMs} — D-12/D-19 no raw provider text reaches UI or logs
- [Phase 20]: D-15 confirmed reselect-reconnect: network change while connected clears ping cache + last-good, reselects best by RTT and performs full FSM reconnect with one RU toast — Human confirmed the blocking decision gate; best RTT on the new network while keeping the single FSM, VPN-only filter and generation token.
- [Phase 20]: 20-07: Connected Panel reads the single FSM; session identity is connectedAt so disconnect/reconnect cancel the 1 Hz timer and invalidate the cached IP
- [Phase 20]: 20-07: real api.ipify.org GET through the tunnel (2 s timeout) with InternetAddress validation and «—» fallback; libbox traffic counters formatted losslessly at two decimals; no fake IP/traffic
- [Phase 21-01]: D-01/D-04/D-05/D-16/D-10 gate confirmed "proceed-locked" at blocking checkpoint — user explicitly confirmed all five locked costly decisions before any code; D-10 includes changing already-shipped phase-19/20 /servers + /config gates via one shared server-side 24h grace predicate (boundary tests expiresAt ± 24h ± 1ms); single money pipeline (createOrder → shared Platega webhook → outbox/worker sole issuer, REQ-BE-05 superseded), server-quoted amount, in-app WebView behind separate blocking-human package gate, real Shop Screen with no bottom nav. No code written by this gate.
- [Phase 21-01]: D-05 flutter_inappwebview 6.1.5 package-legitimacy gate approved by human at blocking-human checkpoint — package identity/publisher (github.com/pichillilorenzo/flutter_inappwebview), exact stable pin 6.1.5 (NOT beta 6.2.0-beta.3) and SDK compatibility with Flutter 3.50.1 / Dart 3.14.0 explicitly confirmed; install only that pin; escalate on any resolution/analyze/build failure, no substitute package or beta.
- [Phase 21]: 21-01: locked proceed-locked gate confirmed D-01/D-04/D-05/D-16 and D-10 phase-19/20 grace-gate change; single issuer, server-quoted amounts
- [Phase 21]: 21-01: flutter_inappwebview 6.1.5 exact stable pin human-verified at blocking-human gate; no beta/substitute
- [Phase 21]: 21-01: REQ-BE-05 closed by supersession - no client-callable key issuer; webhook/outbox/worker sole issuer
- [Phase 21]: 21-02: D-10 implemented as one pure lib/subscription-view.ts predicate; /servers isActiveKey delegates to it and /config imports isActiveKey, so no inline duplicate status check exists.
- [Phase 21]: 21-02: Grace is exactly 24 hours (86_400_000ms); trial keys get graceUntil null and raw expired/revoked/disabled/trial-expired keys stay disqualified.
- [Phase 21]: 21-02: /subscription keeps the user identity block for Flutter session restore and returns no_active_key as 200 machine code rather than 403.
- [Phase 21]: 21-02: deviceLimit/devices surfaced for display only; add/remove enforcement stays Phase 22, and no client-callable key issuer was added.
- [Phase 21]: 21-03: /api/mobile/pricing is the single mobile price authority - one batched loop over TARIFF_DAYS through resolveTariffQuote, no hardcoded prices, mobile-only 2..10 device bounds with TARIFF_MAX_DEVICES left at 9999
- [Phase 21]: 21-03: /api/mobile/promo/apply is read-only - validatePromo preview returns a percentage only, consumePromo stays in createOrder, and unknown/malformed/exhausted/expired/fixed codes collapse to one promo_invalid code with no oracle
- [Phase 21]: 21-03: both new mobile routes degrade provider and unexpected failures to HTTP 200 stable codes with Retry-After on rate limits, never a 5xx, never provider text/requestId/promo code/amount in bodies or logs
- [Phase 21-subscription-purchase-7-days]: 21-04: hand-written freezed models with build_runner-generated parts; no OpenAPI generator (REQ-BE-08 deferred) — D-01/D-03/D-12/D-08 require server-authoritative prices, grace and promo percentages on the client contract
- [Phase 21-subscription-purchase-7-days]: 21-04: one SubscriptionFailure mapper with frozen Russian notices; unknown wire codes collapse to internal so no provider text or 5xx wording reaches the UI — T-21-23 requires stable UI copy at the provider → UI trust boundary
- [Phase 21-subscription-purchase-7-days]: 21-04: preview is presentation-only ceil(server unit × devices/2 × (1 − server percentage)); payment create posts intent only with no amount or discount — D-03 keeps the server amount authoritative (T-21-21)
- [Phase 21-subscription-purchase-7-days]: 21-04: payment create/status providers bind plan 01 routes and typed models; the mock payment URL is removed and no second key issuer was added — D-04/D-06 require the single webhook → outbox → worker issuer
- [Phase 21]: 21-05: real dark Shop Screen replaces the stub with five server-priced terms, 2..10 stepper, promo, persisted UI-only chips, live summary and no bottom nav
- [Phase 21]: 21-05: days/30 ring and confetti are CustomPainters; confetti fires only on a real CONFIRMED/provisioned edge with a real expiresAt date and no simulation
- [Phase 21]: 21-05: pay submits intent only (kind new/days/devices); payment chips stay UI-only with no backend paymentMethod field; /subscription exposes no keyId so no renew/upgrade intent is fabricated
- [Phase 21]: REQ-BE-05 closed as superseded: webhook → outbox → worker is the sole key issuer, locked by a filesystem regression guard
- [Phase 21]: Pending payment resume keeps only the non-secret order id, clears it on every terminal status and ends at a 100-poll timeout without fake success
- [Phase 21]: Client mirrors the server grace-aware hasKey flag; no local entitlement math, no bottom nav and no deep-link confirmation path
- [Phase 22-01]: D-01/D-04/D-05/D-06/D-08 confirmed 'proceed-locked' at the blocking decision gate before any code; kill switch always-on/read-only, no native VPN code, honest device add via subscription-link + paid upgrade (single issuer), deferred-delete undo with no fake restore, FCM deferred. No implementation file written by the gate.
- [Phase 22-devices-settings-polish-5-days]: Auto-connect is a caller only: it invokes the existing connect(tab, auto: true) through an injectable seam, adds no second reconnect path and changes no FSM, native VPN, kill-switch or D-15 network-change code.
- [Phase 22-devices-settings-polish-5-days]: The launch gate is authenticated state plus an active key from userSubscriptionProvider plus the persisted preference; a biometric lockout sets auth unauthenticated, so the gate covers the existing resume gate (real-device timing stays manual).
- [Phase 22-devices-settings-polish-5-days]: Drift v2 migration creates only the settings table, preserves existing rows, and rebuilds generated bindings with build_runner.
- [Phase 22-devices-settings-polish-5-days]: Reset Demo clears the biometric-scoped secure-storage namespace in addition to TokenStore.clearAll and SecureStorage.clearAll; it stays purely local with an injected /auth navigation callback for a later profile UI row.
- [Phase 22-devices-settings-polish-5-days]: 22-03: identity and referral stay server-authoritative on the own-user row; NULL legacy codes are ensured via ensureReferralCode(claims.userId) and stored 3SET- codes are returned verbatim — T-22-14: no other user's code, no invented email, no client-side prefix duplication
- [Phase 22-devices-settings-polish-5-days]: 22-03: kill switch remains a read-only always-on status row and the network chip a pure observer; no toggle, fake switch, tap toast or native/FSM change — D-01/D-02/D-04/D-07 locked decisions; cache invalidation stays with the existing networkPingInvalidationProvider listener
- [Phase 22]: 22-04: D-09 blocking-human package gate approved by user — flutter_local_notifications stable 23.0.4 (dexterx.dev, github.com/MaikuB/flutter_local_notifications, SDK ^3.12.0/Flutter >=3.44.0) and direct timezone ^0.11.x verified before install; no beta or substitute.
- [Phase 22]: 22-04: REQ-NOTIF-01 ships local T-7/T-3/T-1 reminders from server expiresAt with absolute TZDateTime instants, past skip, stable-id cancel-before-reschedule and navigation-only 'shop' payload; FCM (REQ-NOTIF-02) remains deferred by D-08 with no fake token route.
- [Phase 22]: 22-04: timezone 0.11.2 moved initializeTimeZones() to package:timezone/data/latest.dart; imported the bundled data library (Rule 1 auto-fix) and verified FLN 23.x named-argument signatures against installed 23.0.4 source.
- [Phase 22-devices-settings-polish-5-days]: 22-05: removed the 0.8-1.3 text-scale clamp via AppTextScalePolicy so 200% platform text renders at 200% — Accessibility must honor real system text settings; a forced MediaQuery test proves the resolved scale.
- [Phase 22-devices-settings-polish-5-days]: 22-05: raised AppTheme.dim to 0xFF829486 (5.42:1/5.00:1 on dark cards) and added computed WCAG AA assertions — Contrast rises with luminance on dark surfaces; the old token measured 4.24:1/3.92:1 and failed AA.
- [Phase 22-devices-settings-polish-5-days]: 22-05: labelled icon-only header actions and excluded confetti/ring painters from semantics while keeping status labels announced — Screen-reader legibility without fake affordances; no token, link or provider text in labels.
- [Phase 23]: Phase 23-01: D-01/D-02/D-03 confirmed 'proceed-locked' at the blocking decision checkpoint before any code — IPv4-only DNS 1.1.1.1/1.0.0.1 (not 1.0.1.1), backend sole config source, real generate_204 302->http probe, disconnect to idle with fixed RU toast and real Повторить callback, no auto-reconnect, always-on kill switch; no implementation file written by the gate
- [Phase 23]: 23-03: battery permission is additive only — one stable-code channel method and a claim-before-await single-shot Dart guard; no tunnel/FSM/kill-switch or iOS background-mode change
- [Phase 23]: 23-03: privacy link opens CONTEXT-locked https://3set.online/privacy via an injectable url_launcher seam with fixed Russian failure copy; tests never open a browser
- [Phase 23]: 23-03: GPL-3.0 notice is source-only with a placeholder source-offer host; legal sign-off, page publication, store forms and device UAT remain BLOCKED
- [Phase 23-hardening-release-7-days]: 23-05: All release artifacts are source-only templates with CI secret names only; no gem install, build, upload, tag or push was performed and every external acceptance stays BLOCKED
- [Phase 23-hardening-release-7-days]: 23-05: fastlane pinned to exact stable 2.242.0 (RubyGems prerelease=false, Ruby >=3.2); pin is proposed and owner legitimacy review is still required before any install
- [Phase 23-hardening-release-7-days]: 23-05: Android release still debug-signed, so the workflow fails via preflight instead of modifying build.gradle.kts; release signing is an owner-side prerequisite
- [Phase 23-hardening-release-7-days]: 23-05: iOS workflow hard-gates on IOS_ENTITLEMENT_APPROVED for Phase 20 D-07; no entitlement workaround, fake build or UIBackgroundModes added
- [Phase 23]: 23-06: owner approved release 2.0.0 (pubspec 2.0.0+1, package.json 2.0.0) with a LOCAL-ONLY tag mobile/v2.0.0 and no push — Blocking Task 1 decision gate resolved by owner before any file or tag change; branch is ahead of origin and push authorization was absent, so only a local tag was created.
- [Phase 23]: 23-02: real generate_204 probe only; 302 to http:// is the sole portal signal, all other outcomes fail open (D-02/D-03 locked)
- [Phase 23]: 23-02: portal reaction cancels D-15 debounce then awaits real disconnect to idle with one locked RU toast and real retry callback; no auto-reconnect, kill switch always-on
- [Phase 23]: 23-02: disconnect gains notifyKillSwitch=false so the captive path emits exactly one toast; other callers unchanged
- [Phase 23]: 23-02: ARTEMIDA wire codes matched by exact string equality, fail closed to config_invalid; retryAfterSec consumed as number clamped to 60s, no provider text/token/link echoed
- [Phase 23]: 23-02: body error checked before HTTP status so a 200 failure envelope never becomes false tunnel-up; product RU copy for payment/conflict/rate-limit remains flagged assumption A4
- [Phase 23]: Blocking-human package gate resolved by the owner as stay-no-op: no crash SDK install, no invented DSN; two whitelisted events only from real guarded tunnel-up and provisioned-payment transitions — Phase 22 D-08 confirms no Firebase project and research confirms no Sentry DSN. Owner explicitly chose Path A at the blocking-human checkpoint; no package legitimacy was auto-approved. Any future SDK install needs a separate blocking-human checkpoint; real dashboard delivery of NFR-07 stays BLOCKED.

## Performance Metrics

| Plan | Duration | Tasks | Files |
|------|----------|-------|-------|
| Phase 18 P01a | 7200 | 1 tasks | 15 files |
| Phase 18 P01b | 25 | 1 tasks | 6 files |
| Phase 18 P01c | 150 | 1 tasks | 3 files |
| Phase 18 P01d | 300 | 1 tasks | 3 files |
| Phase 18 P02 | 400 | 3 tasks | 12 files |
| Phase 18 P01e | 7200 | 1 tasks | 1 files |
| Phase 18 P03 | 7200 | 1 tasks | 13 files |
| Phase 19-server-pools-auto-ping-7-days P01 | 6min | 3 tasks | 6 files |
| Phase 19-server-pools-auto-ping-7-days P02 | 11min | 1 tasks | 11 files |
| Phase 19-server-pools-auto-ping-7-days P03 | 9 min | 3 tasks | 10 files |
| Phase 19 P04 | 10 min | 3 tasks | 10 files |
| Phase 19-server-pools-auto-ping-7-days P05 | 8 min | 3 tasks | 17 files |
| Phase 19-server-pools-auto-ping-7-days P06 | 11 min | 3 tasks | 8 files |
| Phase 19 P07 | 28 min | 3 tasks | 9 files |
| Phase 19-server-pools-auto-ping-7-days P08 | 8 min | 3 tasks | 5 files |
| Phase 20 P01 | 4 min | 3 tasks | 5 files |
| Phase 20 P02 | 10 min | 3 tasks | 7 files |
| Phase 20 P03 | 8 min | 3 tasks | 6 files |
| Phase 20 P04 | 8 min | 3 tasks | 4 files |
| Phase 20 P05 | 13 min | 2 tasks | 10 files |
| Phase 20 P06 | 17min | 3 tasks | 5 files |
| Phase 20 P07 | 12 min | 2 tasks | 6 files |
| Phase 21-subscription-purchase-7-days P01 | 5h 56m | 3 tasks | 12 files |
| Phase 21-subscription-purchase-7-days P02 | 6 min | 2 tasks | 7 files |
| Phase 21-subscription-purchase-7-days P03 | 3 min | 2 tasks | 4 files |
| Phase 21-subscription-purchase-7-days P04 | 60 min | 3 tasks | 15 files |
| Phase 21-subscription-purchase-7-days P05 | 9 min | 3 tasks | 6 files |
| Phase 21-subscription-purchase-7-days P06 | 9min | 3 tasks | 9 files |
| Phase 22-devices-settings-polish-5-days P01 | 43 min | 3 tasks | 20 files |
| Phase 22-devices-settings-polish-5-days P02 | 12 min | 2 tasks | 8 files |
| Phase 22-devices-settings-polish-5-days P03 | 9 min 47s | 2 tasks | 13 files |
| Phase 22-devices-settings-polish-5-days P22-04 | 13min | 3 tasks | 9 files |
| Phase 22-devices-settings-polish-5-days P05 | 11 min | 2 tasks | 7 files |
| Phase 23-hardening-release-7-days P01 | 10 min | 2 tasks | 4 files |
| Phase 23 P03 | 6 min | 3 tasks | 7 files |
| Phase 23-hardening-release-7-days P05 | 11 min | 3 tasks | 13 files |
| Phase 23-hardening-release-7-days P06 | 1min | 3 tasks | 3 files |
| Phase 23-hardening-release-7-days P02 | 27h wall (approx 3h active) | 2 tasks | 12 files |
| Phase 23 P04 | 16 min 56 s | 3 tasks | 4 files |

## Session

**Last session:** 2026-11-30T23:10:00.000Z
**Stopped at:** Completed quick task 261130-pd1 (partner proxy domains)
**Resume file:** None
