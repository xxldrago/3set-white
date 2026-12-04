---
schema_version: 1
open_count: 15
waived_count: 22
fixed_count: 11
total_count: 48
last_updated: 2026-12-04T02:28:14.184Z
---

# Broken Windows Ledger

> Cross-phase defect register. With `workflow.windows_enforce` enabled, `/gsd-ship` blocks while `open_count > 0`.
> Waive with `gsd-tools windows waive <id> "<reason>"` (reason required).
> Mark fixed with `gsd-tools windows fixed <id>`.

| id | phase | kind | file | line | description | status | reason | recorded_at | resolved_at |
|----|-------|------|------|------|-------------|--------|--------|-------------|-------------|
| 1 | 02 | unmet-truth | docs/artemida-v1-contract.md |  | CAB-03/CAB-04 response shapes (GET /keys/{id}, /subscription-links, /devices) not observed: probe account had 0 keys; marked UNKNOWN (no key available) | open |  | 2026-10-02T00:48:31.110Z |  |
| 2 | 02 | unrun-verify | tests/integration/auth-flow.test.ts |  | Integration suite not run locally: no Postgres configured (vitest env uses a dummy DATABASE_URL); pre-existing, unrelated to 02-02 | open |  | 2026-10-02T01:00:19.726Z |  |
| 3 | 02 | deviation | lib/bot.ts |  | Bot tariff keyboard clamps devices to 2-10 (provider minDevices=2 / A7), not the plan's 1-10; devices=1 is rejected by ARTEMIDA | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-10-02T01:22:36.110Z | 2026-12-04T02:17:15.092Z |
| 4 | 02 | deviation | lib/keys-service.ts |  | Provider conflict (409) on POST /trial is terminal: claim kept + already_used returned (RESEARCH Q3), not rolled back as a transient failure | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-10-02T01:22:36.187Z | 2026-12-04T02:17:16.033Z |
| 5 | 02 | deviation | vitest.config.ts |  | DATABASE_URL now defers to process.env when present so the DB-backed trial-claim/rollback vectors run against local Postgres; dummy fallback retained for env-less runs | waived | Deliberate, shipped configuration: vitest.config.ts defers DATABASE_URL to process.env so the DB-backed trial-claim/rollback vectors can run against a local Postgres, while the dummy fallback stays for env-less runs. No further work is pending. | 2026-10-02T01:22:42.464Z | 2026-12-04T02:19:09.618Z |
| 6 | 02 | unrun-verify | tests/integration/auth-flow.test.ts |  | Full 'npx vitest run' parallel suite: auth-flow replay test flaked (200 vs 401) due to cross-file replay_cache cleanup; passes in isolation; pre-existing test isolation fragility, unrelated to 02-04 | open |  | 2026-10-02T01:32:49.958Z |  |
| 7 | 02 | deviation | lib/keys-service.ts |  | statusLabel() lives in lib/keys-service.ts as the single shared switch (five literal t('status.…') calls) used by both SubscriptionCard and the bot, instead of the switch living inside components/SubscriptionCard.tsx as the plan text specified | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-10-02T01:32:54.083Z | 2026-12-04T02:17:17.232Z |
| 8 | 02 | deviation | components/CopyButton.tsx |  | Key-detail copy control required a new client island components/CopyButton.tsx (not in 02-05 files_modified): the page is an async RSC and clipboard access is browser-only, so no listed file could host it without violating the RSC/'use client' contract | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-10-02T01:41:34.059Z | 2026-12-04T02:17:18.160Z |
| 9 | 03 | unrun-verify | scripts/artemida-probe.mjs |  | 03-01 Task 1 live paid create/upgrade probe not run: ARTEMIDA account balance 0 RUB — create/upgrade shapes remain UNKNOWN pending owner funding + approval | open |  | 2026-10-02T22:11:07.866Z |  |
| 10 | 4 | stub | lib/worker.ts | 365 | REMIND_EXPIRY dispatcher not wired until 04-08; rows stay pending | fixed |  | 2026-10-03T11:48:47.550Z | 2026-12-04T02:15:21.821Z |
| 11 | 04 | deviation | app/page.tsx |  | Rule 2 auto-fix: home unread read wrapped in try/catch defaulting to 0 so support read failure never breaks the home page (04-05 Task 3) | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-10-03T12:25:37.857Z | 2026-12-04T02:17:19.282Z |
| 12 | 05 | stub | app/admin/page.tsx |  | Overview metric cards render the intentional em-dash baseline; plan 05-07 fills DB/ARTEMIDA stats | fixed |  | 2026-10-03T22:14:55.389Z | 2026-12-04T02:15:22.755Z |
| 13 | 05 | stub | app/admin/page.tsx |  | Group try/catch degradation scaffolding wraps no data read yet; plan 05-07 wires the reads | fixed |  | 2026-10-03T22:14:55.456Z | 2026-12-04T02:15:23.690Z |
| 14 | 19 | unrun-verify | mobile/native/libbox_shim/build.sh |  | Native .so/.xcframework build and on-device URLTest not runnable in this env (Android JDK/SDK absent; iOS CI-built); silent Socket.connect fallback ships in 19-03 | fixed |  | 2026-11-27T03:44:45.644Z | 2026-12-04T02:15:24.627Z |
| 15 | 19 | deviation | mobile/lib/core/ping/ping_repository.dart |  | PingCacheLookup.fresh made async so the Drift PingCacheDao can implement the fresh-cache seam (SQLite reads are Future-based); 19-03 fake cache updated | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-27T04:11:52.727Z | 2026-12-04T02:17:20.218Z |
| 16 | 19 | deviation | mobile/lib/features/servers/providers.dart |  | REQ-POOL-04 load bar deferred (D-04); RTT-only ranking, no load field parsed or emitted | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-27T04:40:05.199Z | 2026-12-04T02:17:21.144Z |
| 17 | 19 | deviation | mobile/lib/features/home/providers.dart |  | bottomNavIndexProvider legacy shim kept until 19-07 removes bottom navigation | fixed |  | 2026-11-27T04:40:05.268Z | 2026-12-04T02:15:25.547Z |
| 18 | 19 | stub | mobile/lib/features/servers/server_pool_screen.dart |  | Shop/profile/logic actions are intentional stubs pending phase 21 (shop route added in 19-08) | fixed |  | 2026-11-27T05:12:11.520Z | 2026-12-04T02:15:26.485Z |
| 19 | 19 | stub | mobile/lib/features/servers/widgets/connect_panel.dart |  | IP/timer/traffic show dashes with phase-20 note; VPN core/FSM is phase 20 | fixed |  | 2026-11-27T05:12:11.595Z | 2026-11-27T11:12:38.097Z |
| 20 | 19 | deviation | mobile/lib/features/servers/server_pool_screen.dart |  | Rule 1: fixed nested-flex overlap that collapsed pool list; reordered offline banner; guarded refresh against phantom selection | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-27T05:12:11.662Z | 2026-12-04T02:17:22.069Z |
| 21 | 19-server-pools-auto-ping-7-days | stub | mobile/lib/features/shop/shop_screen.dart |  | Shop stub Купить shows phase-21 SnackBar only; no purchase (D-15/D-19), real shop ships in phase 21 | fixed |  | 2026-11-27T05:23:34.584Z | 2026-12-04T02:15:27.403Z |
| 22 | 20 | unrun-verify | app/api/mobile/config/route.ts |  | Live ARTEMIDA links[] shape re-verification on a paid key remains [ASSUMED] inherited from phase 19; manual-only, not exercised in 20-01 | fixed |  | 2026-11-27T07:23:47.502Z | 2026-12-04T02:15:28.318Z |
| 23 | 20 | deviation | lib/bot.ts |  | Global npx tsc --noEmit red on unrelated actively-edited parallel-work files; 20-01 slice proven by scoped tsc + 23 passing tests | fixed |  | 2026-11-27T07:23:47.569Z | 2026-12-04T02:19:10.549Z |
| 24 | 20 | unrun-verify | mobile/native/libbox_shim/main.go |  | Real OS TUN fd path, per-ABI .so/.dylib artifacts and on-device traffic counters unverified here (no Android JDK/SDK; non-TUN fd aborts with SIGABRT) | open |  | 2026-11-27T09:08:03.055Z |  |
| 25 | 20 | deviation | mobile/native/libbox_shim/main.go |  | Rule 2: stop existing no-TUN service before libbox_start_with_tun so the fd-carrying platform is used | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-27T09:08:03.135Z | 2026-12-04T02:17:23.011Z |
| 26 | 20 | deviation | mobile/native/libbox_shim/main.go |  | Rule 3: added Go-side cString seam checkConfigErrorText because cgo cannot be imported from _test.go | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-27T09:08:03.217Z | 2026-12-04T02:17:23.945Z |
| 27 | 20 | unrun-verify | mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt |  | Android native build + on-device tunnel/notification/revoke/kill-switch UAT not run here: no JDK17/Android SDK/NDK; CI artifacts required | open |  | 2026-11-27T09:26:33.524Z |  |
| 28 | 20 | unrun-verify |  |  | 20-04 iOS tunnel build/sign/OnDemand device UAT not run — compile-only per D-07; blocked on Apple packet-tunnel-provider entitlement approval and private-KVC fd risk | open |  | 2026-11-27T09:50:47.866Z |  |
| 29 | 20 | deviation |  |  | 20-04 bare flutter analyze exits 1 on 1622 pre-existing lint infos/warnings (0 errors); verification used --no-fatal-infos --no-fatal-warnings (exit 0). Pre-existing lint debt out of scope. | waived | Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0. | 2026-11-27T09:50:47.941Z | 2026-12-04T02:17:30.560Z |
| 30 | 20 | unrun-verify | mobile/lib/core/vpn/connection_notifier.dart |  | 20-05 real on-device cancel/revoke stop-before-idle UAT not run — external Android JDK/SDK blocker; proven by fake-bridge completer tests only | open |  | 2026-11-27T10:05:51.478Z |  |
| 31 | 20 | deviation |  |  | 20-05 bare flutter analyze exits 1 on 1623 pre-existing lint infos/warnings (0 errors); verification used --no-fatal-infos --no-fatal-warnings (exit 0). Pre-existing lint debt out of scope. | waived | Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0. | 2026-11-27T10:05:51.554Z | 2026-12-04T02:17:32.445Z |
| 32 | 20 | lint-warning | mobile/lib/main.dart |  | Pre-existing bare flutter analyze exits 1 on ~1624 info/warning lints in unrelated files; 20-06 verification used --no-fatal-infos --no-fatal-warnings with no findings in changed files. | waived | Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0. | 2026-11-27T10:55:53.724Z | 2026-12-04T02:17:33.642Z |
| 33 | 20 | unrun-verify | mobile/lib/core/vpn/connected_stats.dart |  | 20-07 real IP-through-tunnel (api.ipify.org) and live libbox traffic counters on an Android device not run — external JDK/SDK/NDK blocker; proven with injectable-seam tests only | open |  | 2026-11-27T11:12:37.904Z |  |
| 34 | 20 | deviation | mobile/test/widget/features/servers/server_pool_screen_test.dart |  | 20-07 Rule 3: pre-existing screen test updated with FakeConnectionNotifier because the plan removed the asserted phase-20 stub copy; file was not in files_modified | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-27T11:12:37.969Z | 2026-12-04T02:17:24.876Z |
| 35 | 20 | lint-warning |  |  | 20-07 bare flutter analyze exits 1 on ~1632 pre-existing info/warning lints (0 errors); used --no-fatal-infos --no-fatal-warnings with exit 0, no unrelated files touched | waived | Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0. | 2026-11-27T11:12:46.608Z | 2026-12-04T02:17:34.587Z |
| 36 | 21 | lint-warning | mobile/pubspec.yaml |  | flutter analyze exits 1 on pre-existing 1690 info/warning lint baseline; 21-01 Dart files have zero errors/warnings | waived | Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0. | 2026-11-28T03:08:21.528Z | 2026-12-04T02:17:35.499Z |
| 37 | 22 | deviation | app/api/mobile/payments/create/route.ts |  | 22-01 Rule 2: paid upgrade intent posts no client keyId, so /payments/create now derives the active owned key from the JWT via isKeyConnectable; createOrder remains the sole issuer | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-28T09:51:19.457Z | 2026-12-04T02:17:25.802Z |
| 38 | 22 | deviation | mobile/lib/core/settings/reset_demo.dart |  | Reset Demo clears the biometric-scoped secure-storage namespace in addition to TokenStore.clearAll and SecureStorage.clearAll so no biometric prompt can resurrect a session (Rule 2 correction) | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-28T10:09:23.030Z | 2026-12-04T02:17:27.745Z |
| 39 | 22 | deviation | mobile/lib/features/profile/profile_sheet.dart | 52 | Profile settings section needed SingleChildScrollView to avoid RenderFlex overflow (22-03 Rule 1) | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-28T10:23:11.950Z | 2026-12-04T02:17:28.680Z |
| 40 | 22 | deviation | mobile/test/widget/features/profile/reset_row_test.dart |  | Added reset-row widget test beyond the plan file list to prove zero-outbound acceptance (22-03 Rule 2) | waived | Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending. | 2026-11-28T10:23:12.015Z | 2026-12-04T02:17:29.615Z |
| 41 | 23 | stub | mobile/LICENSES/GPL-3.0-NOTICE | 37 | GPL source-offer endpoint host is an intentional placeholder (https://<SOURCE-OFFER-HOST>/source-offer); owner must confirm/publish the real host — legal/external blocker, no fake live URL | open |  | 2026-11-28T22:07:24.959Z |  |
| 42 | 23 | unmet-truth | .github/workflows/android.yml | 1 | Play Internal upload is a source-only template; BLOCKED on owner service-account JSON, upload keystore and release signing | open |  | 2026-11-28T22:17:21.202Z |  |
| 43 | 23 | unmet-truth | .github/workflows/ios.yml | 1 | TestFlight upload is a source-only template; BLOCKED on unapproved packet-tunnel entitlement (D-07) and App Store credentials | open |  | 2026-11-28T22:17:21.273Z |  |
| 44 | 23 | unmet-truth | mobile/fastlane/metadata/android/data_safety.md | 1 | Data-safety draft awaiting owner/legal sign-off and Play Console form completion; no store approval asserted | open |  | 2026-11-28T22:17:21.341Z |  |
| 45 | 23 | unmet-truth | mobile/ios/Runner/PrivacyInfo.xcprivacy | 3 | Privacy manifest draft awaiting owner verification of the final App Store privacy nutrition label | open |  | 2026-11-28T22:17:21.409Z |  |
| 46 | 23 | unmet-truth | mobile/pubspec.yaml |  | 23-06: local tag mobile/v2.0.0 created, but branch/tag push is BLOCKED on owner authorization (branch ahead of origin by 6; origin untouched) | fixed |  | 2026-11-28T22:24:16.724Z | 2026-12-04T02:15:29.259Z |
| 47 | 23 | unmet-truth | .planning/phases/23-hardening-release-7-days/23-TESTERS-CHECKLIST.md |  | 23-06: five tester slots (3 Android / 2 iOS) intentionally unfilled; recruitment, distribution and feedback BLOCKED on owner access; no results fabricated | open |  | 2026-11-28T22:24:16.791Z |  |
| 48 | 23 | deviation | mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt | 280 | 23-REVIEW WR-06: plan 23-03 added an additive battery-exemption method to the VPN channel outside the phase's "iOS DNS fallback only" native scope. Tunnel/FSM/kill-switch untouched; not owner-approved. Play policy acceptance and real-device NFR-04 UAT remain BLOCKED; no simulation or sign-off claimed. Documented in 23-03-SUMMARY.md post-review note. | waived | Owner confirmed on 2026-12-04 that the additive battery-exemption request on the existing com.u3set.mobile/vpn channel (requestIgnoreBatteryOptimizations, stable granted/requested/unavailable codes, single-shot Dart guard) is intentional and accepted. Tunnel, FSM and the always-on kill switch are unchanged, so the deviation is accepted rather than reverted. Real-device NFR-04 drain UAT stays a separate human gate. | 2026-11-30T12:35:00.000Z | 2026-12-04T02:28:14.184Z |

````json
[
  {
    "id": 1,
    "kind": "unmet-truth",
    "phase": "02",
    "file": "docs/artemida-v1-contract.md",
    "line": null,
    "description": "CAB-03/CAB-04 response shapes (GET /keys/{id}, /subscription-links, /devices) not observed: probe account had 0 keys; marked UNKNOWN (no key available)",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-10-02T00:48:31.110Z",
    "resolved_at": null
  },
  {
    "id": 2,
    "kind": "unrun-verify",
    "phase": "02",
    "file": "tests/integration/auth-flow.test.ts",
    "line": null,
    "description": "Integration suite not run locally: no Postgres configured (vitest env uses a dummy DATABASE_URL); pre-existing, unrelated to 02-02",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-10-02T01:00:19.726Z",
    "resolved_at": null
  },
  {
    "id": 3,
    "kind": "deviation",
    "phase": "02",
    "file": "lib/bot.ts",
    "line": null,
    "description": "Bot tariff keyboard clamps devices to 2-10 (provider minDevices=2 / A7), not the plan's 1-10; devices=1 is rejected by ARTEMIDA",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-10-02T01:22:36.110Z",
    "resolved_at": "2026-12-04T02:17:15.092Z"
  },
  {
    "id": 4,
    "kind": "deviation",
    "phase": "02",
    "file": "lib/keys-service.ts",
    "line": null,
    "description": "Provider conflict (409) on POST /trial is terminal: claim kept + already_used returned (RESEARCH Q3), not rolled back as a transient failure",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-10-02T01:22:36.187Z",
    "resolved_at": "2026-12-04T02:17:16.033Z"
  },
  {
    "id": 5,
    "kind": "deviation",
    "phase": "02",
    "file": "vitest.config.ts",
    "line": null,
    "description": "DATABASE_URL now defers to process.env when present so the DB-backed trial-claim/rollback vectors run against local Postgres; dummy fallback retained for env-less runs",
    "status": "waived",
    "reason": "Deliberate, shipped configuration: vitest.config.ts defers DATABASE_URL to process.env so the DB-backed trial-claim/rollback vectors can run against a local Postgres, while the dummy fallback stays for env-less runs. No further work is pending.",
    "recorded_at": "2026-10-02T01:22:42.464Z",
    "resolved_at": "2026-12-04T02:19:09.618Z"
  },
  {
    "id": 6,
    "kind": "unrun-verify",
    "phase": "02",
    "file": "tests/integration/auth-flow.test.ts",
    "line": null,
    "description": "Full 'npx vitest run' parallel suite: auth-flow replay test flaked (200 vs 401) due to cross-file replay_cache cleanup; passes in isolation; pre-existing test isolation fragility, unrelated to 02-04",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-10-02T01:32:49.958Z",
    "resolved_at": null
  },
  {
    "id": 7,
    "kind": "deviation",
    "phase": "02",
    "file": "lib/keys-service.ts",
    "line": null,
    "description": "statusLabel() lives in lib/keys-service.ts as the single shared switch (five literal t('status.…') calls) used by both SubscriptionCard and the bot, instead of the switch living inside components/SubscriptionCard.tsx as the plan text specified",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-10-02T01:32:54.083Z",
    "resolved_at": "2026-12-04T02:17:17.232Z"
  },
  {
    "id": 8,
    "kind": "deviation",
    "phase": "02",
    "file": "components/CopyButton.tsx",
    "line": null,
    "description": "Key-detail copy control required a new client island components/CopyButton.tsx (not in 02-05 files_modified): the page is an async RSC and clipboard access is browser-only, so no listed file could host it without violating the RSC/'use client' contract",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-10-02T01:41:34.059Z",
    "resolved_at": "2026-12-04T02:17:18.160Z"
  },
  {
    "id": 9,
    "kind": "unrun-verify",
    "phase": "03",
    "file": "scripts/artemida-probe.mjs",
    "line": null,
    "description": "03-01 Task 1 live paid create/upgrade probe not run: ARTEMIDA account balance 0 RUB — create/upgrade shapes remain UNKNOWN pending owner funding + approval",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-10-02T22:11:07.866Z",
    "resolved_at": null
  },
  {
    "id": 10,
    "kind": "stub",
    "phase": "4",
    "file": "lib/worker.ts",
    "line": 365,
    "description": "REMIND_EXPIRY dispatcher not wired until 04-08; rows stay pending",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-10-03T11:48:47.550Z",
    "resolved_at": "2026-12-04T02:15:21.821Z"
  },
  {
    "id": 11,
    "kind": "deviation",
    "phase": "04",
    "file": "app/page.tsx",
    "line": null,
    "description": "Rule 2 auto-fix: home unread read wrapped in try/catch defaulting to 0 so support read failure never breaks the home page (04-05 Task 3)",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-10-03T12:25:37.857Z",
    "resolved_at": "2026-12-04T02:17:19.282Z"
  },
  {
    "id": 12,
    "kind": "stub",
    "phase": "05",
    "file": "app/admin/page.tsx",
    "line": null,
    "description": "Overview metric cards render the intentional em-dash baseline; plan 05-07 fills DB/ARTEMIDA stats",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-10-03T22:14:55.389Z",
    "resolved_at": "2026-12-04T02:15:22.755Z"
  },
  {
    "id": 13,
    "kind": "stub",
    "phase": "05",
    "file": "app/admin/page.tsx",
    "line": null,
    "description": "Group try/catch degradation scaffolding wraps no data read yet; plan 05-07 wires the reads",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-10-03T22:14:55.456Z",
    "resolved_at": "2026-12-04T02:15:23.690Z"
  },
  {
    "id": 14,
    "kind": "unrun-verify",
    "phase": "19",
    "file": "mobile/native/libbox_shim/build.sh",
    "line": null,
    "description": "Native .so/.xcframework build and on-device URLTest not runnable in this env (Android JDK/SDK absent; iOS CI-built); silent Socket.connect fallback ships in 19-03",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T03:44:45.644Z",
    "resolved_at": "2026-12-04T02:15:24.627Z"
  },
  {
    "id": 15,
    "kind": "deviation",
    "phase": "19",
    "file": "mobile/lib/core/ping/ping_repository.dart",
    "line": null,
    "description": "PingCacheLookup.fresh made async so the Drift PingCacheDao can implement the fresh-cache seam (SQLite reads are Future-based); 19-03 fake cache updated",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-27T04:11:52.727Z",
    "resolved_at": "2026-12-04T02:17:20.218Z"
  },
  {
    "id": 16,
    "kind": "deviation",
    "phase": "19",
    "file": "mobile/lib/features/servers/providers.dart",
    "line": null,
    "description": "REQ-POOL-04 load bar deferred (D-04); RTT-only ranking, no load field parsed or emitted",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-27T04:40:05.199Z",
    "resolved_at": "2026-12-04T02:17:21.144Z"
  },
  {
    "id": 17,
    "kind": "deviation",
    "phase": "19",
    "file": "mobile/lib/features/home/providers.dart",
    "line": null,
    "description": "bottomNavIndexProvider legacy shim kept until 19-07 removes bottom navigation",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T04:40:05.268Z",
    "resolved_at": "2026-12-04T02:15:25.547Z"
  },
  {
    "id": 18,
    "kind": "stub",
    "phase": "19",
    "file": "mobile/lib/features/servers/server_pool_screen.dart",
    "line": null,
    "description": "Shop/profile/logic actions are intentional stubs pending phase 21 (shop route added in 19-08)",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T05:12:11.520Z",
    "resolved_at": "2026-12-04T02:15:26.485Z"
  },
  {
    "id": 19,
    "kind": "stub",
    "phase": "19",
    "file": "mobile/lib/features/servers/widgets/connect_panel.dart",
    "line": null,
    "description": "IP/timer/traffic show dashes with phase-20 note; VPN core/FSM is phase 20",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T05:12:11.595Z",
    "resolved_at": "2026-11-27T11:12:38.097Z"
  },
  {
    "id": 20,
    "kind": "deviation",
    "phase": "19",
    "file": "mobile/lib/features/servers/server_pool_screen.dart",
    "line": null,
    "description": "Rule 1: fixed nested-flex overlap that collapsed pool list; reordered offline banner; guarded refresh against phantom selection",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-27T05:12:11.662Z",
    "resolved_at": "2026-12-04T02:17:22.069Z"
  },
  {
    "id": 21,
    "kind": "stub",
    "phase": "19-server-pools-auto-ping-7-days",
    "file": "mobile/lib/features/shop/shop_screen.dart",
    "line": null,
    "description": "Shop stub Купить shows phase-21 SnackBar only; no purchase (D-15/D-19), real shop ships in phase 21",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T05:23:34.584Z",
    "resolved_at": "2026-12-04T02:15:27.403Z"
  },
  {
    "id": 22,
    "kind": "unrun-verify",
    "phase": "20",
    "file": "app/api/mobile/config/route.ts",
    "line": null,
    "description": "Live ARTEMIDA links[] shape re-verification on a paid key remains [ASSUMED] inherited from phase 19; manual-only, not exercised in 20-01",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T07:23:47.502Z",
    "resolved_at": "2026-12-04T02:15:28.318Z"
  },
  {
    "id": 23,
    "kind": "deviation",
    "phase": "20",
    "file": "lib/bot.ts",
    "line": null,
    "description": "Global npx tsc --noEmit red on unrelated actively-edited parallel-work files; 20-01 slice proven by scoped tsc + 23 passing tests",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-27T07:23:47.569Z",
    "resolved_at": "2026-12-04T02:19:10.549Z"
  },
  {
    "id": 24,
    "kind": "unrun-verify",
    "phase": "20",
    "file": "mobile/native/libbox_shim/main.go",
    "line": null,
    "description": "Real OS TUN fd path, per-ABI .so/.dylib artifacts and on-device traffic counters unverified here (no Android JDK/SDK; non-TUN fd aborts with SIGABRT)",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-27T09:08:03.055Z",
    "resolved_at": null
  },
  {
    "id": 25,
    "kind": "deviation",
    "phase": "20",
    "file": "mobile/native/libbox_shim/main.go",
    "line": null,
    "description": "Rule 2: stop existing no-TUN service before libbox_start_with_tun so the fd-carrying platform is used",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-27T09:08:03.135Z",
    "resolved_at": "2026-12-04T02:17:23.011Z"
  },
  {
    "id": 26,
    "kind": "deviation",
    "phase": "20",
    "file": "mobile/native/libbox_shim/main.go",
    "line": null,
    "description": "Rule 3: added Go-side cString seam checkConfigErrorText because cgo cannot be imported from _test.go",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-27T09:08:03.217Z",
    "resolved_at": "2026-12-04T02:17:23.945Z"
  },
  {
    "id": 27,
    "kind": "unrun-verify",
    "phase": "20",
    "file": "mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt",
    "line": null,
    "description": "Android native build + on-device tunnel/notification/revoke/kill-switch UAT not run here: no JDK17/Android SDK/NDK; CI artifacts required",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-27T09:26:33.524Z",
    "resolved_at": null
  },
  {
    "id": 28,
    "kind": "unrun-verify",
    "phase": "20",
    "file": "",
    "line": null,
    "description": "20-04 iOS tunnel build/sign/OnDemand device UAT not run — compile-only per D-07; blocked on Apple packet-tunnel-provider entitlement approval and private-KVC fd risk",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-27T09:50:47.866Z",
    "resolved_at": null
  },
  {
    "id": 29,
    "kind": "deviation",
    "phase": "20",
    "file": "",
    "line": null,
    "description": "20-04 bare flutter analyze exits 1 on 1622 pre-existing lint infos/warnings (0 errors); verification used --no-fatal-infos --no-fatal-warnings (exit 0). Pre-existing lint debt out of scope.",
    "status": "waived",
    "reason": "Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0.",
    "recorded_at": "2026-11-27T09:50:47.941Z",
    "resolved_at": "2026-12-04T02:17:30.560Z"
  },
  {
    "id": 30,
    "kind": "unrun-verify",
    "phase": "20",
    "file": "mobile/lib/core/vpn/connection_notifier.dart",
    "line": null,
    "description": "20-05 real on-device cancel/revoke stop-before-idle UAT not run — external Android JDK/SDK blocker; proven by fake-bridge completer tests only",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-27T10:05:51.478Z",
    "resolved_at": null
  },
  {
    "id": 31,
    "kind": "deviation",
    "phase": "20",
    "file": "",
    "line": null,
    "description": "20-05 bare flutter analyze exits 1 on 1623 pre-existing lint infos/warnings (0 errors); verification used --no-fatal-infos --no-fatal-warnings (exit 0). Pre-existing lint debt out of scope.",
    "status": "waived",
    "reason": "Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0.",
    "recorded_at": "2026-11-27T10:05:51.554Z",
    "resolved_at": "2026-12-04T02:17:32.445Z"
  },
  {
    "id": 32,
    "kind": "lint-warning",
    "phase": "20",
    "file": "mobile/lib/main.dart",
    "line": null,
    "description": "Pre-existing bare flutter analyze exits 1 on ~1624 info/warning lints in unrelated files; 20-06 verification used --no-fatal-infos --no-fatal-warnings with no findings in changed files.",
    "status": "waived",
    "reason": "Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0.",
    "recorded_at": "2026-11-27T10:55:53.724Z",
    "resolved_at": "2026-12-04T02:17:33.642Z"
  },
  {
    "id": 33,
    "kind": "unrun-verify",
    "phase": "20",
    "file": "mobile/lib/core/vpn/connected_stats.dart",
    "line": null,
    "description": "20-07 real IP-through-tunnel (api.ipify.org) and live libbox traffic counters on an Android device not run — external JDK/SDK/NDK blocker; proven with injectable-seam tests only",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-27T11:12:37.904Z",
    "resolved_at": null
  },
  {
    "id": 34,
    "kind": "deviation",
    "phase": "20",
    "file": "mobile/test/widget/features/servers/server_pool_screen_test.dart",
    "line": null,
    "description": "20-07 Rule 3: pre-existing screen test updated with FakeConnectionNotifier because the plan removed the asserted phase-20 stub copy; file was not in files_modified",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-27T11:12:37.969Z",
    "resolved_at": "2026-12-04T02:17:24.876Z"
  },
  {
    "id": 35,
    "kind": "lint-warning",
    "phase": "20",
    "file": "",
    "line": null,
    "description": "20-07 bare flutter analyze exits 1 on ~1632 pre-existing info/warning lints (0 errors); used --no-fatal-infos --no-fatal-warnings with exit 0, no unrelated files touched",
    "status": "waived",
    "reason": "Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0.",
    "recorded_at": "2026-11-27T11:12:46.608Z",
    "resolved_at": "2026-12-04T02:17:34.587Z"
  },
  {
    "id": 36,
    "kind": "lint-warning",
    "phase": "21",
    "file": "mobile/pubspec.yaml",
    "line": null,
    "description": "flutter analyze exits 1 on pre-existing 1690 info/warning lint baseline; 21-01 Dart files have zero errors/warnings",
    "status": "waived",
    "reason": "Deliberate CI baseline: mobile-ci.yml:4 runs --no-fatal-infos/--no-fatal-warnings on purpose; analyzer reports 0 errors, the pre-existing info/warning debt is tracked as separate lint cleanup outside v2.0.0.",
    "recorded_at": "2026-11-28T03:08:21.528Z",
    "resolved_at": "2026-12-04T02:17:35.499Z"
  },
  {
    "id": 37,
    "kind": "deviation",
    "phase": "22",
    "file": "app/api/mobile/payments/create/route.ts",
    "line": null,
    "description": "22-01 Rule 2: paid upgrade intent posts no client keyId, so /payments/create now derives the active owned key from the JWT via isKeyConnectable; createOrder remains the sole issuer",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-28T09:51:19.457Z",
    "resolved_at": "2026-12-04T02:17:25.802Z"
  },
  {
    "id": 38,
    "kind": "deviation",
    "phase": "22",
    "file": "mobile/lib/core/settings/reset_demo.dart",
    "line": null,
    "description": "Reset Demo clears the biometric-scoped secure-storage namespace in addition to TokenStore.clearAll and SecureStorage.clearAll so no biometric prompt can resurrect a session (Rule 2 correction)",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-28T10:09:23.030Z",
    "resolved_at": "2026-12-04T02:17:27.745Z"
  },
  {
    "id": 39,
    "kind": "deviation",
    "phase": "22",
    "file": "mobile/lib/features/profile/profile_sheet.dart",
    "line": 52,
    "description": "Profile settings section needed SingleChildScrollView to avoid RenderFlex overflow (22-03 Rule 1)",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-28T10:23:11.950Z",
    "resolved_at": "2026-12-04T02:17:28.680Z"
  },
  {
    "id": 40,
    "kind": "deviation",
    "phase": "22",
    "file": "mobile/test/widget/features/profile/reset_row_test.dart",
    "line": null,
    "description": "Added reset-row widget test beyond the plan file list to prove zero-outbound acceptance (22-03 Rule 2)",
    "status": "waived",
    "reason": "Deliberate, shipped deviation: the code landed exactly as documented in the phase summary; the plan text is stale and no further work is pending.",
    "recorded_at": "2026-11-28T10:23:12.015Z",
    "resolved_at": "2026-12-04T02:17:29.615Z"
  },
  {
    "id": 41,
    "kind": "stub",
    "phase": "23",
    "file": "mobile/LICENSES/GPL-3.0-NOTICE",
    "line": 37,
    "description": "GPL source-offer endpoint host is an intentional placeholder (https://<SOURCE-OFFER-HOST>/source-offer); owner must confirm/publish the real host — legal/external blocker, no fake live URL",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-28T22:07:24.959Z",
    "resolved_at": null
  },
  {
    "id": 42,
    "kind": "unmet-truth",
    "phase": "23",
    "file": ".github/workflows/android.yml",
    "line": 1,
    "description": "Play Internal upload is a source-only template; BLOCKED on owner service-account JSON, upload keystore and release signing",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-28T22:17:21.202Z",
    "resolved_at": null
  },
  {
    "id": 43,
    "kind": "unmet-truth",
    "phase": "23",
    "file": ".github/workflows/ios.yml",
    "line": 1,
    "description": "TestFlight upload is a source-only template; BLOCKED on unapproved packet-tunnel entitlement (D-07) and App Store credentials",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-28T22:17:21.273Z",
    "resolved_at": null
  },
  {
    "id": 44,
    "kind": "unmet-truth",
    "phase": "23",
    "file": "mobile/fastlane/metadata/android/data_safety.md",
    "line": 1,
    "description": "Data-safety draft awaiting owner/legal sign-off and Play Console form completion; no store approval asserted",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-28T22:17:21.341Z",
    "resolved_at": null
  },
  {
    "id": 45,
    "kind": "unmet-truth",
    "phase": "23",
    "file": "mobile/ios/Runner/PrivacyInfo.xcprivacy",
    "line": 3,
    "description": "Privacy manifest draft awaiting owner verification of the final App Store privacy nutrition label",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-28T22:17:21.409Z",
    "resolved_at": null
  },
  {
    "id": 46,
    "kind": "unmet-truth",
    "phase": "23",
    "file": "mobile/pubspec.yaml",
    "line": null,
    "description": "23-06: local tag mobile/v2.0.0 created, but branch/tag push is BLOCKED on owner authorization (branch ahead of origin by 6; origin untouched)",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-11-28T22:24:16.724Z",
    "resolved_at": "2026-12-04T02:15:29.259Z"
  },
  {
    "id": 47,
    "kind": "unmet-truth",
    "phase": "23",
    "file": ".planning/phases/23-hardening-release-7-days/23-TESTERS-CHECKLIST.md",
    "line": null,
    "description": "23-06: five tester slots (3 Android / 2 iOS) intentionally unfilled; recruitment, distribution and feedback BLOCKED on owner access; no results fabricated",
    "status": "open",
    "reason": "",
    "recorded_at": "2026-11-28T22:24:16.791Z",
    "resolved_at": null
  },
  {
    "id": 48,
    "kind": "deviation",
    "phase": "23",
    "file": "mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt",
    "line": 280,
    "description": "23-REVIEW WR-06: plan 23-03 added an additive battery-exemption method to the VPN channel outside the phase's \"iOS DNS fallback only\" native scope. Tunnel/FSM/kill-switch untouched; not owner-approved. Play policy acceptance and real-device NFR-04 UAT remain BLOCKED; no simulation or sign-off claimed. Documented in 23-03-SUMMARY.md post-review note.",
    "status": "waived",
    "reason": "Owner confirmed on 2026-12-04 that the additive battery-exemption request on the existing com.u3set.mobile/vpn channel (requestIgnoreBatteryOptimizations, stable granted/requested/unavailable codes, single-shot Dart guard) is intentional and accepted. Tunnel, FSM and the always-on kill switch are unchanged, so the deviation is accepted rather than reverted. Real-device NFR-04 drain UAT stays a separate human gate.",
    "recorded_at": "2026-11-30T12:35:00.000Z",
    "resolved_at": "2026-12-04T02:28:14.184Z"
  }
]
````
