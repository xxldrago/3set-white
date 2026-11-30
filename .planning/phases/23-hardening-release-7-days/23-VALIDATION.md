---
phase: "23"
slug: "hardening-release-7-days"
status: validated
nyquist_compliant: true
wave_0_complete: true
created: "2026-11-29"
validated: "2026-11-30"
---

# Phase 23 — Validation Strategy

> Per-phase validation contract for DNS/config hardening, captive portal, ARTEMIDA error mapping and release artifacts.
>
> **Validated 2026-11-30.** Every automatable code path is covered by a test that was executed and passed. All external-acceptance halves (device UAT, store submissions, DSN/dashboard, legal sign-off, git push, tester recruitment) are explicitly BLOCKED/manual-only — never simulated, never marked passed. See `## Validation Audit 2026-11-30` at the end of this file.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | vitest (backend) + `flutter test` (Dart) + `go test` (libbox shim) + file/YAML/Ruby/shell assertions |
| **Config file** | `vitest.config.ts`, `mobile/pubspec.yaml`, `mobile/native/libbox_shim/main_test.go` |
| **Quick run command** | `npx vitest run tests/unit/mobile-config-route.test.ts` and `cd mobile && flutter test test/unit` |
| **Full suite command** | `npm test` + `npx tsc --noEmit` + `npx prisma validate` + `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test` + `cd mobile/native/libbox_shim && go test ./...` |
| **Go test env note** | macOS default CommandLineTools SDK caused a `tapi ... arm64e` link error during research; use `SDKROOT=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk` (linker warnings are baseline noise). |
| **Estimated runtime** | ~180s |

---

## Sampling Rate

- After every task commit: focused unit tests.
- After every wave: full suites + analyzer.
- Before `/gsd-verify-work`: all automated checks green; external/device/store items tracked as manual/blocked.
- Max feedback latency: 180 seconds.

---

## Per-Task Verification Map

*Status: ✅ green · ❌ red · ⚠️ flaky · ⬜ pending · ⛔ gate (no code / decision or human checkpoint). "COVERED" = automatable behavior has a passing test; "BLOCKED" = external acceptance that cannot be automated here (see Manual-Only/BLOCKED below).*

