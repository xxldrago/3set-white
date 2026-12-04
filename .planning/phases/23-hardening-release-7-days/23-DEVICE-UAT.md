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
- Pre-grant OS consent so the system VPN dialog cannot stall an automated run: `adb shell appops set com.u3set.mobile ACTIVATE_VPN allow` (otherwise accept the dialog once by hand — emulator run needed this).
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
| B3 | `adb shell 'ip -o addr show tun0 2>/dev/null || true'` | `172.18.0.1/30` and `fdfe:dcba:9876::1/126` on `tun0` — the OS fd really became a TUN interface (24b). A third `fe80::…/64` link-local line is normal, not a failure; with no tunnel the command exits 1 with `Device "tun0" does not exist.` on stderr | paste the lines |
| B4 | `adb shell 'ip route get 8.8.8.8'` and `adb shell dumpsys connectivity \| grep -oE "(0\.0\.0\.0/0\|::/0) -> [^ ]+ tun0"` | VPN defaults do **not** appear in `ip route`/`ip -6 route` (netd keeps them in a per-network table; `ip -6 route` prints nothing at all) — read them from `dumpsys`: `0.0.0.0/0 -> 0.0.0.0 tun0` and `::/0 -> :: tun0`; `ip route get 8.8.8.8` must say `dev tun0` (kill switch shape, 27) | paste lines |
| B5 | `adb shell 'dumpsys connectivity' \| grep -E "ni\\{VPN CONNECTED\|InterfaceName: tun0"` | exactly one `ni{VPN CONNECTED … extra: VPN:com.u3set.mobile}` and one `lp{{InterfaceName: tun0 …}}`, no duplicate/stale session. `grep -c "type: VPN"` returns `0` even with the VPN up (prints `NOT_VPN` otherwise) — do not use it | paste the two lines only |
| B6 | Connected panel: IP cell | equals the provider exit IP and **differs from `X`** — real IP through the tunnel (33) | screenshot of the panel |
| B7 | Download ~20 MB in the device browser | panel ↓ rises within 1 s ticks, ↑ > 0, never «—» | two screenshots 10 s apart |
| B8 | `adb shell cat /proc/net/dev \| grep tun0` twice, 10 s apart | RX/TX bytes both grow; the app labels match `formatMb` rounding | paste both lines |
| B9 | `adb logcat -d \| grep -iE "(^|[^a-z])fd[ =:][0-9]+"` | **empty** — the fd never reaches logs (24b privacy invariant) | paste "no output" |
| B10 | `adb logcat -d -s flutter:* \| grep -c "approx"` | `0` — no silent fallback marker while real `URLTest` ran | paste count |

## 3. Android cancel / revoke / notification / kill switch (closes 27, 30)

| # | Step | Expected | Evidence |
|---|------|----------|----------|
| C1 | Tap «Подключить», then within ~1 s tap the same button again while it reads «Подключение…» (there is no «Отмена» label — the busy button itself cancels) | state ends at `idle` **only after** the native stop returns, one toast «Подключение отменено»; `adb shell 'ip -o addr show tun0 2>/dev/null \|\| true'` is empty afterwards; no `core_stopped` (that would mean a fake crash) | log tail + empty `ip addr` |
| C2 | Reconnect, then `adb shell am start -a android.settings.VPN_SETTINGS` → entry «mobile» → confirmation «Отключить этот VPN?» → «Отключить» (this calls `onRevoke`; on an English-locale emulator the row is `Connected` and the dialog `Disconnect this VPN?`) | `idle` with the fixed toast «Нужно разрешение VPN» (+ «Повторить»); `adb shell 'ip -o addr show tun0 2>/dev/null \|\| true'` empty; `dumpsys connectivity` has no `ni{VPN CONNECTED` and no `InterfaceName: tun0` | screenshot + command output |
| C3 | Reconnect and wait for the notification «VPN активен · 3set»; confirm with `adb shell 'dumpsys notification --noredact' \| grep -E "3set-vpn\|VPN активен"` | channel `3set-vpn`, ongoing/not swipeable, exactly one action «Отключить» | screenshot + `dumpsys` lines |
| C4 | Expand the shade with `adb shell cmd statusbar expand-notifications`, tap «Отключить» in the notification | `disconnecting` → `idle`, notification removed, `tun0` gone, **no** «VPN остановлен, попробуйте снова» toast (that copy belongs to `core_stopped` only) | screenshot + log tail |
| C5 | While connected: `adb shell ip route get 8.8.8.8` | `dev tun0` — no off-tunnel default route | paste line |
| C6 | After C4: `adb shell ip route get 8.8.8.8` | `dev wlan0`/`rmnet_*` — no leftover `tun0` reference | paste line |
| C7 | Optional (does not close a new row): profile → «Оптимизация батареи» → OS dialog appears once, no second dialog on retap | one dialog per attempt; returns `granted`/`requested`/`unavailable` only | screenshot |
| C8 | Force a start failure (`config_invalid`, panel shows «Не удалось подготовить подключение») and check the OS state afterwards | no orphan tunnel: the failed start now runs the native stop before `error`, so `tun0` is gone and no `ni{VPN CONNECTED` 5 s after the banner (observed: `Established by com.u3set.mobile on tun0` at start, then `tun0` exit 1, `VPN CONNECTED` 0, notification 0) | `ip -o addr show tun0` + `dumpsys connectivity` + `dumpsys notification` |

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
| 30 | C1 (cancel stops natively before idle), C2/C4/C8 (every disconnect path, incl. a failed start, releases the OS tunnel) |
| 33 | B1+B6 (real IP through tunnel), B7+B8 (1 Hz counters), B10 (no silent fallback) |

