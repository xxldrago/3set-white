---
phase: "19"
slug: "server-pools-auto-ping-7-days"
status: validated
nyquist_compliant: true
wave_0_complete: true
created: "2026-11-27"
updated: "2026-11-30"
---

# Phase 19 — Validation Strategy

> Per-phase validation contract for feedback sampling during execution. Phase spans **backend (Next.js `app/api/mobile/servers` + `lib/`)** and **mobile (Flutter `mobile/`)**. Completed/audited 2026-11-30; see `## Validation Audit 2026-11-30` at the end.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | vitest (backend) + flutter_test (mobile) |
| **Config file** | `package.json` (`test`: `vitest run tests/unit`) + `mobile/pubspec.yaml` (`flutter_test`) |
| **Quick run command** | `npx vitest run tests/unit` and `cd mobile && flutter test` |
| **Full suite command** | `npm test` and `cd mobile && flutter test` |
| **Estimated runtime** | ~60s backend + ~120s mobile |

Backend typecheck `npx tsc --noEmit`. Mobile `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings` (bare `flutter analyze` exits 1 on ~2200 pre-existing `info` lints; **0 errors, 0 warnings** globally, including all phase-19 files). Codegen `cd mobile && dart run build_runner build --delete-conflicting-outputs`. `npx prisma validate`.

---

## Sampling Rate

