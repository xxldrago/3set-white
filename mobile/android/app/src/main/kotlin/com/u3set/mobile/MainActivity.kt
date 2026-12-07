package com.u3set.mobile

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Rule 2 (missing critical wiring): without this registration the
        // `com.u3set.mobile/vpn` channel has no Kotlin handler, so prepare /
        // start / stop and the notification's disconnect action never reach
        // the connection FSM. Kept to one line; no plugin or new dependency.
        VpnMethodChannel.register(
            flutterEngine.dartExecutor.binaryMessenger,
            applicationContext,
        )

        // Privacy: FLAG_SECURE hides subscription and payment screens from
        // screenshots and the recent-apps thumbnail. The window-level flag is
        // set by the Dart SecureScreen wrapper only while such a screen is
        // mounted, and cleared when the last one goes away.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_SCREEN_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }

        requestNotificationPermissionIfNeeded()
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001,
                )
            }
        }
    }

    private companion object {
        const val SECURE_SCREEN_CHANNEL = "com.u3set.mobile/secure"
    }
}
