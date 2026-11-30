---
phase: "23"
slug: "hardening-release-7-days"
status: verified
threats_open: 0
asvs_level: 1
created: "2026-11-30"
---

# Phase 23 — Security

> Per-phase security contract. Register authored at plan time in all six `23-NN-PLAN.md` `<threat_model>` blocks; ASVS L1, `block_on: high`. External items (store credentials, DSN, legal sign-off, push, testers) are owner-gated deferrals, not open threats.

---

## Trust Boundaries

| Boundary | Description | Data Crossing |
|----------|-------------|---------------|
| Server → libbox config | Backend builds full config; client only sends `serverId` | DNS servers, detour, rules — no secrets in logs |
| Tunnel → captive probe | Real `generate_204` HTTP through outbound; redirects disabled | 302 → http location only; body never read |
| Provider → stable-code map | ARTEMIDA body codes + HTTP status → allowlisted RU notices | No provider text/requestId/body reaches UI or logs |
| App → crash seam | No-op `CrashReporter`, exact two-name vocabulary, field whitelist | No SDK/DSN/network; no token/link/config in fields |
| CI → stores | Workflow templates with `secrets.*` names only | No secret values; no submission without owner gate |
| Repo → release tag | Local tag `mobile/v2.0.0`, no push | Branch ahead of origin; publication owner-gated |

---

## Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation | Status |
|-----------|----------|-----------|----------|-------------|------------|--------|
| T-23-01 | Information disclosure | DNS servers / dns_address | high | mitigate | UDP `1.1.1.1`/`1.0.0.1`, `strategy:"ipv4_only"`, `dns_address:["172.18.0.2"]` only; TUN keeps IPv6 for `::/0` kill switch; iOS fallback aligned (mobile-config.ts:112-131; PacketTunnelProvider.swift:32) | closed |
| T-23-02 | Tampering | detour on UDP DNS | high | mitigate | `dnsDetour = chosenTag ?? "direct"` for ALL servers, incl. WireGuard endpoint tag; test asserts `[tag, tag]`; real `CheckConfig` + `OutboundManager.Outbound("srv-wg")` → `type=wireguard` (mobile-config.ts:112,126,133; 23-SECURITY-FIX.md) | closed |
| T-23-03 | Tampering | route rules ordering | high | mitigate | `{action:"hijack-dns"}` first rule, paid outbound follows (mobile-config.ts:137-139) | closed |
| T-23-04 | Information disclosure | config build logs/UI | low | mitigate | Pure builder; route logs only `{route,requestId,userId,outcome,durationMs,error-code}` (config/route.ts:37-119) | closed |
| T-23-05 | Spoofing | captive probe classification | high | mitigate | Only `302` + `http://` Location classifies as portal; all else fails open; body never read (captive_portal_probe.dart:72-98) | closed |
| T-23-06 | Denial of service | captive branch vs D-15 debounce | high | mitigate | Cancels `_reconnectDebounce`, generation + connected-phase guards, real `disconnect()`→idle, retry only via user toast; no auto-reconnect (connection_notifier.dart:380-407) | closed |
| T-23-07 | Information disclosure | ARTEMIDA body error → UI | high | mitigate | Exact wire codes; raw body discarded; stable codes only (api_error_map.dart:27-73; config_repository.dart:56-88) | closed |
| T-23-08 | Information disclosure | connectionErrorFields | medium | mitigate | Exactly `{code, state, durationMs}` (error_mapping.dart:114-123) | closed |
| T-23-09 | Information disclosure | battery method channel | medium | mitigate | Stable codes only; single-shot guard before await; no raw native text (battery_optimization.dart:36-76) | closed |
| T-23-10 | Tampering | privacy launcher URI | medium | mitigate | Fixed `https://3set.online/privacy`, injectable launcher, fixed failure copy (register_screen.dart:13,80-92) | closed |
| T-23-11 | Repudiation / legal | GPL notice | medium | mitigate | Source-only notice + written offer; host/legal halves BLOCKED; no fabricated approval (GPL-3.0-NOTICE:1-63) | closed |
| T-23-12 | Information disclosure | crash event fields | high | mitigate | Narrow seam, no SDK/DSN; `expectNoSecrets` for links/tokens/amounts/order-key ids (crash_reporter.dart:1-56; crash_reporter_test.dart:59-83) | closed |
| T-23-13 | Tampering / spoofing | fabricated crash events | medium | mitigate | Exact two-name whitelist; emits only at guarded tunnel-up and `provisioned` payment edge; no timer/demo/failed-branch events (crash_reporter.dart:19-22; connection_notifier.dart:351-365) | closed |
| T-23-14 | Elevation of privilege | workflow secret handling | high | mitigate | Secret names only via `secrets.*`; no values or `echo $SECRET` (android.yml:90-129; ios.yml:88-128) | closed |
| T-23-15 | Tampering | fake store submission | high | mitigate | BLOCKED preflight/debug-signing/entitlement gates in both workflows; no uploaded build or claimed store state (android.yml:1-10,82-88; ios.yml:1-10,53-60) | closed |
| T-23-16 | Information disclosure | privacy/data-safety drafts | medium | mitigate | Real behavior only (zero traffic/DNS logging, no unconsented analytics/DSN/Firebase); publication BLOCKED (data_safety.md:1-64) | closed |
| T-23-17 | Tampering | unauthorized tag push | high | mitigate | `pubspec.yaml` + `package.json` synced to 2.0.0; local tag `mobile/v2.0.0` exists and is NOT on origin; branch ahead, no push | closed |
| T-23-18 | Repudiation | fabricated tester sign-off | medium | mitigate | Exactly 5 empty slots (3 Android/2 iOS), 24 BLOCKED markers, no names/results/P0 verdict (23-TESTERS-CHECKLIST.md:1-71) | closed |
| T-23-SC | Elevation of privilege | package installs | high | mitigate | No `pub add`/`gem install`/`npm install` in phase commits; human gate in 23-04 resolved `stay-no-op`; no beta/substitute SDK (pubspec unchanged except version) | closed |

---

## Accepted Risks Log

| Risk ID | Threat Ref | Rationale | Accepted By | Date |
|---------|------------|-----------|-------------|------|
| AR-23-01 | T-23-11 / T-23-15 / T-23-17 | Store submissions, privacy publication, GPL legal sign-off, git push and five-tester sign-off are owner-gated external blockers — recorded BLOCKED, never simulated. | User (explicit deferrals/gates 2026-11-29/30) | 2026-11-30 |
| AR-23-02 | T-23-12/13 | Real crash delivery (Sentry/Crashlytics DSN, NFR-07) is blocked by missing DSN/Firebase; no-op seam with two honest events ships instead. User chose `stay-no-op`. | User (2026-11-30) | 2026-11-30 |

---

## Security Audit Trail

| Audit Date | Threats Total | Closed | Open | Run By |
|------------|---------------|--------|------|--------|
| 2026-11-30 | 19 (18 numbered + T-23-SC deduped) | 19 | 0 | gsd-security-auditor (initial) |
| 2026-11-30 | 19 re-checked after fixes `59747b3`…`1fcb900`, then T-23-02 after `8ab788e` | 19 | 0 | gsd-security-auditor (final; real WireGuard detour probe in `23-SECURITY-FIX.md`) |

---

## Sign-Off

- [x] All threats have a disposition
- [x] Accepted risks documented in Accepted Risks Log
- [x] `threats_open: 0` confirmed
- [x] `status: verified` set in frontmatter

**Approval:** verified 2026-11-30