- **After every task commit:** `npx vitest run tests/unit` and `cd mobile && flutter test`
- **After every plan wave:** `npm test` + `npx tsc --noEmit` + `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test`
- **Before `/gsd-verify-work`:** Full suite green + `npx prisma validate`
- **Max feedback latency:** 180 seconds

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Threat Ref | Secure Behavior | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|------------|-----------------|-----------|-------------------|-------------|--------|
| 19-01-01 | 01 | 1 | REQ-POOL-01/02/03/05 | T-19-01/02/03/04/05/06/08/09/10 | JWT + active-key gate, no `/pricing`/`load`, no secrets in body/logs | unit + tsc | `npx tsc --noEmit && npx vitest run tests/unit/server-pool.test.ts tests/unit/mobile-servers-route.test.ts tests/unit/servers-source.test.ts` | ✅ | ✅ green |
| 19-01-02 | 01 | 1 | REQ-POOL-02/03/05 | T-19-04/06/09 | exhaustive per-scheme parse, XOR pools, stable id, no raw link/secret | unit | `npx vitest run tests/unit/server-pool.test.ts` | ✅ | ✅ green |
| 19-01-03 | 01 | 1 | REQ-POOL-02 | T-19-01/02/08 | 401/403 gates, provider-error→empty+cached, Retry-After, owner-namespaced cache | unit + tsc | `npx vitest run tests/unit/mobile-servers-route.test.ts tests/unit/servers-source.test.ts && npx tsc --noEmit` | ✅ | ✅ green |
| 19-02-01 | 02 | 2 | REQ-PING-01 | T-19-04/06/07/09/11/GPL | C-shared shim + ffigen bindings, real `URLTest` trigger + async `WriteGroups`; no config logged | codegen + analyze* | `cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze --no-fatal-infos --no-fatal-warnings` | ✅ | ✅ green* |
| 19-03-01 | 03 | 3 | REQ-PING-01/02/03/04/06 | T-19-04/06/07/09/11 | `URLTest(tag)`+`WriteGroups`, silent TCP fallback, no ICMP/simulation/`approx` in UI | unit + codegen + analyze | `cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/ping/` | ✅ | ✅ green |
| 19-03-02 | 03 | 3 | REQ-PING-01/02/03/04/06 | T-19-04/06/09 | ping result buckets, fallback DNS, 0,0→offline, fixed `generate_204` group config | unit | `cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/ping/` | ✅ | ✅ green |
| 19-03-03 | 03 | 3 | REQ-PING-02/03/06 | T-19-09 | quick path ≤3 @800ms, full ping 2000ms, cancellation, RTT-only ranking | unit | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/ping/ping_repository_test.dart` | ✅ | ✅ green |
| 19-04-01 | 04 | 4 | REQ-PING-04/05/07, REQ-POOL-01 | T-19-04/09/12/13 | Drift PK + TTL60 + upsert + clear keeping selection/tab; metadata-only cache | unit + codegen + analyze | `cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/db/ping_cache_test.dart` | ✅ | ✅ green |
| 19-04-02 | 04 | 4 | REQ-PING-05/07, REQ-POOL-01 | T-19-04/09/12 | last-good ≤5 per-tab dedupe, per-tab selection/current-tab persistence | unit | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/db/ping_cache_test.dart` | ✅ | ✅ green |
| 19-04-03 | 04 | 4 | REQ-PING-04 | T-19-09 | inclusive TTL, idempotent concurrent upserts, read-time freshness | unit | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/db/ping_cache_test.dart` | ✅ | ✅ green |
| 19-05-01 | 05 | 5 | REQ-POOL-01 | T-19-04/09 | app-wide dark prototype theme, `ThemeMode.dark`, no `load` color | widget + analyze | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/app/theme_test.dart` | ✅ | ✅ green |
| 19-05-02 | 05 | 5 | REQ-POOL-01 | T-19-04/09 | auth screens re-themed without auth logic change, min-8 preserved | widget | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/features/auth/` | ✅ | ✅ green |
| 19-05-03 | 05 | 5 | REQ-POOL-01 | T-19-09 | verbatim palette/fonts, pingClass colors, no simulation | widget | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/app/theme_test.dart` | ✅ | ✅ green |
| 19-06-01 | 06 | 6 | REQ-POOL-01/02/03/04/05, REQ-PING-02/03/04/05/06/07/08 | T-19-02/03/04/09/12/14 | offline metadata-only cache, no-key gate, connect = selection only, no tunnel | unit + codegen + analyze | `cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/features/servers/server_pool_providers_test.dart test/unit/core/ping/network_invalidation_test.dart` | ✅ | ✅ green |
| 19-06-02 | 06 | 6 | REQ-POOL-01/02/05, REQ-PING-02/03/04/06/08 | T-19-02/04/09 | read-time TTL, per-tab state, RTT-only ranking, manual refresh, no `load` | unit | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/features/servers/server_pool_providers_test.dart` | ✅ | ✅ green |
| 19-06-03 | 06 | 6 | REQ-PING-05 | T-19-12/14 | real-change-only stream, 500ms debounce, generation cancel, keep selection/tab; **startup check never broadcasts** | unit | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/unit/core/ping/network_invalidation_test.dart test/unit/core/connectivity/connectivity_startup_test.dart` | ✅ | ✅ green |
| 19-07-01 | 07 | 7 | REQ-POOL-01/02/03/05, REQ-PING-01/02/03/07/08 | T-19-02/04/09 | full prototype layout, two tabs, no bottom nav, no-key gate, no secrets | widget + analyze | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/features/servers/server_pool_screen_test.dart` | ✅ | ✅ green |
| 19-07-02 | 07 | 7 | REQ-POOL-01/02/03/05, REQ-PING-07/08 | T-19-02/04/09 | card/tab/toolbar/connect/header/banner widgets, whitelist-only SNI, `pingClass` | widget | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/features/servers/` | ✅ | ✅ green |
| 19-07-03 | 07 | 7 | REQ-POOL-01/03/05, REQ-PING-07/08 | T-19-09 | RU copy, «Повторить»/«Пинг обновлён», no `load` bar, no NavigationBar | widget | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/features/servers/server_pool_screen_test.dart` | ✅ | ✅ green |
| 19-08-01 | 08 | 8 | REQ-POOL-01 | T-19-03/09/15 | home `/`→pool screen, no bottom nav, `/shop` stub, auth redirects intact | widget + codegen + analyze | `cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/app/router_test.dart test/widget/features/auth/` | ✅ | ✅ green |
| 19-08-02 | 08 | 8 | REQ-POOL-01 | T-19-09/15 | shop stub shows no real purchase, no `load`, no simulation | widget | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/features/shop/shop_screen_test.dart` | ✅ | ✅ green |
| 19-08-03 | 08 | 8 | REQ-POOL-01 | T-19-03/09 | router widget coverage: home, `/shop`, auth redirect, no bottom nav | widget | `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test test/widget/app/router_test.dart` | ✅ | ✅ green |

