// Privacy guard for screens that show subscription or payment data.
//
// Android's WindowManager FLAG_SECURE blocks screenshots and hides the screen
// in the recent-apps thumbnail. The flag is window-level, so this widget asks
// the native side to set it on mount and clear it once the last guarded screen
// is gone (screens can stack: shop -> payment webview).
//
// iOS has no equivalent window flag; the missing handler is treated as a no-op
// there (and in unit tests), never as an error the UI has to handle.
import "dart:async";

import "package:flutter/services.dart";
import "package:flutter/widgets.dart";

/// Method-channel name shared with `MainActivity.kt`.
const String secureScreenChannel = "com.u3set.mobile/secure";

/// Marks its subtree as sensitive for the whole time it is mounted.
class SecureScreen extends StatefulWidget {
  /// Wraps [child]; no visual effect.
  const SecureScreen({super.key, required this.child});

  /// The screen that must not be captured.
  final Widget child;

  @override
  State<SecureScreen> createState() => _SecureScreenState();
}

/// Number of guarded screens currently mounted (test seam).
@visibleForTesting
int get secureScreenActiveCount => _SecureScreenState._active;

class _SecureScreenState extends State<SecureScreen> {
  /// Number of guarded screens currently mounted in this isolate.
  static int _active = 0;

  @override
  void initState() {
    super.initState();
    _active++;
    if (_active == 1) _apply(true);
  }

  @override
  void dispose() {
    _active--;
    if (_active == 0) _apply(false);
    super.dispose();
  }

  /// Best-effort: the flag is an extra layer, never a reason to fail a screen.
  static void _apply(bool enabled) {
    unawaited(
      const MethodChannel(secureScreenChannel)
          .invokeMethod<void>("setSecure", <String, Object?>{"enabled": enabled})
          .catchError((Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