## 6. Result log

Fill one row per test with the real outcome and the evidence command/screenshot; then run `gsd-tools windows fixed <id>` for every row whose evidence is complete.

Emulator dry-run notes (2026-12-04): B3–B5, C2, C3, C4, C5 and C6 were executed against a local stub `/config` on `10.0.2.2:4488`; a `direct` outbound could not dial under the full TUN (`entry: direct` looped, libbox start aborted), so the accepted config points its `socks` outbound at a local SOCKS5 server on `10.0.2.2:1080` — that reaches `connected` without a paid key, so C3/C4/C5/C6 have real evidence. B6–B8 (real exit IP and live counters through a paid server) and C1 still need a real key/server. The same run exposed and then closed C8 (orphan `tun0` after a failed start).

Real-key notes (2026-12-04, `debug` APK against `https://dash.3set.online`): the deployed backend still emits the pre-1.14 schema — a VLESS `encryption` field plus flat `tls.pbk`/`tls.shortId`/`tls.fingerprint`/`tls.serverName`/`tls.security`. `libbox` 1.14.4 rejects every one of them as an unknown field (`decode config: outbounds[1].tls.security: json: unknown field "security"`), so the client now rewrites them in `mobile/lib/core/vpn/legacy_config.dart` before both the ping probe and `bridge.start`. The proper fix is a backend deploy of `lib/server-pool.ts`, which already emits `tls.reality` + `tls.utls` (see `docs/DEPLOY.md`; this machine has no SSH key for `212.192.14.166`, so the deploy is still pending). One more observation: while the tunnel came up the app briefly showed the system ANR dialog («mobile isn't responding»), so the start path may be blocking the platform thread — not yet investigated.

| test | id | result (pass/fail/skip) | evidence | notes |
|------|----|--------------------------|----------|-------|
| A3–A4 | 24 |  |  |  |
| B3 / B7 / B8 / B9 | 24 |  |  |  |
| A5 / A7 | 27 |  |  |  |
| C3 / C4 | 27 | pass | **real key** (`dash.3set.online`, server `United Kingdom · VLESS · Reality`): config was rejected by 1.14 (`encryption`, flat `tls.pbk/shortId/fingerprint/serverName/security`); the client's new `legacy_config.dart` normaliser rewrote it, then `channel=3set-vpn`, `flags=ONGOING_EVENT|NO_CLEAR|FOREGROUND_SERVICE`, `actions=1`; shade «VPN активен · 3set» + «Отключить»; tap → `tun0` gone, `ni{VPN CONNECTED` 0, notification 0, panel «VPN выключен» + «Подключить», no «VPN остановлен» toast | stub run retained below as the no-key rehearsal; observed ANR («mobile isn't responding») while the tunnel came up, see Notes |
| C2 / B4 / C5 / C6 | 27 | pass (C2/B4/B5 emulator, C5/C6 stub) | C5: `ip route get 8.8.8.8` → `8.8.8.8 dev tun0 table 1021 src 172.18.0.1`; C6 after C4 → `8.8.8.8 via 10.0.2.2 dev wlan0 table 1016`; C2 → `tun0` gone, `ni{VPN CONNECTED` 0, «Нужно разрешение VPN» | B6/B7/B8 still need a real server exit |
| C3 / C4 / C5 / C6 | 27 | pass | **real key, stub-free**: C5 `8.8.8.8 dev tun0 table 1028 src 172.18.0.1`; notification `id=3001 channel=3set-vpn flags=ONGOING_EVENT|NO_CLEAR|FOREGROUND_SERVICE actions=1`, shade «VPN активен · 3set» + «Отключить»; C4 tap → `tun0` empty, `ni{VPN CONNECTED` 0, notification 0, C6 `8.8.8.8 via 10.0.2.2 dev wlan0 table 1016`, no `core_stopped`/«VPN остановлен» | `ping 8.8.8.8` from the shell still shows 100% loss (shell uid), so actual egress is not proven |
| C3 / C4 (no-key rehearsal) | 27 | pass | emulator + stub `/config` (`socks` outbound to a local SOCKS5 on `10.0.2.2:1080`): `channel=3set-vpn`, `flags=ONGOING_EVENT|NO_CLEAR|FOREGROUND_SERVICE`, `actions=1`; tap → `tun_exit=1`, notification 0, panel «VPN выключен» + «Подключить» | superseded by the real-key row above |
| D1–D6 | 28 |  |  |  |
| C1 / C2 / C4 | 30 |  |  |  |
| C8 (failed start releases `tun0`) | 27 | pass | emulator: `tun_exit=1`, `ni{VPN CONNECTED` 0, notification 0 after the `config_invalid` banner (native `Established by com.u3set.mobile on tun0` right before) | fixed in `connection_notifier._abortStart` + `vpn_bridge.stop`; `flutter test test/unit/core/vpn/` 81 passed |
| B1 / B6 / B7 / B8 / B10 | 33 |  |  |  |