*Task IDs count implementation tasks only; `checkpoint:decision` gates are non-implementation and excluded (22 tasks across 8 plans). Every row's command has a sibling `<fails_when>` in its PLAN.md (22/22). `*` 19-02-01's automated scope is codegen+analyze; the native ABI/URLTest-on-outbound behavior is a user-deferred manual item (see Manual-Only). Bare `flutter analyze` is replaced everywhere by the `--no-fatal-infos --no-fatal-warnings` form to exclude ~2200 pre-existing info lints; 0 errors and 0 warnings remain. No silent drops: unresolved spec-less probe items remain flagged assumptions in 19-01-PLAN.md; REQ-POOL-04 `load` is explicitly deferred (CONTEXT D-04).

**Status legend:** ✅ green · ❌ red · ⚠️ flaky/green-with-caveat. All 22 rows were executed 2026-11-30; see audit below.

---

## Wave 0 Requirements

- [x] Backend vitest present (`tests/unit`, `vitest.config.*`) — existing; 48 phase tests green.
- [x] Mobile `flutter_test` present — existing; 459 tests green at audit (455 before new test).
- [x] `cd mobile && flutter pub get` after adding `drift`, `drift_flutter`, `sqlite3`, `sqlite3_flutter_libs`, `path`, `path_provider`, `ffigen`, `ffi` — resolved in phase execution; codegen verified 2026-11-30.
- [x] `cd mobile && dart run build_runner build --delete-conflicting-outputs` for Drift + freezed + riverpod codegen — exit 0, 118 outputs.
- [x] libbox native artifacts + own C-shared shim + `ffigen` bindings (Android blocked here: no JDK; iOS buildable). `libbox.urltest` callable; fallback retains app — source/bindings verified; native build itself is CI/manual.
- [x] No new Prisma schema in phase 19 (`KeyCache` read only); `npx prisma validate` — exit 0.

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions | UAT status |
|----------|-------------|------------|-------------------|------------|
| Real `links[]` payload on live key | REQ-POOL-02 | No live paid ARTEMIDA key in env (`[ASSUMED]` in research) | With a paid key, `GET /api/mobile/servers`, inspect `simple`/`whitelist`, `proto`, `sni`, `remark`→city/cc/flag, `key.remainingDays`. | UAT #1 skipped by user (deferred) |
| Real `libbox.urltest` + silent TCP fallback on device | REQ-PING-01 | Native build + real servers; Android JDK17 absent | On built app, trigger full ping; confirm RTT + online; confirm silent `Socket.connect` fallback and all-offline copy. | UAT #2/#6 skipped by user (deferred) |
| WiFi↔LTE invalidation on physical device | REQ-PING-05 | Real `connectivity_plus` stream + native SQLite | Toggle network; cache cleared; re-ping; no stale; per-tab selection and current tab kept; read-only chip. Provider wiring and stream semantics are automated (19-06-03 + new startup test). | UAT #3 skipped by user (deferred) |
| Android native build / group-triggered URLTest | REQ-PING-01 | No JDK/SDK in env; CI artifact | With OpenJDK 17 + Android SDK/NDK: `build.sh` → both ABIs; inspect `ut-srv-<id>` group config with fixed `generate_204` and mirrored sample. | UAT #4/#6 skipped by user (deferred) |
| Shop/«Купить» wiring decision | REQ-POOL-01 | Human product decision, not code absence | Decide `context.go('/shop')` or formally accept toast stub as phase-19 placeholder. | UAT #5 skipped by user (deferred) |
| No-simulation / no-secret-leak final grep | All | Security review of shipped sources (behavioral guards automated per task) | Grep phase files for raw share-links in logs/UI, `Math.random`, fake IPs, prototype simulation. | reviewed in 19-VERIFICATION.md |