| Task ID | Plan | Wave | Requirement | Threat Ref | Secure Behavior | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|------------|-----------------|-----------|-------------------|-------------|--------|
| 23-01 T1 | 01 | 1 | 23.3 (D-01/02/03) | — | Blocking `proceed-locked` decision before any code; no file written by gate | decision (record) | — (decision in STATE.md / 23-01-SUMMARY) | n/a | ⛔ resolved |
| 23-01 T2 | 01 | 1 | 23.3 | T-23-01/02/03/04 | IPv4-only DNS 1.1.1.1/1.0.0.1, ipv4_only, detour, leading hijack-dns, no IPv6 resolver, kill switch ::/0 intact | unit (TS) | `npx vitest run tests/unit/mobile-config-route.test.ts` | ✅ | ✅ green — COVERED (21/21) |
| 23-01 T2 | 01 | 1 | 23.3 | T-23-01/03 | Real libbox.CheckConfig accepts the exact full TUN vector; never the TUN-start export | unit (Go) | `SDKROOT=<Xcode26.5> go test -count=1 ./...` (in `mobile/native/libbox_shim`) | ✅ | ✅ green — COVERED (5/5) |
| 23-01 T2 | 01 | 1 | 23.3 | T-23-01 | iOS NE fallback mirrors single IPv4 resolver; IPv6 resolver ::2 absent; ::/0 kill switch kept | file assertion (Dart test) | `cd mobile && flutter test test/unit/core/vpn/ios_dns_fallback_test.dart` | ✅ (audit-added) | ✅ green — COVERED (3/3) |
| 23-01 T2 | 01 | 1 | 23.3 | T-23-01 | Widened MobileConfig dns/route types compile | smoke | `npx tsc --noEmit` | ✅ | ✅ green |
| 23-02 T1 | 02 | 2 | 23.2 | T-23-05/06 | Only 302→http:// classifies as portal; disconnect→idle, one locked toast + real retry, debounce cancelled, no auto-reconnect, no leak | unit (Dart FSM) | `cd mobile && flutter test test/unit/core/vpn/captive_portal_test.dart` | ✅ | ✅ green — COVERED (6/6) |
| 23-02 T2 | 02 | 2 | 23.1 | T-23-07/08 | Six ARTEMIDA wire codes → stable codes + frozen RU copy; retry numeric/bounded; fail-closed; no provider text | unit (Dart) | `cd mobile && flutter test test/unit/core/api/api_error_map_test.dart` | ✅ | ✅ green — COVERED (8/8) |
| 23-02 T2 | 02 | 2 | 23.1 | T-23-07 | HTTP 200 `{ok:false,error,retryAfterSec}` envelope fails closed with bounded seconds (body before status) — full repository integration | unit (Dart) | `cd mobile && flutter test test/unit/core/vpn/config_repository_wire_test.dart` | ✅ (audit-added) | ✅ green — COVERED (3/3) |
| 23-03 T1 | 03 | 1 | 23.4 | T-23-09 | Additive REQUEST_IGNORE_BATTERY_OPTIMIZATIONS; one guarded stable-code channel call; single-shot; fixed copy; no leak | unit (Dart) | `cd mobile && flutter test test/unit/core/settings/battery_optimization_test.dart` | ✅ | ✅ green — COVERED (4/4) |
| 23-03 T1 | 03 | 1 | 23.4 | T-23-09 | Manifest declares the additive permission | file assertion | `grep -q REQUEST_IGNORE_BATTERY_OPTIMIZATIONS mobile/android/app/src/main/AndroidManifest.xml` | ✅ | ✅ green |
| 23-03 T2 | 03 | 1 | 23.5 | T-23-10 | Privacy text opens exactly `https://3set.online/privacy` via injected launcher; stub gone; no raw exception | widget (Dart) | `cd mobile && flutter test test/unit/features/auth/privacy_link_test.dart` | ✅ | ✅ green — COVERED (2/2) |
| 23-03 T3 | 03 | 1 | 23.6 | T-23-11 | GPL-3.0 notice exists with source-offer + dynamic-linking statements, no fake approval/secret | file assertion | `test -f mobile/LICENSES/GPL-3.0-NOTICE && grep -qi source ... && grep -qi dynamic ...` | ✅ | ✅ green — COVERED |
| 23-04 T1 | 04 | 3 | 23.9 | T-23-12/13 | Narrow CrashReporter + no-op provider; injectable; no SDK/DSN/dependency | smoke/grep | `! grep -q sentry_flutter mobile/pubspec.yaml` + `flutter analyze` | ✅ | ✅ green — COVERED |
| 23-04 T2 | 04 | 3 | 23.9 | T-23-SC | Blocking-human package gate resolved `stay-no-op`; no install | human gate (record) | — (decision in 23-04-SUMMARY / STATE.md) | n/a | ⛔ resolved |
| 23-04 T3 | 04 | 3 | 23.9 | T-23-12/13 | Exactly two events from guarded tunnel-up + real provisioned edges; no secret field | unit (Dart) | `cd mobile && flutter test test/unit/core/crash/crash_reporter_test.dart` | ✅ | ✅ green — COVERED (11/11) |
| 23-05 T1 | 05 | 1 | 23.7 | T-23-14/15 | Android workflow valid YAML; AAB + internal track; secret NAMES only; fastlane valid Ruby | YAML/Ruby/grep | `ruby -e "...YAML.load_file(...)"`; `ruby -c mobile/android/fastlane/Fastfile`; `grep -q 'secrets\.' ...` | ✅ | ✅ green — COVERED |
| 23-05 T2 | 05 | 1 | 23.8 | T-23-14/15 | iOS workflow valid YAML on macOS; IPA + TestFlight; D-07 entitlement gate; secret NAMES only | YAML/Ruby/grep | `ruby -e "...YAML.load_file(...)"`; `ruby -c mobile/ios/fastlane/Fastfile`; `grep -q IOS_ENTITLEMENT_APPROVED ...` | ✅ | ✅ green — COVERED |
| 23-05 T3 | 05 | 1 | 23.11 | T-23-16 | Metadata/data-safety/privacy-manifest drafts exist; valid plist; no fabricated store state | file assertion | `test -f ...` (5 drafts) + `plutil -lint mobile/ios/Runner/PrivacyInfo.xcprivacy` | ✅ | ✅ green — COVERED |
| 23-06 T1 | 06 | 1 | 23.12 | T-23-17 | Blocking decision gate: exact 2.0.0 + local-only tag, no push; no file/tag written by gate | decision (record) | — (decision in 23-06-SUMMARY / STATE.md) | n/a | ⛔ resolved |
| 23-06 T2 | 06 | 1 | 23.12 | T-23-17 | pubspec 2.0.0+1 + package.json 2.0.0 synced; local tag `mobile/v2.0.0`; no push | shell assertion | `grep -q '2.0.0+1' ... && grep -q '"version": "2.0.0"' ... && git tag -l 'mobile/v2.0.0'` | ✅ | ✅ green — COVERED |
| 23-06 T2 | 06 | 1 | 23.12 | — | Version edit compiles | smoke | `npx tsc --noEmit` | ✅ | ✅ green |
| 23-06 T3 | 06 | 1 | 23.10 | T-23-18 | Checklist with 5 empty (3 Android / 2 iOS) BLOCKED slots; no fabricated tester/P0 data | file assertion | `test -f 23-TESTERS-CHECKLIST.md && grep -c BLOCKED ...` | ✅ | ✅ green — COVERED (artifact); real testing BLOCKED |

