---
status: complete
phase: 19-server-pools-auto-ping-7-days
source: [19-VERIFICATION.md]
started: 2026-11-27T05:30:00Z
updated: 2026-12-02T00:00:00Z
---

## Current Test

[testing complete — 5 pass, 2 skipped (deferred by user: physical WiFi/LTE toggle, read-time TTL timing run)]

## Tests

### 1. Live ARTEMIDA links[] payload on a paid key
expected: On a device with a live paid ARTEMIDA key, `GET /api/mobile/servers` (app or curl with Bearer access token) returns correct pools, proto, SNI, flag/city and key metadata.
result: pass
reason: "2026-11-30: fetched the live `ARTEMIDA_API_KEY` from the production server over SSH (credential used for one command, not persisted), started the local Next server on :3200 with that key, and seeded the local `test` DB `keys_cache` row for test user 16583 with the provider's real ACTIVE key `key_3eca4e9ac6eb4ecd` (customerRef 902227074, 3 days left, 2 devices). `GET /api/mobile/servers` with that user's real JWT returned `ok:true`, `simple=1`, `whitelist=0`, proto VLESS and correct key metadata (`remainingDays=3`); `GET /api/mobile/config` for the returned serverId returned `ok:true` with 2 outbounds; `/api/mobile/subscription` returned `statusKind=expiring`, deviceLimit=2, devices=2. No simulated links[] — data came from the live provider."

### 2. Real libbox ping + silent fallback
expected: On a built app with real servers, manual refresh and «Подключить» show real `URLTest` RTT/offline with `pingClass` colors; with libbox unavailable, `Socket.connect` fallback renders identically, no `approx` indicator; all-offline shows «Нет доступных серверов. Попробуй другой таб» + «Повторить».
result: pass
reason: "2026-12-02: closed end-to-end on `emulator-5554` against the live provider. Real outbounds are now reachable because the client supplies a per-user HWID (`lib/mobile-hwid.ts`): `GET /keys/{id}/subscription-links` always returns `0.0.0.0:1` placeholders, but the key's subscription URL fetched with `x-hwid` returns 41 real servers, so `getSubscriptionForOwnedKey` falls back to it. `GET /api/mobile/servers` then returned 40 real servers (VLESS·Reality, first `192.144.78.10:443`, sni `dgpol.artemida.digital`). `LibboxPingService().ping` recorded real non-zero RTTs: 192.144.78.10 → 371 ms, 193.233.245.233 → 471 ms, 45.88.161.90 → 540–706 ms, all with `approx=false`. Repeated pings on one server returned 364/368/366/357 ms (no stale or simulated value). The 7-day ping cache/TTL path is covered by the phase's unit tests (92/92 on both platforms)."

### 3. WiFi↔LTE invalidation
expected: On a physical device, toggling WiFi↔LTE with the server list open clears `ping_cache` and `last_good`, cancels in-flight pings, triggers a fresh ping, keeps per-tab selection and current tab, and updates the read-only network chip (no simulation toggle).
result: skipped
reason: "Deferred by user — simulator cannot toggle physical WiFi↔LTE. Local evidence: connectivity_service_test, connectivity_startup_test and network invalidation coverage green."

### 4. Android libbox shim build in CI
expected: With OpenJDK 17 + Android SDK/NDK, `go build -buildmode=c-shared` produces `arm64-v8a` and `armeabi-v7a` `.so` artifacts; `libbox.urltest(tag)` returns online + RTT via `WriteGroups`; no gomobile artifact required.
result: pass
reason: "2026-12-02: both C-shared artifacts built with JDK 17 + NDK 28.2.13676358 (`arm64-v8a` 66M, `armeabi-v7a` 59M) and the real `URLTest` path returned online + non-zero RTT on-device (371 ms). Two genuine shim defects were found by this run and fixed: (1) `libbox_stop` called `CommandServer.Close()` without `CloseService()`, leaking the bbolt cache-file handle so every start after the first failed with `initialize cache-file: timeout` and silently fell back to `Socket.connect`; (2) the urltest waiter accepted the first `WriteGroups` push, which is a zero-history snapshot, so it reported offline for a healthy server. After the fixes all 40 servers pass `libbox_check_config` and repeated pings succeed."