*All other phase behaviors have automated verification. Skipped UAT items remain in Manual-Only by explicit user decision; they are not Nyquist gaps. REQ-POOL-04 (`load` bar) is deferred by locked CONTEXT D-04, not a missing test. The one ⚠️ UNCERTAIN truth (shop-button wiring) is UAT #5 above.*

---

## Validation Sign-Off

- [x] All tasks have `<automated>` verify or Wave 0 dependencies (22/22)
- [x] Sampling continuity: no 3 consecutive tasks without automated verify
- [x] Wave 0 covers all MISSING references
- [x] No watch-mode flags
- [x] Feedback latency < 180s (focused commands 0.3–6s; full suites <20s)
- [x] `nyquist_compliant: true` set in frontmatter
- [x] Full suite green: vitest 48/48 phase tests; flutter test 459/459; tsc exit 0; prisma valid; analyze 0 errors/warnings

**Approval:** validated 2026-11-30 by Nyquist audit — no escalations, 1 genuine gap filled, 7 manual-only items preserved.

---

## Validation Audit 2026-11-30

**Method:** adversary-first. Read all 8 PLANs + 8 SUMMARYs, RESEARCH/CONTEXT, 19-VERIFICATION.md (`human_needed`, 36/37), 19-UAT.md (7 skipped by user), draft map, and phase implementation/test files. Rebuilt the requirement→task→test map from each task's `<automated>`/`<fails_when>`, then **executed** every command rather than trusting file existence.

**Command results (all run this date):**
| Command | Result |
|---------|--------|
| `npx vitest run tests/unit/server-pool.test.ts tests/unit/mobile-servers-route.test.ts tests/unit/servers-source.test.ts` | 3 files / 48 tests passed, exit 0 |
| `npx tsc --noEmit` | exit 0, 0 output |
| `npx prisma validate` | exit 0, schema valid |
| `cd mobile && dart run build_runner build --delete-conflicting-outputs` | exit 0, 118 outputs |
| `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings` | exit 0; 0 errors, 0 warnings (2209 pre-existing infos) — 0 in phase files |
| `cd mobile && flutter test` | 459/459 passed, exit 0 |
| focused ping/db/theme/provider+invalidation/widget/router/auth batches | all exit 0 |

**Coverage classification:** 22/22 implementation tasks **COVERED** by executable commands. Requirements: REQ-POOL-01/02/03/05 and REQ-PING-01…08 **COVERED**; REQ-POOL-04 **DEFERRED** (D-04, not a gap); REQ-BE-02 superseded (D-01). Automated assertions were checked against `fails_when` clauses (not merely test-file existence): 401/403 gates, XOR pools, stable id, no `load`/secret, TTL read-time freshness, quick/full ping, cancellation, per-tab persistence, network invalidation, widget copy, router/theme. No **PARTIAL** task remains except 19-02-01's native ABI behavior, which is user-deferred manual UAT #4/#6 (not a gap).

**Gap found and filled (1):** REQ-PING-05 / CR-01 — the production `ConnectivityService` startup check (`_updateStatus`) must not publish a synthetic connectivity change; otherwise the first real WiFi↔LTE event is swallowed. `connectivity_service_test.dart` had only five trivial "can be instantiated / is a Stream" assertions, and `network_invalidation_test.dart` injects a mock stream, so the real class's no-startup-broadcast behavior was verified by code read only. Added `mobile/test/unit/core/connectivity/connectivity_startup_test.dart` (4 behavioral tests via `ConnectivityService.internal(MockConnectivity)`): startup check emits nothing; first real change is published and not swallowed; `none` changes publish and set status; identical consecutive events coalesce. Test run: 4/4 passed, exit 0 (iteration 1/3). Debug iterations: 0. Implementation files untouched.

**No escalations:** no gap test failed; no implementation bug found; no requirement left MISSING. New test has no skipped/disabled cases and is deterministic (controlled stream + 20ms settle, no real network).