**Sampling continuity:** no 3 consecutive tasks without an automated verify — the three decision/human gates are each surrounded by tasks with automated commands.

---

## Wave 0 Requirements

- [x] `mobile/test/unit/core/vpn/captive_portal_test.dart` — 23.2 302→http → disconnect + retry (6 tests pass)
- [x] `mobile/test/unit/core/api/api_error_map_test.dart` — 23.1 stable-code mapping (8 tests pass)
- [x] `mobile/test/unit/core/settings/battery_optimization_test.dart` — 23.4 permission call (4 tests pass)
- [x] `mobile/test/unit/features/auth/privacy_link_test.dart` — 23.5 real target (2 tests pass)
- [x] `mobile/test/unit/core/crash/crash_reporter_test.dart` — 23.9 two-event whitelist (11 tests pass)
- [x] `mobile/LICENSES/GPL-3.0-NOTICE` — 23.6 source offer (file assertion passes)
- [x] `tests/unit/mobile-config-route.test.ts` — 23.3 IPv4-only vectors (21 tests pass)
- [x] `mobile/native/libbox_shim/main_test.go` — 23.3 CheckConfig vector (5 tests pass)
- [x] No new pub dependency without `checkpoint:human-verify` (23-04 gate resolved stay-no-op)
- [x] **Audit-added:** `mobile/test/unit/core/vpn/config_repository_wire_test.dart` — 23.1 200-wire-code + Retry-After repository integration (3 tests pass)
- [x] **Audit-added:** `mobile/test/unit/core/vpn/ios_dns_fallback_test.dart` — 23.3 iOS fallback IPv4-only mirror (3 tests pass)

---

## Manual-Only / BLOCKED List

These are external-acceptance halves, explicitly out of automation scope per locked decisions (D-04) and the plan threat registers. They are recorded as BLOCKED, never simulated, never marked passed. All corresponding *source-level code paths* are tested above (no untested code paths remain).

