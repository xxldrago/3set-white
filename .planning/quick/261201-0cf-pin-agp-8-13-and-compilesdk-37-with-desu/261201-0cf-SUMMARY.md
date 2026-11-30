---
phase: 23
plan: 261201-0cf
type: execute
status: complete
requirements:
  - REQ-CONN-04
files_modified:
  - mobile/android/app/build.gradle.kts
  - mobile/android/gradle.properties
commits:
  - d144b5d
---

# Quick 261201-0cf: AGP 9.3.1 + compileSdk 37 + desugaring — Summary

Made the Android debug build green on a stock pub cache: `compileSdk = 37`
plus core-library desugaring for `androidx.core 1.19` /
`flutter_local_notifications`, while keeping AGP pinned at `9.3.1` and
allowing the pinned `flutter_inappwebview_android-1.1.3` legacy proguard file
to work on AGP 9.x without patching the pub cache.

## Changes (commit d144b5d)

- `mobile/android/app/build.gradle.kts`:
  - `compileSdk = flutter.compileSdkVersion` → `compileSdk = 37` (Flutter's
    default 36 is too low for `androidx.core 1.19` /
    `flutter_local_notifications`).
  - Added `isCoreLibraryDesugaringEnabled = true` inside the existing
    `compileOptions` block, keeping `sourceCompatibility` /
    `targetCompatibility = JavaVersion.VERSION_17` byte-for-byte.
  - Added a top-level `dependencies` block with
    `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")`
    (exact version, no bump/range).
  - All other config preserved: namespace, `ndkVersion = flutter.ndkVersion`,
    whole `defaultConfig` block (applicationId, minSdk/targetSdk, versionCode/
    versionName from flutter), release buildType debug `signingConfig`,
    `jvmTarget = JvmTarget.JVM_17`, and `flutter { source = "../.." }`.
- `mobile/android/gradle.properties`: appended
  `android.r8.proguardAndroidTxt.disallowed=false` with a comment. This is
  AGP's documented `BooleanOption`
  (`com.android.build.gradle.options.BooleanOption.R8_PROGUARD_ANDROID_TXT_DISALLOWED`)
  that re-enables the legacy `proguard-android.txt` file until the pinned
  pub.dev plugin is upgraded. No pub-cache file was modified, and no patch
  script was added.
- `mobile/android/settings.gradle.kts`: AGP stays at the original exact pin
  `9.3.1` (so this file has no diff against HEAD and was not part of the
  commit). Kotlin `2.4.20`, Flutter loader `1.0.0`, `pluginManagement` and
  `include(":app")` are unchanged.

## Approved deviation from PLAN.md

The plan specified pinning AGP `8.13.0`. That is impossible with the installed
toolchain (Flutter 3.50.1 / Dart 3.14.0, Gradle 9.5.0):

1. Flutter's `DependencyVersionChecker.kt` rejects AGP below `9.1.1` outright.
2. Even bypassing that check, Flutter's Gradle plugin is compiled against AGP
   `9.1.1` and fails with a binary incompatibility on AGP 8.x
   (`ApplicationExtension.getDefaultConfig()` descriptor mismatch).
3. AGP 9.x rejects the stock `flutter_inappwebview_android-1.1.3` call
   `getDefaultProguardFile('proguard-android.txt')` — which the plan's
   AGP-downgrade was meant to avoid.

Owner approved the alternative at a Rule 4 decision point: keep AGP `9.3.1`
and disable AGP's proguard-txt disallow flag via `gradle.properties`. This
preserves the plan's security intent (exact AGP pin, no unvetted artifact, no
pub-cache patch) and achieves all functional must-haves; the only differences
are the AGP version value and one additional (tracked) Gradle properties file.

## Verification

- `export JAVA_HOME=/opt/homebrew/opt/openjdk@17 ANDROID_HOME=/opt/homebrew/share/android-commandlinetools ANDROID_SDK_ROOT=$ANDROID_HOME; cd mobile && flutter build apk --debug`
  → exit 0, `✓ Built build/app/outputs/flutter-apk/app-debug.apk`, with the
  pub cache in its original unpatched state (no `flutter_inappwebview_android`
  proguard error, no compileSdk/desugaring error).
- `flutter analyze --no-fatal-infos --no-fatal-warnings` → exit 0 (2312 pre-existing infos, 0 errors/warnings).
- Grep: AGP `9.3.1`, `compileSdk = 37`, `isCoreLibraryDesugaringEnabled = true`
  and `desugar_jdk_libs:2.1.4` present; `8.13.0` and
  `flutter.compileSdkVersion` absent. Java 17 source/target and `JVM_17`
  Kotlin target preserved.
- `git diff` limited to `mobile/android/app/build.gradle.kts` and
  `mobile/android/gradle.properties`; no pub-cache, pubspec, package.json,
  Dart, manifest or other Gradle-file change. Commit contains no deletions.

## Self-Check: PASSED

- Files exist: `mobile/android/app/build.gradle.kts`,
  `mobile/android/gradle.properties`,
  `mobile/android/settings.gradle.kts` (unchanged at AGP 9.3.1).
- Commit `d144b5d` verified in `git log`.
- Both verification gates exit 0.
