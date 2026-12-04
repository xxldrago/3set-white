---
phase: 23-hardening-release-7-days
status: not-run
closes: [24, 27, 28, 30, 33]
owner_confirmations:
  - "2026-12-04: the additive battery-exemption request on VpnService.kt / com.u3set.mobile/vpn (method requestIgnoreBatteryOptimizations) is accepted as intentional (closes WINDOWS 48)"
started:
updated: 2026-12-04
---

# One-run device UAT (closes WINDOWS 24 / 27 / 28 / 30 / 33)

One Android run (arm64 release APK, real tunnel) + one iOS run (signed, entitlement-approved build) is enough to close the five open `unrun-verify` rows. Nothing here has been executed yet: every `result:` below must be filled from real output, never from expectation.

**Do not** paste provider text, subscription links, tokens, configs or fds into this file — only stable codes, state names, byte counters and command output without secrets.

## 0. Prerequisites

Android host:

- JDK 17: `export JAVA_HOME=/opt/homebrew/opt/openjdk@17` (AGP 9.3.1 needs 17, not 21).
- Android SDK 37 + build-tools 36.0.0, NDK 28.2.13676358.
- Release signing in env only: `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` (optional `ANDROID_KEYSTORE_TYPE`).
- HS256-able test account + a live paid ARTEMIDA key (the emulator run used user 16583 / `key_3eca4e9ac6eb4ecd`).
- Release blocks cleartext, so the backend must be reachable over HTTPS: stub BFF on `127.0.0.1:4488` + `cloudflared tunnel --url http://127.0.0.1:4488 --protocol http2`, then build with `--dart-define=API_BASE_URL=https://<tunnel-host>`.

iOS host:

- Apple **approved** `com.apple.developer.networking.networkextension = packet-tunnel-provider` on the App ID (already declared in `ios/Runner/Runner.entitlements`), plus a provisioning profile that carries it for both Runner and PacketTunnel.
- Xcode 26.x, a real device on iOS 15+, `ios/PacketTunnel` embedded in `Runner.xcodeproj` (target "PacketTunnel", `com.apple.networkextension.packet-tunnel` extension point per `ios/PacketTunnel/Info.plist`).

## 1. Android build (closes 24a, 27a)

| # | Step | Expected |
|---|------|----------|
| A1 | `cd mobile && adb devices -l` | exactly one device, `device` state (not `unauthorized`); note the serial in `UAT_ANDROID_SERIAL` |
| A2 | `adb shell getprop ro.product.cpu.abi` | `arm64-v8a` (repeat the run on `armeabi-v7a` only if such a device exists) |
| A3 | `bash native/libbox_shim/build.sh` | exits 0; `ls -l android/app/src/main/jniLibs/*/libboxshim.so` shows `arm64-v8a` (and `armeabi-v7a` if the script builds both) |
| A4 | `llvm-nm -D android/app/src/main/jniLibs/arm64-v8a/libboxshim.so \| grep -E "urltest\|libbox_check_config\|start_with_tun"` | all three symbols exported (the CI job `flutter build appbundle --release` already proves the build; this proves the artifact on *this* machine) |
| A5 | `flutter build apk --release --target-platform android-arm64 --dart-define=API_BASE_URL=https://<tunnel-host>` | `build/app/outputs/flutter-apk/app-release.apk` written, no `MissingPluginException`, R8 on |
| A6 | `apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk \| grep -i "CN="` | **not** `CN=Android Debug` — a real release certificate (WINDOWS 42 preflight depends on this) |
| A7 | `adb install -r build/app/outputs/flutter-apk/app-release.apk` | `Success` |

## 2. Android tunnel, fd, counters (closes 24b, 33)

| # | Step | Expected | Evidence |
|---|------|----------|----------|
| B1 | Before connecting, open `https://api.ipify.org` in the device browser and note the address | carrier/Wi-Fi address, e.g. `X` | note `X` |
| B2 | `adb logcat -c` then in the app: login → pick a real server → «Подключить» | state goes `connecting` → `connected`; nothing red | `adb logcat -d > /tmp/uat-android.log` |
| B3 | `adb shell ip -o addr show tun0` | `172.18.0.1/30` and `fdfe:dcba:9876::1/126` on `tun0` — the OS fd really became a TUN interface (24b) | paste the two lines |
| B4 | `adb shell ip route \| grep -E "default\|0.0.0.0/0"`, `adb shell ip -6 route \| grep "::/0"` | default route through `tun0` and a `::/0` route — kill switch shape (27) | paste lines |
| B5 | `adb shell dumpsys connectivity \| grep -iE "VPN\|tun0"` | one VPN network with `tun0`, no duplicate/stale session | paste the VPN block only |
| B6 | Connected panel: IP cell | equals the provider exit IP and **differs from `X`** — real IP through the tunnel (33) | screenshot of the panel |
| B7 | Download ~20 MB in the device browser | panel ↓ rises within 1 s ticks, ↑ > 0, never «—» | two screenshots 10 s apart |
| B8 | `adb shell cat /proc/net/dev \| grep tun0` twice, 10 s apart | RX/TX bytes both grow; the app labels match `formatMb` rounding | paste both lines |
| B9 | `adb logcat -d \| grep -iE "(^|[^a-z])fd[ =:][0-9]+"` | **empty** — the fd never reaches logs (24b privacy invariant) | paste "no output" |
| B10 | `adb logcat -d -s flutter:* \| grep -c "approx"` | `0` — no silent fallback marker while real `URLTest` ran | paste count |

