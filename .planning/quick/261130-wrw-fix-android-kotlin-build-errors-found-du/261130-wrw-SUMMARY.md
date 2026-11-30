---
phase: 20
plan: 261130-wrw
type: execute
status: complete
requirements:
  - REQ-CONN-04
files_modified:
  - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnForegroundService.kt
  - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt
commits:
  - 60ceec2
---

# Quick 261130-wrw: Fix Android Kotlin Build Errors — Summary

Fixed the three compile errors at `VpnForegroundService.kt:81`, `:82` and
`VpnService.kt:260` that broke `:app:compileDebugKotlin` during phase-19 libbox
UAT verification.

## Changes

1. **Notification icon** — `VpnForegroundService.kt`:
   `.setSmallIcon(android.R.drawable.stat_sys_vpn_ic)` →
   `.setSmallIcon(android.R.drawable.ic_dialog_info)` (public in the available
   SDK; no new resource added).
2. **Ongoing notification** — `VpnForegroundService.kt`: `.setOngoing(true)`
   was unresolved, and the planned `.setFlags(...)` replacement was **also**
   unresolved in this trimmed SDK. Applied the plan's documented fallback:
   build the notification, then
   `notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT`
   before returning. `setAutoCancel(false)`, `setCategory(CATEGORY_SERVICE)`,
   `setVisibility(VISIBILITY_PUBLIC)`, the single «Отключить» action and
   `startForeground(NOTIFICATION_ID, ...)` are unchanged, as is the
   `FLAG_IMMUTABLE` pending intent.
3. **Action visibility** — `VpnService.kt`:
   `private const val ACTION_CONNECT` → `internal const val ACTION_CONNECT`.
   The string `"com.u3set.mobile.vpn.CONNECT"` is byte-for-byte unchanged;
   only the same-module `VpnMethodChannel.start()` gain access. No accessor,
   no widening to `public`, no FSM/VPN/kill-switch change.

No Dart, Gradle, manifest, SDK-version or package-dependency change is in the
committed diff — only the two Kotlin files (5 insertions, 4 deletions).

## Verification

- `flutter build apk --debug` (JDK 17, Android command-line tools):
  `:app:compileDebugKotlin` now passes with **zero** Kotlin errors — all three
  original `e:` lines are gone.
- Grep confirms no `stat_sys_vpn_ic`, no `.setOngoing(` and no
  `private const val ACTION_CONNECT` remain.
- `flutter analyze --no-fatal-infos --no-fatal-warnings` → exit 0 (infos only).
- `flutter test` → 459 passed, 5 pre-existing failures, all in
  `test/unit/core/auth/session_refresh_flow_test.dart` ("real HTTP round trip"
  Dart auth tests); unrelated to these Kotlin-only changes and out of scope.

### assembleDebug green — with temporary, reverted Gradle overrides

A plain `flutter build apk --debug` cannot go fully green in the current
environment because of **pre-existing dependency/SDK drift** that was already
visible as a warning in the original `uat19libbox2.log`: `flutter_local_notifications`
/ `androidx.core:1.19.0` now require compileSdk 37 and core-library desugaring,
while the project uses Flutter's hardcoded default compileSdk 36. Changing
Gradle/SDK config is explicitly forbidden by the plan, so this was handled as a
**verification-only** local override: temporarily set `compileSdk = 37`, enabled
`isCoreLibraryDesugaringEnabled` plus `desugar_jdk_libs:2.1.4`, ran the build to
green (`✓ Built build/app/outputs/flutter-apk/app-debug.apk`), then reverted
`build.gradle.kts` with `git checkout --` before committing. Final commit
touches only the two Kotlin files. No `flutter_inappwebview` proguard error
appeared.

On-device UAT (`flutter test integration_test/uat19_libbox_rtt_test.dart -d
emulator-5554`) was not run — it needs a UAT token and is left for on-device
verification.

## Deviations

- **Plan fallback exercised:** the planned `.setFlags(...)` replacement was
  itself unresolved in this SDK; used the post-build `notification.flags` form
  that the plan explicitly authorizes. Ongoing semantics preserved.
- **Out-of-scope, not fixed:** the compileSdk-37 / desugaring requirement and the
  5 Dart auth test failures are pre-existing and were left untouched.
