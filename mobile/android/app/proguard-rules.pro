# R8 / ProGuard rules for release builds (mobile 2.0.0).
#
# Shrinking and resource shrinking are enabled for `release` in
# app/build.gradle.kts. These rules keep the reflection and native entry points
# that R8 cannot see, so obfuscation never breaks the VPN tunnel or the in-app
# payment WebView. Rules are grouped by the component they protect.

# --- Flutter embedding ------------------------------------------------------
# The Dart entrypoint and plugin registrants are resolved by name at runtime.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# --- flutter_inappwebview ---------------------------------------------------
# The hosted payment page is rendered by this plugin. Its JS bridge
# (`@JavascriptInterface`) and platform-view/channel classes are looked up
# reflectively, so renaming them produces a white WebView or a dead callback.
-keep class com.pichillilorenzo.flutter_inappwebview_android.** { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-dontwarn com.pichillilorenzo.flutter_inappwebview_android.**

# --- libbox (sing-box C-shared shim) ---------------------------------------
# libbox is reached from Dart over FFI (`DynamicLibrary.open("libboxshim.so")`),
# so its C symbols live in the prebuilt .so and are unaffected by R8. What R8
# must not touch is the Kotlin glue that hands the TUN fd to the shim and the
# method channels it travels through; those are registered by name in
# MainActivity and resolved by the Android framework from the manifest.
-keep class com.u3set.mobile.MainActivity { *; }
-keep class com.u3set.mobile.ThreeSetVpnService { *; }
-keep class com.u3set.mobile.VpnForegroundService { *; }
-keep class com.u3set.mobile.VpnMethodChannel { *; }
# Any JNI-registered native method (present or future) keeps its name.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# --- Play Core (optional deferred components) ------------------------------
# Plugins compile against Play Core for dynamic feature delivery, but the app
# does not ship split features. These classes are absent at packaging time, so
# R8 warnings are suppressed instead of shipping the Play Core dependency.
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

# --- Android framework entry points ----------------------------------------
# Services/receivers declared in AndroidManifest.xml, and notification actions
# that are resolved by class name.
-keep class * extends android.app.Service
-keep class * extends android.content.BroadcastReceiver

# Keep line numbers so Play Console crash reports map back to source; the
# mapping file is uploaded with the bundle.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
