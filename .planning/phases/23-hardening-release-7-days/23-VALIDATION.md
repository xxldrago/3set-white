---
phase: "23"
slug: "hardening-release-7-days"
status: draft
nyquist_compliant: false
wave_0_complete: false
created: "2026-11-29"
---

# Phase 23 — Validation Strategy

> Per-phase validation contract for DNS/config hardening, captive portal, ARTEMIDA error mapping and release artifacts.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | vitest (backend) + `flutter test` (Dart) + `go test` (libbox shim) |
| **Config file** | `vitest.config.ts`, `mobile/pubspec.yaml`, `mobile/native/libbox_shim/main_test.go` |
| **Quick run command** | `npx vitest run tests/unit/mobile-config-route.test.ts` and `cd mobile && flutter test test/unit` |
| **Full suite command** | `npm test` + `npx tsc --noEmit` + `npx prisma validate` + `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test` + `cd mobile/native/libbox_shim && go test ./...` |
| **Estimated runtime** | ~180s |

---

## Sampling Rate

- After every task commit: focused unit tests.
- After every wave: full suites + analyzer.
- Before `/gsd-verify-work`: all automated checks green; external/device/store items tracked as manual/blocked.
- Max feedback latency: 180 seconds.

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Threat Ref | Secure Behavior | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|------------|-----------------|-----------|-------------------|-------------|--------|
| 23.3 | — | W0 | REQ 23.3 | — | IPv4-only DNS, no IPv6, valid sing-box schema | unit (TS + Go) | `npx vitest run tests/unit/mobile-config-route.test.ts` | ✅ needs updated vectors | ⬜ pending |

*Status: ⬜ pending · ✅ green · ❌ red · ⚠️ flaky. Planner expands to every task with `<automated>` + `<fails_when>`.*

---

## Wave 0 Requirements

- [ ] `mobile/test/unit/core/api/api_error_map_test.dart` — 23.1 stable-code mapping (missing)
- [ ] `mobile/test/unit/core/vpn/captive_portal_test.dart` — 23.2 302→http → disconnect + retry (missing)
- [ ] `mobile/test/unit/core/settings/battery_optimization_test.dart` — 23.4 permission call (missing)
- [ ] `mobile/test/unit/features/auth/privacy_link_test.dart` — 23.5 real target (missing)
- [ ] `mobile/LICENSES/GPL-3.0-NOTICE` — 23.6 source offer (missing)
- [ ] `tests/unit/mobile-config-route.test.ts` — 23.3 updated IPv4-only vectors
- [ ] No new pub dependency without `checkpoint:human-verify`.

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions |
|----------|-------------|------------|-------------------|
| DNS leak test via `dnsleaktest.com` with live tunnel | 23.3 | Needs device + real tunnel | Verify no IPv6/DNS leak; never simulate. |
| Captive portal on real WiFi | 23.2 | OS WiFi portal | Connect to captive WiFi, confirm disconnect + toast + retry; no fake 302 in prod. |
| Battery optimization permission on device | 23.4 | OS dialogs | Android unrestricted + iOS background modes. |
| Store submissions / TestFlight / Play Internal | 23.7/23.8 | External credentials + iOS entitlement | BLOCKED until credentials/approval; no fake submission. |
| Sentry/Crashlytics DSN and package install | 23.9 | No DSN/Firebase; pub legitimacy seam | Human verifies package and supplies DSN; no invented token. |
| Privacy URL publication + GPL legal sign-off | 23.5/23.6 | Web deploy/legal external | Source-level artifacts only until approved. |
| 5 testers / store metadata / version tag push | 23.10–23.12 | External accounts + git push | Only when owner supplies access; never fabricate. |
| Inherited phase-19/20/21/22 UAT | inherited | Device/live key | Before milestone close. |

---

## Validation Sign-Off

- [ ] All tasks have `<automated>` verify or Wave 0 dependencies
- [ ] Sampling continuity: no 3 consecutive tasks without automated verify
- [ ] Wave 0 covers all MISSING references
- [ ] No watch-mode flags
- [ ] Feedback latency < 180s
- [ ] `nyquist_compliant: true` set in frontmatter

**Approval:** pending
