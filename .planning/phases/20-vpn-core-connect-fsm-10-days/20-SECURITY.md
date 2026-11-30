---
phase: "20"
slug: "vpn-core-connect-fsm-10-days"
status: verified
threats_open: 0
asvs_level: 1
created: "2026-11-30"
---

# Phase 20 — Security

> Per-phase security contract. Register authored at plan time in all seven `20-NN-PLAN.md` `<threat_model>` blocks; ASVS L1, `block_on: high`.

---

## Trust Boundaries

| Boundary | Description | Data Crossing |
|----------|-------------|---------------|
| Client → `/api/mobile/config` | JWT + active-key gate per request | serverId, opaque sing-box config |
| Dart → own Go C-shared shim | FFI with serialized tail + generation token | fd, config bytes, generic errors only |
| App → Android `VpnService` / iOS PacketTunnel | OS-managed tunnel | fd handoff, routes, kill switch |
| FSM → UI | Stable-code toasts only | `{from,to,reason}`, no config/secret |

---

## Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation / Evidence | Status |
|-----------|----------|-----------|----------|-------------|-----------------------|--------|
| T-20-01 | Tampering / Elevation | `/api/mobile/config/route.ts` | high | mitigate | `verifyAccessToken`→401; `isActiveKey`→403; cache-first links + `parsePools` for authenticated user only (`route.ts:47-64,99`) | closed |
| T-20-02 | Info disclosure | config body / logger | high | mitigate | zod serverId; response config + `serverMeta` only; catch logs outcome only (`route.ts:25,90,113,116-119`); body/log secrecy tests | closed |
| T-20-03 | Tampering | serverId query | medium | mitigate | `z.string().min(1)`, unknown → `server_not_found`, no eval/client fragment (D-04) | closed |
| T-20-04 | Info disclosure | provider error path | medium | mitigate | Stable code + stale + `Retry-After`, HTTP 200, never 5xx (`route.ts:66-88`) | closed |
| T-20-05 | DoS / Tampering | `libbox_start_with_tun` fd | high | mitigate | fd only from `tunPlatform` (`main.go:451-469`), real producer `VpnService.kt:117-130` → `handleCoreStopped`; non-TUN fd aborts in Go tests | closed |
| T-20-06 | Info disclosure | `cErrorMessage` / Dart exceptions | high | mitigate | Generic-only error strings (`main.go:317-321,376,457`), Go test asserts no config echo; Dart discards raw text | closed |
| T-20-07 | Tampering | shared native state | medium | mitigate | Go mutex (`h.mu`, `serviceMu`), Dart `_serialized` tail, FSM generation token | closed |
| T-20-08 | Elevation | AndroidManifest permissions | high | mitigate | FOREGROUND_SERVICE + SPECIAL_USE, one BIND_VPN_SERVICE, subtype `vpn`; zero `VPN_MANAGE`/`FOREGROUND_SERVICE_TYPE_VPN` | closed |
| T-20-09 | Tampering / DoS | cancel/revoke lifecycle (native) | high | mitigate | `onRevoke` closes fd + emits; `onDestroy` core_stopped; Dart stops core before channel stop; await stop before idle | closed |
| T-20-10 | Info disclosure | kill switch / traffic leak | high | mitigate | Full `0.0.0.0/0` + `::/0` routes, no bypass/exclusions (`VpnService.kt:22-24,66-80`); iOS no excluded routes; read-only UI row | closed |
| T-20-11 | Elevation | fd handoff over MethodChannel | medium | mitigate | Opaque int consumed immediately, never logged; Kotlin owns `ParcelFileDescriptor`, closes on teardown | closed |
| T-20-12 | Elevation / Legal | Apple NetworkExtension entitlement | high | mitigate | Compile-only source + entitlements retained; no build/sign/UAT executed; external approval recorded in `20-04-SUMMARY.md` | closed |
| T-20-13 | Info disclosure / Tampering | `packetFlow` private KVC fd handoff | high | accept | `[ASSUMED]` marker in `PacketTunnelProvider.swift:118-122`, deferred until entitlement approval — AR-20-01 | closed (accepted) |
| T-20-14 | Info disclosure | kill switch / OnDemand | high | mitigate | `NEOnDemandRuleConnect()` all interfaces, no excluded routes, no toggle; no fake connected state | closed |
| T-20-15 | Tampering / DoS | cancel/revoke lifecycle (FSM) | high | mitigate | Generation bump + stop-before-idle, revoke error → error→disconnecting→idle; WR-03/IN-02 fixes present | closed |
| T-20-16 | Info disclosure | config map / toasts / logs | high | mitigate | Opaque config, stable-code toasts, `_transition` logs only `{from,to,reason}`, allowlisted RU strings | closed |
| T-20-17 | Tampering | fake connected state | medium | mitigate | Connected only after `bridge.start` success; no `Math.random`/`sleep`/fake IP in production | closed |
| T-20-18 | DoS | VPN self-triggered reconnect loop | high | mitigate | Result-set compare, `_vpnOnly` ignores `ConnectivityResult.vpn`, 500ms debounce, single toast | closed |
| T-20-19 | Tampering | stale selection / stale callbacks | high | mitigate | Selection persisted before restart, generation guards at every await point | closed |
| T-20-20 | Elevation | key expiry mid-tunnel | high | mitigate | `/config` refetch on every start/reconnect/restart; 403/no_active_key terminal; shared grace predicate preserves raw-status exclusions | closed |
| T-20-21 | DoS | unbounded restart | medium | mitigate | Exact 1/2/4 s backoff, max 3, reset after connected, cancel/dispose | closed |
| T-20-22 | Tampering | fake stats / IP | high | mitigate | Real ipify GET + literal validation; real libbox counters; «—»/zeros fallback | closed |
| T-20-23 | Info disclosure | IP body / error text / config in UI | high | mitigate | Metadata-only state; try/catch yields empty IP/zeros; no config/fd/token refs in `connect_panel.dart` | closed |
| T-20-24 | DoS | stale 1 Hz timer after disconnect | medium | mitigate | Timer cancelled + IP invalidated on phase exit/new session; session guards | closed |
| T-20-GPL | Legal | sing-box v1.14.4 GPL-3.0 | high | accept | Dynamic linking + source offer owner/legal-gated, tracked in phase 23 — AR-20-02 | closed (accepted) |
| T-20-SC | Tampering | package installs | high | mitigate | Own Go C-shared shim + generated ffigen bindings only; zero dependency-file changes in phase-20 commits; no gomobile/sing-ffi/community package | closed |

