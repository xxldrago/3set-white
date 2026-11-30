---
phase: "19"
slug: "server-pools-auto-ping-7-days"
status: verified
threats_open: 0
asvs_level: 1
created: "2026-11-30"
---

# Phase 19 — Security

> Per-phase security contract. Register authored at plan time in all eight `19-NN-PLAN.md` `<threat_model>` blocks; ASVS L1, `block_on: high`.

---

## Trust Boundaries

| Boundary | Description | Data Crossing |
|----------|-------------|---------------|
| Client → `/api/mobile/servers` | JWT + active owned key gate | access token, key id, pool metadata |
| Backend → ARTEMIDA | Server-only Bearer from env | raw subscription links, never sent to client |
| App → ping services | Trusted ARTEMIDA-derived targets only | host/port, RTT; no user-supplied URLs |
| App → Drift cache | Local metadata-only storage | no raw links/outbound secrets |
| App → platform | `connectivity_plus`, real sockets | network changes, TCP RTT |

---

## Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation / Evidence | Status |
|-----------|----------|-----------|----------|-------------|-----------------------|--------|
| T-19-01 | Spoofing | `/api/mobile/servers` JWT; ping target | high | mitigate | jose HS256 `typ=access`, `uid` + watermark (`lib/mobile-auth.ts:45-75`), 401 without token (`servers/route.ts:58-66`), scheme allowlist + fixed `generate_204` (`lib/server-pool.ts:65-74`) | closed |
| T-19-02 | Elevation | active-key gate, keyId spoofing, no-key UI bypass | high | mitigate | `route.ts:24-26,68-77`; `lib/subscription-view.ts:21-26,78-92` raw-status exclusions + 24h grace (phase 21 D-10); ownership join `lib/keys-service.ts:273-292` | closed |
| T-19-03 | Elevation | unauthenticated `/servers`, client→ARTEMIDA, auth redirect | high | mitigate | `verifyAccessToken`; `providers.dart:99-135` only `Endpoints.servers`; `router.dart:42-70,77-105` auth routes/redirect preserved | closed |
| T-19-04 | Info disclosure | secrets in links/config/logs/UI/cache | critical | mitigate | Stable hashed ids (`server-pool.ts:1-9,25-47,572`); counts/codes only in route logs; `ArtemidaError.code` never provider text; `_metadataOnly` strips outbound before SQLite; `dio_client.dart:36-48` no header/body logging | closed |
| T-19-05 | Info disclosure | `ARTEMIDA_API_KEY`/`Authorization` leak | critical | mitigate | `lib/env.ts:15-17` server-only env, never `NEXT_PUBLIC_*`, never logged; no key on client | closed |
| T-19-06 | Tampering | sing-box config injection | high | mitigate | Parsed fields + scheme allowlist, no `eval`, WireGuard endpoint v1.14 (`server-pool.ts:65-74,138-155,229-491`); `libbox.CheckConfig` (`main.go:373-386`) | closed |
| T-19-07 | Tampering | SSRF via ping host / urltest URL | high | mitigate | Trusted ARTEMIDA links only, `plausibleHost`/`validPort` (`server-pool.ts:111-129`), `Socket.connect` only parsed host:port (`socket_ping_service.dart:40-63`), fixed `generate_204` | closed |
| T-19-08 | DoS | provider error / `Retry-After` mishandling | medium | mitigate | `artemida.ts:59-71,613-634` retry 429/502/503 ×2 + Retry-After; 200 error envelope, no 5xx (`route.ts:90-119`) | closed |
| T-19-09 | Tampering | prototype simulation in prod | high | mitigate | No `Math.random`/fake IP/`sleep`/`load`/fake ping; real `URLTest` + `Socket.connect`; selection-only connect; real `connectivity_plus` | closed |
| T-19-10 | Info disclosure | secrets committed | high | mitigate | `.gitignore` excludes `.env*`, `key.properties`, native binaries; `.env.example` only | closed |
| T-19-11 | Info disclosure | silent `approx` fallback masks failure | low | accept | Behaviour present and intentional; documented in AR-19-01 below | closed (accepted) |
| T-19-12 | Tampering | stale cache after network change | medium | mitigate | `providers.dart:495-519` distinct stream + 500ms debounce + cancel inflight + re-ping; ping DAO transaction keeps selection/current_tab | closed |
| T-19-13 | Tampering | TTL/idempotency/concurrency | medium | mitigate | PKs on cache tables, `insertOrReplace`, `ts >= now-60000`, transactional clear | closed |
| T-19-14 | Tampering | offline stale list | low | accept | Metadata-only offline cache + honest «Офлайн / Повторите»; no fabricated servers; documented in AR-19-02 | closed (accepted) |
| T-19-15 | Tampering | `/shop` real purchase | medium | mitigate | Phase 19 shipped a non-purchasing stub; purchase flow intentionally added in phase 21 and covered by its register (T-21-*, `21-SECURITY.md`, `threats_open: 0`) | closed (superseded) |
| T-19-SC | Tampering | package-manager installs | high | mitigate | `mobile/pubspec.yaml:12-45` verified pub.dev deps only; own Go shim is source, no community sing-box package; no new npm deps | closed |
| T-19-GPL | legal | GPL-3.0 sing-box/libbox | medium | accept | Dynamic linking + source offer deferred to phase 23; rationale in `19-CONTEXT.md`, `deferred-items.md`, `23-SECURITY.md` AR-23-01; documented in AR-19-03 | closed (accepted) |

*Status: closed · open · open — below `block_on` threshold (non-blocking)*
*Severity: critical > high > medium > low — only open threats at or above ASVS L1 `high` count toward `threats_open`*

---

## Accepted Risks Log

| Risk ID | Threat Ref | Rationale | Accepted By | Date |
|---------|------------|-----------|-------------|------|
| AR-19-01 | T-19-11 | Socket fallback produces a real TCP RTT marked `approx` internally; the silence is intentional per D-07 and not a fabricated ping. | gsd-security-auditor verdict + orchestrator | 2026-11-30 |
| AR-19-02 | T-19-14 | Offline metadata cache shows last-known servers with an honest offline notice; no fake data and connect remains gated by active key. | gsd-security-auditor verdict + orchestrator | 2026-11-30 |
| AR-19-03 | T-19-GPL | GPL-3.0 compliance (dynamic linking verification + source offer) is owner/legal-gated and tracked in phase 23; no approval fabricated here. | gsd-security-auditor verdict + orchestrator | 2026-11-30 |

---

## Security Audit Trail

| Audit Date | Threats Total | Closed | Open | Run By |
|------------|---------------|--------|------|--------|
| 2026-11-30 | 17 (16 numbered + T-19-SC/T-19-GPL deduplicated from 8 plans) | 17 | 0 | gsd-security-auditor |

---

## Sign-Off

- [x] All threats have a disposition (mitigate / accept / transfer)
- [x] Accepted risks documented in Accepted Risks Log
- [x] `threats_open: 0` confirmed
- [x] `status: verified` set in frontmatter

**Approval:** verified 2026-11-30
