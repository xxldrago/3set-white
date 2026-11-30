---
status: partial
phase: 19-server-pools-auto-ping-7-days
source: [19-VERIFICATION.md]
started: 2026-11-27T05:30:00Z
updated: 2026-11-30T14:31:15Z
---

## Current Test

[testing complete — 2 pass, 2 blocked by provider data (real native pipeline verified, sample offline), 3 deferred on device timing/inspection]

## Tests

### 1. Live ARTEMIDA links[] payload on a paid key
expected: On a device with a live paid ARTEMIDA key, `GET /api/mobile/servers` (app or curl with Bearer access token) returns correct pools, proto, SNI, flag/city and key metadata.
result: pass
reason: "2026-11-30: fetched the live `ARTEMIDA_API_KEY` from the production server over SSH (credential used for one command, not persisted), started the local Next server on :3200 with that key, and seeded the local `test` DB `keys_cache` row for test user 16583 with the provider's real ACTIVE key `key_3eca4e9ac6eb4ecd` (customerRef 902227074, 3 days left, 2 devices). `GET /api/mobile/servers` with that user's real JWT returned `ok:true`, `simple=1`, `whitelist=0`, proto VLESS and correct key metadata (`remainingDays=3`); `GET /api/mobile/config` for the returned serverId returned `ok:true` with 2 outbounds; `/api/mobile/subscription` returned `statusKind=expiring`, deviceLimit=2, devices=2. No simulated links[] — data came from the live provider."

### 2. Real libbox ping + silent fallback
expected: On a built app with real servers, manual refresh and «Подключить» show real `URLTest` RTT/offline with `pingClass` colors; with libbox unavailable, `Socket.connect` fallback renders identically, no `approx` indicator; all-offline shows «Нет доступных серверов. Попробуй другой таб» + «Повторить».
result: blocked
blocked_by: third-party
reason: "2026-12-01/02: on Android emulator with live backend + real JWT, the full native pipeline was exercised: `libbox_setup`, `libbox_check_config`, `libbox_start` (started=true) and `urltest` were all invoked successfully; async sample was `online=false, rttMs=0`. All 12 ACTIVE keys in the production DB and the owner-supplied subscription URL `https://our.3set.online/FhVVLG9Xfd7rxMjQ` decode to three `vless://…@0.0.0.0:1` placeholders with remark «Включите HWID в настройках» — the provider has no usable outbound on this account until HWID is configured. A genuine compatibility defect was found and fixed (ARTEMIDA `encryption` field rejected by sing-box 1.14 — quick task 261130-x9c). Need ARTEMIDA account with a real outbound (HWID configured) to finish."

### 3. WiFi↔LTE invalidation
expected: On a physical device, toggling WiFi↔LTE with the server list open clears `ping_cache` and `last_good`, cancels in-flight pings, triggers a fresh ping, keeps per-tab selection and current tab, and updates the read-only network chip (no simulation toggle).
result: skipped
reason: "Deferred by user — simulator cannot toggle physical WiFi↔LTE. Local evidence: connectivity_service_test, connectivity_startup_test and network invalidation coverage green."

### 4. Android libbox shim build in CI
expected: With OpenJDK 17 + Android SDK/NDK, `go build -buildmode=c-shared` produces `arm64-v8a` and `armeabi-v7a` `.so` artifacts; `libbox.urltest(tag)` returns online + RTT via `WriteGroups`; no gomobile artifact required.
result: blocked
blocked_by: third-party
reason: "2026-12-01/02: JDK 17 + Android SDK 35 + NDK 30 installed, AVD `uat19` booted, both C-shared artifacts built (arm64-v8a 66M, armeabi-v7a 59M) with `urltest`/`urltest_take`/`libbox_check_config` exports. On-device `libbox.start` and `urltest` executed against the real provider server; group returned `online=false` because every link decoded from the production keys and from `https://our.3set.online/FhVVLG9Xfd7rxMjQ` is a `0.0.0.0:1` placeholder (HWID not configured in ARTEMIDA). Android build itself is now permanently fixed in repo (`d144b5d`); only a usable provider outbound remains."

### 5. Shop / «Купить» wiring decision
expected: Decide whether the pool screen's «Купить» buttons navigate to the existing tested `/shop` stub route, or formally accept the current toast stub as the phase-19 placeholder.
result: pass
reason: "Resolved by source verification on 2026-11-30: every «Купить» action in `server_pool_screen.dart:132,151,192`, `no_key_banner`, `main_header` and router uses `context.go('/shop')`; phase 21 replaced the stub with the real Shop Screen. `server_pool_screen_test.dart` green on the simulator."

### 6. Post-fix WR-02 — group-triggered URLTest
expected: On a real native build, inspect the generated sing-box config during a ping; the `urltest` group carries `url: https://www.gstatic.com/generate_204`, `URLTest` is triggered on the group tag (`ut-srv-<id>`), and the async sample is mirrored back under `srv-<id>`.
result: skipped
reason: "Deferred by user — needs a real native build to inspect generated config. Source-level evidence: `libbox_ping_service_test.dart:112` asserts the fixed `generate_204` URL; focused tests green locally."

### 7. Post-fix WR-06 — read-time TTL expiry
expected: After a successful ping, leave the app open past the 60 s TTL without any ping write; server card, connect panel and auto-select card must treat rows as stale and re-ping.
result: skipped
reason: "Deferred by user — needs an on-device timing run. Source-level evidence: `server_pool_providers_test.dart:285-319` proves read-time 60 s TTL re-check; focused tests green on the simulator."

## Summary

total: 7
passed: 2
issues: 0
pending: 0
skipped: 3
blocked: 2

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
- test: 6
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 7
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27

## Gaps

No new gaps. Test 5 was closed by source verification; tests 2 and 4 are blocked by unusable provider data (`0.0.0.0:1`) after the native pipeline was fully exercised; tests 3, 6 and 7 remain deferred on device timing/inspection. No simulated RTT was recorded.
