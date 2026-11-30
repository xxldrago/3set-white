---
status: complete
phase: 19-server-pools-auto-ping-7-days
source: [19-VERIFICATION.md]
started: 2026-11-27T05:30:00Z
updated: 2026-11-30T12:29:44Z
---

## Current Test

[testing complete — 1 pass (local emulator/unit coverage), 6 deferred on live key / native device]

## Tests

### 1. Live ARTEMIDA links[] payload on a paid key
expected: On a device with a live paid ARTEMIDA key, `GET /api/mobile/servers` (app or curl with Bearer access token) returns correct pools, proto, SNI, flag/city and key metadata.
result: skipped
reason: "Deferred by user — no live paid ARTEMIDA key available. Backend is mocked in vitest; 78/78 relevant backend tests passed locally."

### 2. Real libbox ping + silent fallback
expected: On a built app with real servers, manual refresh and «Подключить» show real `URLTest` RTT/offline with `pingClass` colors; with libbox unavailable, `Socket.connect` fallback renders identically, no `approx` indicator; all-offline shows «Нет доступных серверов. Попробуй другой таб» + «Повторить».
result: skipped
reason: "Deferred by user — needs a native build with libbox. Local evidence on iPhone 17 Pro simulator: libbox_ping_service_test, socket_ping_service_test, ping_repository_test, server_pool_screen_test all green (92/92 phase-19 Flutter tests); real native RTT still unverified."

### 3. WiFi↔LTE invalidation
expected: On a physical device, toggling WiFi↔LTE with the server list open clears `ping_cache` and `last_good`, cancels in-flight pings, triggers a fresh ping, keeps per-tab selection and current tab, and updates the read-only network chip (no simulation toggle).
result: skipped
reason: "Deferred by user — simulator cannot toggle physical WiFi↔LTE. Local evidence: connectivity_service_test, connectivity_startup_test and network invalidation coverage green."

### 4. Android libbox shim build in CI
expected: With OpenJDK 17 + Android SDK/NDK, `go build -buildmode=c-shared` produces `arm64-v8a` and `armeabi-v7a` `.so` artifacts; `libbox.urltest(tag)` returns online + RTT via `WriteGroups`; no gomobile artifact required.
result: skipped
reason: "Partially verified 2026-11-30: JDK 17 + Android SDK 35 + NDK 30 installed, AVD `uat19` booted (emulator-5554), and both C-shared artifacts built with the locked tags — arm64-v8a/libboxshim.so (66M) and armeabi-v7a/libboxshim.so (59M), with exported `urltest`/`urltest_take`/`libbox_check_config` symbols; 92/92 phase-19 Flutter tests green on the Android emulator. Still skipped because no real ARTEMIDA-backed server was available to call `libbox.urltest(tag)` through WriteGroups on-device."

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
passed: 1
issues: 0
pending: 0
skipped: 6
blocked: 0

## Local verification run (2026-11-30)

- iOS simulator: iPhone 17 Pro, iOS 26.5 (`B91274E5-…`) — 11 phase-19 unit/widget files, **92/92 passed**.
- Android emulator: `uat19` / Android 35 Google APIs ARM64 (`emulator-5554`), JDK 17 + SDK 35 + NDK 30 — same 11 files, **92/92 passed**.
- Android shim: `GOOS=android GOARCH=arm64/arm` C-shared builds succeeded → `jniLibs/arm64-v8a/libboxshim.so` (66M) and `jniLibs/armeabi-v7a/libboxshim.so` (59M); `llvm-nm -D` confirms `urltest`, `urltest_take`, `libbox_check_config` exports.
- Backend vitest: `mobile-servers-route`, `server-pool`, `servers-source`, `keys-service`, `mobile-subscription-route`, `subscription-grace` — **78/78 passed**.
- Live ARTEMIDA payload and on-device `urltest` RTT remain external — local `ARTEMIDA_API_KEY` is the dummy `test` value; nothing was simulated.

## Deferred Follow-Ups

- test: 1
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 2
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 3
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 4
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 6
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27
- test: 7
  idea: "Deferred by user — will be tested later"
  deferred_at: 2026-11-27

## Gaps

No new gaps. One decision item (test 5) was closed by source verification; the remaining six are external prerequisites, not product defects.
