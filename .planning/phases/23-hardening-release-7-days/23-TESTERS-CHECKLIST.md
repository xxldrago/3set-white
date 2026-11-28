# Phase 23 — Internal Testing Checklist (23.10)

**Status:** BLOCKED — requires real testers and store access supplied by the owner
**Mode:** manual-only, on real devices with a live tunnel. No simulation, no fabricated data.

> This artifact deliberately contains **no** tester names, email addresses, account
> identifiers, device identifiers, screenshots, feedback, sign-offs, or a "no P0 bugs"
> result. Every external step stays **BLOCKED** until the owner provides real people
> and distribution access. Nothing here asserts that testing was performed.

---

## Tester slots — exactly five, all empty (3 Android / 2 iOS)

| # | Platform | Tester | Account | Device / ID | Build | Status |
|---|----------|--------|---------|-------------|-------|--------|
| 1 | Android | — | — | — | — | BLOCKED (owner supplies tester) |
| 2 | Android | — | — | — | — | BLOCKED (owner supplies tester) |
| 3 | Android | — | — | — | — | BLOCKED (owner supplies tester) |
| 4 | iOS | — | — | — | — | BLOCKED (owner supplies tester + TestFlight access) |
| 5 | iOS | — | — | — | — | BLOCKED (owner supplies tester + TestFlight access) |

A dash is an intentionally empty field, not a placeholder identity.

---

## Manual UAT areas to exercise (inherited + phase-23)

Every item below is **BLOCKED** until a real tester runs it on a real device. Only real
observed transitions count; a simulated captive portal, fake `302`, faked DNS-leak
result, synthetic payment or invented crash event is not acceptable evidence.

### 1. Auth / deep link / biometric resume
- [ ] Telegram deep link → nonce → authenticated session → biometric resume on app restore. — **BLOCKED**
- [ ] Session restore after restart; logout clears the biometric-scoped session. — **BLOCKED**

### 2. Server pool selection and ping
- [ ] Two tabs (Простой VPN / Обход белых списков), real server list from the backend, quick last-good then full ping, cache TTL and network-change invalidation. — **BLOCKED**
- [ ] Device-only checks inherited from phases 19–20 (real IP/traffic through the tunnel, DNS-leak behaviour) remain manual-only. — **BLOCKED**

### 3. VPN connect / disconnect with the always-on kill switch
- [ ] Connect → real tunnel up → disconnect → idle; kill switch stays always-on with no toggle, no bypass and no stale UI state. — **BLOCKED**
- [ ] Network change while connected: real reconnect with one RU notice, no flapping. — **BLOCKED**

### 4. Shop / purchase with real server-quoted amounts
- [ ] Terms, device stepper, promo preview and live summary show amounts quoted by the server; real payment leads to a provisioned key. — **BLOCKED**
- [ ] No client-assembled config, no second key issuer, no client call to ARTEMIDA — verify by observing the real flow, not by assuming. — **BLOCKED**

### 5. New captive-portal and privacy-link flows
- [ ] On a real captive Wi-Fi, the real `generate_204` probe sees `302` → http:// → disconnect to idle with «Авторизуйтесь в Wi-Fi» and a working «Повторить»; no auto-reconnect. — **BLOCKED**
- [ ] In-app privacy link opens `https://3set.online/privacy`; fixed RU failure copy when it cannot open. — **BLOCKED**

---

## External blockers (all BLOCKED — owner action required)

| Item | Status | What is needed from the owner |
|------|--------|-------------------------------|
| Recruit 3 Android + 2 iOS real testers | BLOCKED | Names/accounts and consent; nothing is invented here. |
| Android distribution (Play Internal) | BLOCKED | Play Console access, service-account JSON, upload keystore, release signing sign-off. |
| iOS distribution (TestFlight) | BLOCKED | App Store credentials and approval of the packet-tunnel entitlement (Phase 20 D-07). |
| Collect feedback / results / sign-off | BLOCKED | Real reports from the five testers; no result is pre-filled. |
| "No P0 bugs" determination | BLOCKED | Only the owner may conclude this after real UAT — no such claim is made here. |

---

## Sign-off

Not filled. No tester signature, date, verdict, or bug count is recorded in this artifact.

*Manual artifact only — no store API call, no build execution, no simulated result.*