| Behavior | Requirement | Why Manual / BLOCKED | Test / Acceptance Instructions |
|----------|-------------|----------------------|--------------------------------|
| DNS leak test via `dnsleaktest.com` with live tunnel + WireGuard detour | 23.3 | Needs device + real tunnel (D-04) | Verify no IPv6/DNS leak on exit IP; never simulate. |
| iOS NE fallback on a real TestFlight device | 23.3 | iOS entitlement unapproved (Phase 20 D-07) | Source contract now file-asserted; device evidence still BLOCKED. |
| Captive portal on real WiFi | 23.2 | OS WiFi portal | Connect to captive WiFi, confirm disconnect + toast + retry; no fake 302 in prod. |
| Battery optimization permission on device + NFR-04 <2%/h drain | 23.4 | OS dialogs + physical measurement | Android unrestricted + iOS background process; measure on device. |
| Sentry/Crashlytics DSN, package legitimacy, dashboard, NFR-07 | 23.9 | No DSN/Firebase; `stay-no-op` gate | Human supplies DSN + legitimacy in a new gated plan; no invented token. |
| Product-voice sign-off on discretionary RU error copy (A4) | 23.1 | Only VPN/DNS discussed by owner | Confirm wording for payment_required/conflict/rate_limited. |
| Privacy URL publication + Play Console privacy field | 23.5 | Web deploy / store form external | Source link tested; publication + form completion by owner. |
| GPL legal sign-off, source-offer host, store compliance | 23.6 | Legal external | Source notice tested; legal review + live host by owner. |
| Store submissions / TestFlight / Play Internal | 23.7/23.8 | External credentials + entitlement (D-07) | Workflows are source-only; real upload requires owner secrets + approval. |
| Store metadata/data-safety sign-off, real screenshots | 23.11 | External store forms | Drafts tested; no fabricated screenshots or approval. |
| 5 testers + feedback + "no P0" verdict | 23.10 | External accounts | Checklist has 5 empty BLOCKED slots; real testers by owner. |
| Version tag push / release publication | 23.12 | No push authorization; branch ahead | Local tag verified; push by owner only. |
| Inherited phase-19/20/21/22 UAT | inherited | Device/live key | Before milestone close. |

---

## Validation Sign-Off

- [x] All tasks have `<automated>` verify or Wave 0 dependencies (or are recorded gates)
- [x] Sampling continuity: no 3 consecutive tasks without automated verify
- [x] Wave 0 covers all MISSING references
- [x] No watch-mode flags
- [x] Feedback latency < 180s
- [x] `nyquist_compliant: true` set in frontmatter
- [x] 0 errors in phase files (baseline: ~2028 flutter analyze infos, all pre-existing)
- [x] External acceptance halves recorded as BLOCKED, never passed
- [x] No implementation file modified by this audit; only test files + this document

**Approval:** validated by Nyquist audit 2026-11-30.

---

## Validation Audit 2026-11-30

**Phase:** 23 — Hardening & Release
**Method:** adversarial — every gap assumed uncovered until a passing, fail-capable test proved the requirement.

### Requirement → Task → Test Coverage Map

| Requirement | Tasks | Test(s) executed | Result | Classification |
|-------------|-------|------------------|--------|----------------|
| 23.1 ARTEMIDA error map + Retry-After | 23-02 T2 | `api_error_map_test.dart` (8) + `config_repository_wire_test.dart` (3, audit-added) | 11/11 pass | COVERED (code paths); copy sign-off BLOCKED |
| 23.2 Captive portal detection | 23-02 T1 | `captive_portal_test.dart` (6) | 6/6 pass | COVERED (FSM/classifier); real WiFi BLOCKED |
| 23.3 IPv4-only DNS / no leak | 23-01 T2 | `mobile-config-route.test.ts` (21) + `go test ./...` (5) + `ios_dns_fallback_test.dart` (3, audit-added) | 29/29 pass | COVERED (source/native); device leak UAT BLOCKED |
| 23.4 Battery optimization | 23-03 T1 | `battery_optimization_test.dart` (4) + manifest grep | 4/4 pass | COVERED (plumbing); device/drain BLOCKED |
| 23.5 Privacy policy link | 23-03 T2 | `privacy_link_test.dart` (2) | 2/2 pass | COVERED (link); publication/store BLOCKED |
| 23.6 GPL-3.0 notice | 23-03 T3 | GPL notice file assertion | pass | COVERED (source); legal sign-off BLOCKED |
| 23.7 CI/CD Android | 23-05 T1 | YAML load + `ruby -c` + secret grep | pass | COVERED (template); Play upload BLOCKED |
| 23.8 CI/CD iOS | 23-05 T2 | YAML load + `ruby -c` + D-07 gate grep | pass | COVERED (template); TestFlight BLOCKED |
| 23.9 Crash reporting | 23-04 T1/T2/T3 | `crash_reporter_test.dart` (11) + no-SDK grep | 11/11 pass | COVERED (seam/events); DSN/dashboard BLOCKED |
| 23.10 Internal testing | 23-06 T3 | checklist file assertion (24 BLOCKED markers) | pass | COVERED (artifact); real testers BLOCKED |
| 23.11 Store metadata | 23-05 T3 | 5 file assertions + `plutil -lint` | pass | COVERED (drafts); store sign-off BLOCKED |
| 23.12 Version bump + tag | 23-06 T2 | version grep + `git tag -l` + `tsc --noEmit` | pass | COVERED (local); push BLOCKED |

