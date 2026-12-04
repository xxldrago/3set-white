---
status: resolved
trigger: "After a failed native start (config_invalid) tun0 and ni{VPN CONNECTED stay registered while the panel says «VPN выключен»; tapping «Отключить» in the notification only dismisses it."
created: 2026-12-04
updated: 2026-12-04
---

# Orphan OS tunnel after a failed VPN start

## Symptoms

- expected: a failed `bridge.start` leaves no OS tunnel — `ip -o addr show tun0` empty, no `ni{VPN CONNECTED`, notification gone.
- actual: `tun0` keeps `172.18.0.1/30` + `fdfe:dcba:9876::1/126`, `dumpsys connectivity` reports `ni{VPN CONNECTED` and `InterfaceName: tun0`, panel shows «VPN выключен» + «Не удалось подготовить подключение», notification «VPN активен · 3set» stays with «Отключить» that only dismisses it.
- errors: none in logcat teardown; the failure code is `config_invalid` (`VpnBridgeException` → «Не удалось подготовить подключение»).
- timeline: found during the phase-23 device UAT (23-DEVICE-UAT C8), present since the phase-23 notifier.
- repro: connect against a `/config` libbox rejects → error banner, then `adb shell 'ip -o addr show tun0'`.

## Evidence

- 2026-12-04: `adb shell 'ip -o addr show tun0'` → `172.18.0.1/30`, `fdfe:dcba:9876::1/126`, link-local `fe80::…` after the error banner.
- 2026-12-04: `dumpsys connectivity` → `NetworkAgentInfo{… ni{VPN CONNECTED …} … InterfaceName: tun0 …}`.
- 2026-12-04: notification action «Отключить» tapped → notification removed, `tun0` still present.
- 2026-12-04: OS revoke (Settings → VPN → Disconnect) → `tun0` gone, `VPN CONNECTED` 0.
- code: `ThreeSetVpnService.connectTunnel()` establishes the interface and returns the fd; `VpnBridge.start` then runs `_core.startWithTun`, and its failure reaches `_handleStartFailure`, which only sets `error` + toast.

## Eliminated

- hypothesis: the native service keeps the tunnel after a deliberate stop — eliminated: `ACTION_DISCONNECT`/`onRevoke` close the descriptor (`ip -o addr show tun0` exit 1).
- hypothesis: `bridge.stop()` fails because the core is not started — eliminated: `LibboxPingCore.stop()` returns early when bindings are null; the notifier simply never calls it.

## Current Focus

hypothesis: confirmed — `_startTunnel` never ran the native stop after `start` failed, so the OS interface registered by the native start survived the FSM `error`.
next_action: none — fix verified on the emulator (C8) and in the unit suite.

## Resolution

- root_cause: `VpnBridge.start` establishes the OS interface before `_core.startWithTun` validates the config; the failure branch (`_handleStartFailure`) only set `error` + toast and never called `bridge.stop()`, while `MethodChannelVpnBridge.stop()` also skipped the platform teardown when the core stop threw.
- fix: `ConnectionNotifier._abortStart` transitions through `disconnecting` (`start_failure_cleanup`), awaits `bridge.stop()` (best effort, code/toast still owned by the failed start) before `_handleStartFailure`; `MethodChannelVpnBridge.stop()` keeps the core-first order but always runs the platform `stop` and surfaces a `core_stopped` bridge error when the shim stop failed.
- verification: `flutter test test/unit/core/vpn/` → 81 passed (new bridge + notifier assertions); emulator C8: native logged `Established by com.u3set.mobile on tun0`, then after the `config_invalid` banner `ip -o addr show tun0` exit 1, `ni{VPN CONNECTED` 0, notification `VPN активен` 0.
- files_changed: `mobile/lib/core/vpn/connection_notifier.dart`, `mobile/lib/core/vpn/vpn_bridge.dart`, `mobile/test/unit/core/vpn/restart_backoff_test.dart`, `mobile/test/unit/core/vpn/vpn_bridge_test.dart`, `.planning/phases/23-hardening-release-7-days/23-DEVICE-UAT.md`.
