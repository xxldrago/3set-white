---
phase: 20
plan: 261130-wrw
type: execute
wave: 1
depends_on: []
files_modified:
  - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnForegroundService.kt
  - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt
autonomous: true
requirements:
  - REQ-CONN-04
user_setup: []
must_haves:
  truths:
    - "assembleDebug compiles every Kotlin source with zero errors — the three errors at VpnForegroundService.kt:81, :82 and VpnService.kt:260 are gone"
    - "The foreground VPN notification remains ongoing / not swipe-dismissible and still carries exactly one «Отключить» action routed to the Dart FSM"
    - "ThreeSetVpnService.ACTION_CONNECT keeps the identical action string and is readable from the same-module VpnMethodChannel.start()"
    - "No Dart, product behavior, new resources or package changes are introduced — this is an Android compile fix only"
  artifacts:
    - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnForegroundService.kt
    - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt
  key_links:
    - "VpnForegroundService.buildNotification -> startForeground(NOTIFICATION_ID, ...) with FLAG_ONGOING_EVENT kept intact"
    - "VpnMethodChannel.start() -> ThreeSetVpnService.ACTION_CONNECT -> ThreeSetVpnService.onStartCommand -> connectTunnel()"
    - "Notification «Отключить» action -> VpnForegroundService.ACTION_DISCONNECT -> VpnMethodChannel.emitDisconnect() -> Dart FSM"
---

<objective>
Fix the three Kotlin compile errors found while verifying the phase-19 libbox RTT
integration test on the Android emulator, so the Android app assembles again.

Purpose: `flutter build apk --debug` fails at `:app:compileDebugKotlin` with three
unresolved-reference errors (uat19libbox2.log lines 42–44). These are pure API/SDK
surface mismatches in the two native VPN Kotlin files; no tunnel, FSM, kill-switch
or UI behavior is missing. Restoring compilation unblocks on-device UAT.

Output: two minimally edited Kotlin files; `assembleDebug` succeeds, analyzer and
unit tests stay green.
</objective>

<execution_context>
@/Users/alekseimikhalkin/.config/opencode/gsd-core/workflows/execute-plan.md
</execution_context>

<context>
@.planning/STATE.md
@.planning/REQUIREMENTS.md (REQ-CONN-04)
@mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnForegroundService.kt
@mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt
@/tmp/uat19libbox2.log (lines 42–44)
</context>

<tasks>

<task type="auto">
  <name>Task 1: Apply the three minimal Kotlin API fixes and prove assembleDebug</name>
  <files>mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnForegroundService.kt, mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt</files>
  <action>
    Make exactly three edits — nothing else in either file.

    (1) `VpnForegroundService.kt` line 81, inside `buildNotification`'s builder chain:
    replace `.setSmallIcon(android.R.drawable.stat_sys_vpn_ic)` with
    `.setSmallIcon(android.R.drawable.ic_dialog_info)`. This platform drawable is
    public in the available SDK. There is no existing app notification icon
    (`res/drawable` only holds `launch_background.xml`) and no new resource may be
    added — use the existing public platform drawable. Leave the neighbouring
    `addAction(... android.R.drawable.ic_menu_close_clear_cancel ...)` untouched
    (it already compiles).

    (2) `VpnForegroundService.kt` line 82: `.setOngoing(true)` is reported
    unresolved on `Notification.Builder` while every other builder call in the
    chain resolves, so this SDK/AGP combination genuinely lacks that overload.
    Replace it with `.setFlags(Notification.FLAG_ONGOING_EVENT, Notification.FLAG_ONGOING_EVENT)`
    — semantically equivalent for the "ongoing, not swipe-dismissible" contract,
    using the already-imported `android.app.Notification`. Keep `.setAutoCancel(false)`,
    `.setCategory(Notification.CATEGORY_SERVICE)`, `.setVisibility(Notification.VISIBILITY_PUBLIC)`,
    the single «Отключить» action and `startForeground(NOTIFICATION_ID, buildNotification(this))`
    exactly as they are — do not weaken the foreground-service or always-on kill-switch
    behavior. If (only then) `setFlags` is also unresolved in this trimmed SDK, set the
    flag on the built `Notification` instead (`notification.flags = notification.flags or
    Notification.FLAG_ONGOING_EVENT` before returning) rather than dropping the flag.

    (3) `VpnService.kt` line 147, in `ThreeSetVpnService.Companion`: change
    `private const val ACTION_CONNECT = "com.u3set.mobile.vpn.CONNECT"` to
    `internal const val ACTION_CONNECT = "com.u3set.mobile.vpn.CONNECT"` so the
    same-module `VpnMethodChannel.start()` at line 260 can read it. The action string
    must stay byte-for-byte identical — do not rename it, do not add an accessor,
    do not widen to `public`, and do not change `ACTION_DISCONNECT`, any other
    constant, `onStartCommand`, `connectTunnel`, `requestStop` or `VpnMethodChannel`.

    No Dart file, no Gradle/SDK version, no AndroidManifest and no package dependency
    is changed. Do not run the emulator integration test here — it needs a UAT token;
    the build is the gate.
  </action>
  <verify>
    <automated>cd mobile &amp;&amp; JAVA_HOME=/opt/homebrew/opt/openjdk@17 ANDROID_HOME=/opt/homebrew/share/android-commandlinetools flutter build apk --debug</automated>
  </verify>
  <done>
    `assembleDebug` (`:app:compileDebugKotlin`) completes with zero errors; none of the
    three errors from uat19libbox2.log lines 42–44 remain. The notification is still
    ongoing with FLAG_ONGOING_EVENT + setAutoCancel(false) and one disconnect action,
    and `ACTION_CONNECT` still equals `"com.u3set.mobile.vpn.CONNECT"`. `cd mobile
    &amp;&amp; flutter analyze --no-fatal-infos --no-fatal-warnings` and the existing
    unit tests remain green. Diff is limited to the two Kotlin files.
  </done>