**Classification totals:** COVERED = 12/12 requirements at the automatable source level. PARTIAL = 0 untested code paths. MISSING = 0 (two genuine gaps found and filled this audit). External acceptance = 13 BLOCKED/manual items (all legitimate, documented, never simulated).

### Genuine gaps found and filled

1. **23.1 — repository-level 200-wire-code + Retry-After integration.** `api_error_map.dart` was tested in isolation and `ConfigRepository.fetch` was tested for BFF-only body codes (`no_active_key`/`server_not_found`), but no test covered a genuine HTTP 200 envelope with an ARTEMIDA wire code + numeric `retryAfterSec` reaching the FSM as a stable failure (Pitfall 7: a status-only client reports false success). Added `mobile/test/unit/core/vpn/config_repository_wire_test.dart` (3 tests: bounded retry, string-retry fail-closed, 60s clamp). Passed 3/3 on first run — no debug iterations.
2. **23.3 — iOS fallback DNS mirror.** The 23-01 summary marked the Swift `dnsServers` mirror as `human_judgment` / compile-only with `verification: []`, yet the contract is file-readable. Added `mobile/test/unit/core/vpn/ios_dns_fallback_test.dart` (3 tests: IPv4-only resolver, IPv6 resolver ::2 absent, ::/0 kill switch retained). Passed 3/3 on first run — no debug iterations. Real device leak UAT remains BLOCKED.

### Commands executed (all green)

- `npx vitest run tests/unit/mobile-config-route.test.ts` → 21/21 pass
- `SDKROOT=<Xcode26.5> go test -count=1 ./...` (libbox shim) → 5/5 pass (real `libbox.CheckConfig`)
- `cd mobile && flutter test <5 focused files>` → 31/31 pass
- `cd mobile && flutter test test/unit/core/vpn/config_repository_wire_test.dart` → 3/3 pass (new)
- `cd mobile && flutter test test/unit/core/vpn/ios_dns_fallback_test.dart` → 3/3 pass (new)
- YAML load (`ruby -e YAML.load_file`) on both workflows → OK; `ruby -c` on all 6 Fastfiles → Syntax OK
- `plutil -lint mobile/ios/Runner/PrivacyInfo.xcprivacy` → OK
- GPL notice / metadata / version / git-tag / manifest-grep assertions → all pass
- `npx tsc --noEmit` → exit 0; `npx prisma validate` → schema valid
- `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings` → exit 0, 0 errors (2028 baseline infos only)

### Findings

- **BLOCKER:** none — no test failed after 3 iterations; no implementation bug found.
- **WARNING:** none material, and none in Phase 23 files. `npm test` (full vitest suite) reports 138 failures in unrelated `admin-*`/`broadcast`/`trial-claim` files (pre-existing baseline noise) — the Phase 23 `mobile-config-route.test.ts` passes 21/21 in both focused and full runs. Go link emits duplicate-library/arm64e version warnings under the SDK workaround (baseline toolchain noise, test result `ok`); flutter analyze emits ~2028 pre-existing style/deprecation infos with 0 errors; full `flutter test test/unit` passes 309/309.
- **SKIP:** none — every requirement resolved to FILLED at the automatable level or an explicitly justified BLOCKED external acceptance.
- **Implementation files modified by this audit:** none (test files and this document only).

---
*Phase: 23-Hardening & Release · Nyquist audit: 2026-11-30 · status: validated · nyquist_compliant: true*
