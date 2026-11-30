---
phase: "18"
slug: "foundation-auth-5-days"
status: verified
threats_open: 0
asvs_level: 1
created: "2026-11-30"
---

# Phase 18 — Security

> Per-phase security contract. Register authored at plan time in all seven `18-NN-PLAN.md` `<threat_model>` blocks; ASVS L1, `block_on: high`.

---

## Trust Boundaries

| Boundary | Description | Data Crossing |
|----------|-------------|---------------|
| Mobile App ↔ Backend API | Untrusted network; JWT in Authorization header | access/refresh tokens, login/register payloads |
| Mobile App ↔ Secure Storage | Trusted local boundary; Android Keystore / iOS Secure Enclave | tokens, biometric flags |
| Mobile App ↔ Telegram Deep Link | External app launches app with nonce | single-use `nonce_…` token |
| User ↔ Mobile App | Biometric gate on resume | OS biometric/passcode result |

---

## Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation / Evidence | Status |
|-----------|----------|-----------|----------|-------------|-----------------------|--------|
| T-18-01 | Spoofing | Deep link handler | high | mitigate | Server-side nonce validation (`poll/route.ts:12-14,27-58`; `lib/telegram-mobile-nonce.ts:22-29,50-84`), canonical prefix in `deep_link_handler.dart:129-149,169-216` | closed |
| T-18-02 | Tampering | Token storage | critical | mitigate | `secure_storage.dart:17-28,32-43` — AES_GCM, Keystore/Keychain, biometric flags; `token_store.dart:28-40` | closed |
| T-18-03 | Repudiation | Auth state transitions | medium | mitigate | Structured pino logs across login/register/refresh/nonce/poll; client logs via `utils/logger.dart` | closed |
| T-18-04 | Information disclosure | JWT in memory | medium | mitigate | `lib/mobile-auth.ts:10-11,20-38,61-70` (15m/30d + watermark); `dio_client.dart:39-48` (no header/body logging); clear on logout | closed |
| T-18-05 | Denial of service | Auth interceptor refresh loop | medium | mitigate | `auth_interceptor.dart:21-22,81-148` — `_isRefreshing` gate + waiting queue + finally reset | closed |
| T-18-06 | Elevation of privilege | Biometric bypass | high | mitigate | `enforceBiometrics:false` with passcode fallback; cancel/fail → `clearAll` + `onLockedOut`; watermark revocation on password change | closed |
| T-18-SC | Supply chain | secure_storage/dio/app_links/riverpod | high | mitigate | Package Legitimacy Audit OK in `18-RESEARCH.md:121-138`; versions in `mobile/pubspec.yaml` | closed |
| T-18-07 | Spoofing | Login endpoint | high | mitigate | `login/route.ts:13-16,33-39,47-65` — Zod, rate limit, dummy verify; Argon2id in `lib/password.ts:12-18` | closed |
| T-18-08 | Tampering | JWT refresh | critical | mitigate | `lib/mobile-auth.ts:34-38,79-103` — watermark bump + typ/refresh verification; `refresh/route.ts:26-35` | closed |
| T-18-09 | Repudiation | Auth actions | medium | mitigate | Same structured `logger.info({route,userId,outcome})` across all six backend routes | closed |
| T-18-10 | Information disclosure | Error responses | low | mitigate | Generic codes (`invalid_credentials`, `internal`, `invalid_request`); allowlist in `auth_notifier.dart:16-27` | closed |
| T-18-11 | Denial of service | Registration spam | medium | mitigate | `register/route.ts:39-45,53,65` + `lib/auth-rate-limit.ts:185-186` | closed |
| T-18-12 | Elevation of privilege | Telegram nonce | high | mitigate | `lib/telegram-mobile-nonce.ts:22-29` (16 bytes/10min), `:50-84` (single-winner, re-aim rejected) | closed |
| T-18-13 | Tampering | Refresh token reuse | high | mitigate | `lib/mobile-auth.ts:28-38,84-98` — rotation + watermark + `typ=refresh` | closed |
| T-18-14 | Spoofing | Login form | medium | mitigate | `auth_form.dart:52-110` (email regex, min-8) + backend Zod | closed |
| T-18-15 | Tampering | JWT in memory | medium | mitigate | `lib/mobile-auth.ts:10,20-32`; `dio_client.dart:39-48`; `auth_notifier.dart:268-272` | closed |
| T-18-16 | Repudiation | User actions | low | accept | Logging mitigation is present (T-18-03/T-18-09); `accept` disposition required an Accepted-Risks entry — see AR-18-01 below | closed (accepted) |
| T-18-17 | Information disclosure | Error messages | low | mitigate | Frozen allowlist in `auth_notifier.dart:16-27`; no raw exception text in UI | closed |
| T-18-18 | Denial of service | Form spam | low | mitigate | `auth_form.dart:128,159,200,252` — submit disabled while loading | closed |
| T-18-19 | Elevation of privilege | Deep link hijack | medium | mitigate | Canonical `nonce_` prefix in `deep_link_handler.dart:129-149`; provider refuses cabinet-bound rows and re-aim | closed |
| T-18-20 | Spoofing | Biometric bypass | medium | mitigate | `secure_storage.dart:32-43` — biometric options, `requireBiometricsPerOperation`, `AccessControlFlag.userPresence` | closed |

*Status: closed · open · open — below `block_on` threshold (non-blocking)*
*Severity: critical > high > medium > low — only open threats at or above ASVS L1 `high` count toward `threats_open`*

---

## Unregistered Flags (non-blocking, mitigations verified)

| Flag | Source | Verification |
|------|--------|--------------|
| `auth_bypass` | `18-03-SUMMARY.md:177` (router.dart) | Not modeled in PLAN register; mitigation verified present — `mobile/lib/app/router.dart:45-74` reads `authNotifierProvider` directly (F5/G-18-3 fix); 6/6 router regression tests green. |
| `credential_exposure` | `18-03-SUMMARY.md:178` (login/register screens) | Not modeled in PLAN register; no password in any logger call; `auth_notifier.dart:165,208` logs email only and uses allowlisted notices (F4/G-18-4); `dio_client.dart:39-48` disables header/body logging. |

---

## Accepted Risks Log

| Risk ID | Threat Ref | Rationale | Accepted By | Date |
|---------|------------|-----------|-------------|------|
| AR-18-01 | T-18-16 | User actions are already covered by the structured logging implemented for T-18-03/T-18-09; the PLAN disposition `accept` is now documented here. Low severity, non-blocking. | gsd-security-auditor verdict + orchestrator | 2026-11-30 |

---

## Security Audit Trail

| Audit Date | Threats Total | Closed | Open | Run By |
|------------|---------------|--------|------|--------|
| 2026-11-30 | 21 (20 numbered + T-18-SC, deduplicated from 7 plans) | 21 | 0 | gsd-security-auditor |

---

## Sign-Off

- [x] All threats have a disposition (mitigate / accept / transfer)
- [x] Accepted risks documented in Accepted Risks Log
- [x] `threats_open: 0` confirmed
- [x] `status: verified` set in frontmatter

**Approval:** verified 2026-11-30