</task>

</tasks>

<threat_model>
## Trust Boundaries

| Boundary | Description |
|----------|-------------|
| notification action → VpnForegroundService → Dart FSM | Untrusted-feeling UI action (`«Отключить»`) drives real tunnel teardown |
| Dart method channel → ThreeSetVpnService | Dart `start()` can request OS tunnel establishment by action string |

## STRIDE Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation Plan |
|-----------|----------|-----------|----------|-------------|-----------------|
| T-261130-wrw-01 | Denial of service | `VpnForegroundService.buildNotification` ongoing flag | medium | mitigate | Replace broken `setOngoing` with `FLAG_ONGOING_EVENT` (or post-build flag) so the kill-switch notification stays non-dismissible; keep `setAutoCancel(false)` and `startForeground`. |
| T-261130-wrw-02 | Tampering | `«Отключить»` PendingIntent → `emitDisconnect` | low | mitigate | Preserve existing `FLAG_IMMUTABLE` pending-intent flags and the single action; the action string and FSM routing are unchanged by this fix. |
| T-261130-wrw-03 | Tampering | `ThreeSetVpnService.ACTION_CONNECT` exposure | low | accept | Widen `private` → `internal` (same module only); string value unchanged, no new public entry point or capability added. |
</threat_model>

<verification>
- `cd mobile &amp;&amp; JAVA_HOME=/opt/homebrew/opt/openjdk@17 ANDROID_HOME=/opt/homebrew/share/android-commandlinetools flutter build apk --debug` — assembleDebug succeeds with no Kotlin compile errors.
- `cd mobile &amp;&amp; flutter analyze --no-fatal-infos --no-fatal-warnings` — 0 errors.
- `cd mobile &amp;&amp; flutter test` — existing unit tests remain green.
- Grep check: no `stat_sys_vpn_ic`, no `.setOngoing(` and no `private const val ACTION_CONNECT` remain in the two Kotlin files.
- Confirm the git diff touches only the two Kotlin files and that `ACTION_CONNECT`'s string literal is unchanged.
- Not runnable here (no UAT token): `flutter test integration_test/uat19_libbox_rtt_test.dart -d emulator-5554` — left to on-device verification.
</verification>

<success_criteria>
REQ-CONN-04 holds: the Android VPN foreground service compiles and assembles, its
notification stays ongoing/not swipe-dismissible with the «Отключить» action, and the
native connect action remains reachable from the same-module channel — with no
Dart, product-behavior, resource or package changes.
</success_criteria>

<output>
Report the three fixes briefly and reference the quick task 261130-wrw. The build
output (assembleDebug success) is the proof. No phase SUMMARY is required for this
quick task.
</output>