## 3. Android cancel / revoke / notification / kill switch (closes 27, 30)

| # | Step | Expected | Evidence |
|---|------|----------|----------|
| C1 | Tap «Подключить» then «Отмена» within ~1 s (before connected) | state ends at `idle` **only after** the native stop returns; `adb shell ip -o addr show tun0` is empty afterwards; no `core_stopped` (that would mean a fake crash) | log tail + empty `ip addr` |
| C2 | Reconnect, then `adb shell am start -a android.settings.VPN_SETTINGS` → the 3set entry → «Отключить» (this calls `onRevoke`) | «Нужно разрешение VPN» with «Повторить»; `tun0` gone; no orphan session in `dumpsys connectivity` | screenshot + command output |
| C3 | Reconnect and wait for the notification «VPN активен · 3set» | ongoing, not swipeable, exactly one action «Отключить» | screenshot |
| C4 | Tap «Отключить» in the notification | `disconnecting` → `idle`, notification removed, `tun0` gone, **no** «VPN остановлен, попробуйте снова» toast (that copy belongs to `core_stopped` only) | screenshot + log tail |
| C5 | While connected: `adb shell ip route get 8.8.8.8` | `dev tun0` — no off-tunnel default route | paste line |
| C6 | After C4: `adb shell ip route get 8.8.8.8` | `dev wlan0`/`rmnet_*` — no leftover `tun0` reference | paste line |
| C7 | Optional (does not close a new row): profile → «Оптимизация батареи» → OS dialog appears once, no second dialog on retap | one dialog per attempt; returns `granted`/`requested`/`unavailable` only | screenshot |

## 4. iOS build, tunnel, kill switch (closes 28)

| # | Step | Expected | Evidence |
|---|------|----------|----------|
| D1 | `cd mobile && flutter build ipa --release --dart-define=API_BASE_URL=https://<host>` (or Archive in Xcode with the NE profile) | Runner **and** PacketTunnel signed; no `requires a provisioning profile` error. If signing fails, stop here and record `iOS_ENTITLEMENT_APPROVED=no` — do not fake a pass | build log tail |
| D2 | Install via Xcode/TestFlight, `Window → Devices and Simulators → Open Console`, filter `PacketTunnel` | tunnel starts, `setTunnelNetworkSettings` completes, no `NEVPNErrorDomain` | console excerpt |
| D3 | In app: pick server → connect; then `log stream --predicate 'process == "PacketTunnel"' --style compact` for 60 s | IPv4+IPv6 settings applied, `includedRoutes` `0.0.0.0/0` + `::/0`, DNS server list contains only `172.18.0.2` | saved log |
| D4 | Toggle Wi-Fi off (LTE only) with the tunnel up | `NEOnDemandRuleConnect` reinstalls the tunnel; app returns to `connected` without a manual tap | screen recording/screenshot |
| D5 | While connected: open a non-VPN-checking site and `https://api.ipify.org` in Safari | provider exit IP, not the carrier IP; no page load fails | screenshot |
| D6 | Disconnect from the app | tunnel stops, no `tun` interface left, no crash (`PacketTunnel` process ends cleanly) | console tail |
| D7 | If the fd handoff uses private KVC (`value(forKey:)` on the flow/provider), record it as a **risk**, not as a pass — D-07 keeps it `[ASSUMED]` | explicit note, no workaround added | note |

## 5. What each step closes

| WINDOWS | Closes when |
|---|---|
| 24 | A3+A4 (artifacts on this machine), B3 (real OS TUN fd), B7+B8 (live counters), B9 (no fd in logs) |
| 27 | A5+A7 (on-device native build), C3+C4 (notification lifecycle), C2 (revoke), B4+C5+C6 (kill switch shape, no bypass/no orphan) |
| 28 | D1 (signed embedded extension), D2+D3 (tunnel + settings), D4 (OnDemand kill switch), D6 (clean stop) |
| 30 | C1 (cancel stops natively before idle), C2/C4 (disconnect paths) |
| 33 | B1+B6 (real IP through tunnel), B7+B8 (1 Hz counters), B10 (no silent fallback) |

## 6. Result log

Fill one row per test with the real outcome and the evidence command/screenshot; then run `gsd-tools windows fixed <id>` for every row whose evidence is complete.

| test | id | result (pass/fail/skip) | evidence | notes |
|------|----|--------------------------|----------|-------|
| A3–A4 | 24 |  |  |  |
| B3 / B7 / B8 / B9 | 24 |  |  |  |
| A5 / A7 | 27 |  |  |  |
| C3 / C4 | 27 |  |  |  |
| C2 / B4 / C5 / C6 | 27 |  |  |  |
| D1–D6 | 28 |  |  |  |
| C1 / C2 / C4 | 30 |  |  |  |
| B1 / B6 / B7 / B8 / B10 | 33 |  |  |  |

## 7. Out of scope for this run

- `23-UAT` #1 DNS-leak test on `dnsleaktest.com`, #4 real captive portal, #7 battery drain `<2%/h` (NFR-04) and #8 crash-SDK legitimacy — separate human gates.
- `20-UAT` #4 real WiFi↔LTE toggle is covered only on a physical SIM change; the emulator can't toggle radios.
- Any provider/store/legal sign-off (`WINDOWS` 41–45, 47) is not a device test.