## 7. Out of scope for this run

- `23-UAT` #1 DNS-leak test on `dnsleaktest.com`, #4 real captive portal, #7 battery drain `<2%/h` (NFR-04) and #8 crash-SDK legitimacy — separate human gates.
- `20-UAT` #4 real WiFi↔LTE toggle is covered only on a physical SIM change; the emulator can't toggle radios.
- Any provider/store/legal sign-off (`WINDOWS` 41–45, 47) is not a device test.

ANR investigation (2026-12-04): the blocking calls were the libbox FFI calls themselves. `LibboxPingCore.start` / `startWithTun` / `stop` ran `libbox_check_config`, `libbox_start` / `libbox_start_with_tun` and `libbox_stop` synchronously on the Flutter platform thread (inside the `_serialized(...).then` body), so bringing the Go core up stalled input dispatch long enough for the system ANR dialog («mobile isn't responding»). They now run on a short-lived worker isolate (`Isolate.run`); the native → platform protect hook stays armed from the platform isolate before the worker starts. `flutter analyze` (no error/warning) and `flutter test test/unit/core/ping test/unit/core/vpn` (131 passed) are green. After the fix the server picker reported «Сервер недоступен» for the whitelist auto-select and «Нет доступных серверов» on the plain tab, so a fresh `connected` run and the tun0 counter check are still pending.

Auto-select «Сервер недоступен» — offline evidence (2026-12-04), no device needed:
- The deployed backend really does return the pre-1.14 schema. Requesting `/api/mobile/config?serverId=d7c728d732310e50` with the live key returned `outbounds[1]` = `{type: vless, encryption: "none", tls: {enabled, security: "reality", serverName, fingerprint, pbk, shortId, utls: {enabled}}}`. Re-building sing-box 1.14.4 with the shim's own tags (`with_gvisor,with_quic,with_wireguard,with_utls,with_clash_api`) and running `libbox.CheckConfig` on it printed `REJECT: decode config: outbounds[1].encryption: json: unknown field "encryption"`; on the normalised config it printed `ACCEPT`.
- The same normalised outbound really carries traffic to that exact server: `sing-box run` (1.14.4, same tags) with a SOCKS inbound on 127.0.0.1 and the normalised `srv-d7c728732310e50` outbound fetched `https://www.gstatic.com/generate_204` with `204 0.75s` (`INFO outbound/vless[srv-d7c728732310e50]: outbound connection to www.gstatic.com:443`).
- The ping shape (direct + vless + `urltest` group with the fixed `generate_204` URL, DNS local, `route.final=direct`) also works: a harness replicating the shim (`libbox.Setup` + `NewCommandServer` + `NewCommandClient(CommandGroup, CommandStatus)` + `URLTest(memberTag)`) returned `URLTest err: <nil>` and a real sample `delay=388 / 428 ms`.
So neither the server nor the schema explains «Сервер недоступен» anymore: the remaining suspect is the app's own probe (the 800 ms quick timeout / core warm-up) and, most likely, a regression from the `Isolate.run` change — `libbox` start/URLTest seems to depend on the platform thread it was set up on, and the in-app ping stopped reporting live samples afterwards. The tun0 `ip -s link show` counters are still not captured: the screen stays on «Повторить», so no `connected` run was possible.

## 8. Long-lived worker isolate: live ping + real tun0 traffic (2026-12-05)

Root cause of the dead ping and the `start` crash: `Isolate.run` gave every call a fresh isolate, so `libbox_setup` ran again and URLTest lost its command client; worse, the native protect trampoline was created inside that throw-away isolate, so the Go dial goroutine hit `Cannot invoke native callback outside an isolate` (SIGABRT in `DartWorker`) at `libbox_start_with_tun`.

Fix (this run):
- `mobile/lib/core/ping/libbox_worker.dart` — one long-lived worker isolate owns `libbox_setup`, `libbox_check_config`, `libbox_start`, `libbox_start_with_tun`, `urltest`, `traffic` and `libbox_stop`, so the Go core never warms up twice and never blocks the platform thread.
- `mobile/lib/core/ping/libbox_core.dart` — thin async client of that worker (`LibboxPingCore` API unchanged). Socket protection is a `NativeCallable.listener` on the root isolate; it posts the fd, applies `VpnService.protect`, then answers `libbox_protect_complete(fd, ok)` so the dial waits at most `protectTimeout`.
- `LibboxVpnCore.startWithTun` wraps the async platform protect into that listener handshake.

Device evidence (emulator `emulator-5554`, `debug` APK, `--dart-define=API_BASE_URL=https://dash.3set.online`, signed in as `Xxldragon`):
- Live ping in auto-select, no `Isolate.run`: «Автовыбор · Лучший: 🌟Москва · VLESS · Reality · 147 мс», later samples «111 мс» and «448 мс» on the same screen — real URLTest samples, not «—».
- `Подключить` → no crash (`logcat -b crash` empty), `dumpsys connectivity` `ni{VPN CONNECTED` = 1, `id=3001 channel=3set-vpn actions=1`, panel «VPN активен» + «Отключить», `ip route get 8.8.8.8` → `8.8.8.8 dev tun0 table tun0 src 172.18.0.1`.
- Real traffic through `tun0` (`ip -s link show tun0`), before → after load (`ping -c 5 8.8.8.8` with 0% loss, a TCP connect via `nc` and an in-app ping refresh):
  - RX: `9067` bytes / `159` packets → `14099` bytes / `246` packets (+5032 B, +87 pkts)
  - TX: `13238` bytes / `206` packets → `20343` bytes / `332` packets (+7105 B, +126 pkts)
- Checks: `flutter analyze lib/core/ping lib/core/vpn` no error/warning; `flutter test test/unit/core/ping test/unit/core/vpn` 131 passed.

Final-build re-check (2026-12-05, `867c121`, diagnostics removed, fresh login): auto-select list shows live samples «Германия 2 | Gemini · VLESS · Reality 1 мс» (URLTest over the already-running service), `Подключить` → `ni{VPN CONNECTED` 1, `id=3001 channel=3set-vpn actions=1`, «VPN активен» + «Отключить», `logcat -b crash` empty. `ip -s link show tun0` before → after load (`ping -c 5 -W 2 8.8.8.8` 0% loss, `nc -z dash.3set.online 443` exit 0, in-app refresh): RX `8415` B / `149` pkts → `13455` B / `236` pkts; TX `12659` B / `195` pkts → `19651` B / `320` pkts.