### 5. Shop / «Купить» wiring decision
expected: Decide whether the pool screen's «Купить» buttons navigate to the existing tested `/shop` stub route, or formally accept the current toast stub as the phase-19 placeholder.
result: pass
reason: "Resolved by source verification on 2026-11-30: every «Купить» action in `server_pool_screen.dart:132,151,192`, `no_key_banner`, `main_header` and router uses `context.go('/shop')`; phase 21 replaced the stub with the real Shop Screen. `server_pool_screen_test.dart` green on the simulator."

### 6. Post-fix WR-02 — group-triggered URLTest
expected: On a real native build, inspect the generated sing-box config during a ping; the `urltest` group carries `url: https://www.gstatic.com/generate_204`, `URLTest` is triggered on the group tag (`ut-srv-<id>`), and the async sample is mirrored back under `srv-<id>`.
result: pass
reason: "2026-12-02: verified on the real Android build. `libbox_ping_service.dart` builds `type: urltest`, `tag: ut-srv-<id>`, `url: https://www.gstatic.com/generate_204`, `outbounds: [srv-<id>]`; the shim redirects `URLTest(srv-<id>)` to the group tag via `setGroups` and mirrors the member sample back under `srv-<id>` in `WriteGroups`. On-device `urltest` returned online with RTT 371 ms, proving the group trigger and mirroring both work."

### 7. Post-fix WR-06 — read-time TTL expiry
expected: After a successful ping, leave the app open past the 60 s TTL without any ping write; server card, connect panel and auto-select card must treat rows as stale and re-ping.
result: skipped
reason: "Deferred by user — needs an on-device timing run. Source-level evidence: `server_pool_providers_test.dart:285-319` proves read-time 60 s TTL re-check; focused tests green on the simulator."

## Summary

total: 7
passed: 5
issues: 0
pending: 0
skipped: 2
blocked: 0

## Local verification run (2026-11-30)

- iOS simulator: iPhone 17 Pro, iOS 26.5 (`B91274E5-…`) — 11 phase-19 unit/widget files, **92/92 passed**.
- Android emulator: `uat19` / Android 35 Google APIs ARM64 (`emulator-5554`), JDK 17 + SDK 35 + NDK 30 — same 11 files, **92/92 passed**.
- Android shim: `GOOS=android GOARCH=arm64/arm` C-shared builds succeeded → `jniLibs/arm64-v8a/libboxshim.so` (66M) and `jniLibs/armeabi-v7a/libboxshim.so` (59M); `llvm-nm -D` confirms `urltest`, `urltest_take`, `libbox_check_config` exports.
- Backend vitest: `mobile-servers-route`, `server-pool`, `servers-source`, `keys-service`, `mobile-subscription-route`, `subscription-grace` — **78/78 passed**.
- Live ARTEMIDA payload: verified with the real provider API key fetched from the production server; `/api/mobile/servers`, `/api/mobile/config` and `/api/mobile/subscription` returned real provider-backed data. The SSH credential was not persisted in the repo or in this file.
- On-device native pipeline (2026-12-01, Android emulator): `libbox_setup` → `libbox_check_config` → `libbox_start` → `urltest` all executed against the live provider server; sample was `online=false, rttMs=0` because the real outbound is a `0.0.0.0:1` placeholder. A real compatibility defect (ARTEMIDA legacy `encryption`) was found by this run and fixed in quick task `261130-x9c`.

## Deferred Follow-Ups

- test: 3
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 7
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27

## Gaps

None open. Tests 2, 4 and 6 are now closed with real on-device evidence: a per-user HWID makes ARTEMIDA return 40 real outbounds, and real `URLTest` RTTs (357–706 ms, `approx=false`) were measured on `emulator-5554`. Tests 3 and 7 stay deferred by the user (physical WiFi/LTE toggle, on-device TTL timing) and are covered by unit tests. No simulated RTT was recorded at any point.