*Status: closed · open · open — below `block_on` threshold (non-blocking)*
*Severity: critical > high > medium > low — only open threats at or above ASVS L1 `high` count toward `threats_open`*

---

## Accepted Risks Log

| Risk ID | Threat Ref | Rationale | Accepted By | Date |
|---------|------------|-----------|-------------|------|
| AR-20-01 | T-20-13 | `packetFlow` private-KVC fd handoff is marked `[ASSUMED]` in source; the iOS entitlement is unapproved (D-07), so no signed build or device verification exists. Deferred until owner approval; no invented workaround. | gsd-security-auditor verdict + orchestrator | 2026-11-30 |
| AR-20-02 | T-20-GPL | GPL-3.0 compliance (dynamic-linking verification + source offer + legal sign-off) is owner/legal-gated and tracked in phase 23 (`19-SECURITY.md` AR-19-03, `23-SECURITY.md` AR-23-01). No approval fabricated. | gsd-security-auditor verdict + orchestrator | 2026-11-30 |

---

## Security Audit Trail

| Audit Date | Threats Total | Closed | Open | Run By |
|------------|---------------|--------|------|--------|
| 2026-11-30 | 26 (24 numbered + T-20-GPL/T-20-SC deduplicated from 7 plans) | 26 | 0 | gsd-security-auditor Accepted-Risks entries recorded by orchestrator |

---

## Sign-Off

- [x] All threats have a disposition (mitigate / accept / transfer)
- [x] Accepted risks documented in Accepted Risks Log
- [x] `threats_open: 0` confirmed
- [x] `status: verified` set in frontmatter

**Approval:** verified 2026-11-30
