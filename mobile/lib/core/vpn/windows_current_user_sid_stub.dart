// Non-Windows target for windows_current_user_sid: this file is only used on
// platforms where windows_vpn_bridge.dart is not imported, so it stays empty
// and is never called.
/// Returns an empty SID on non-Windows platforms.
String windowsCurrentUserSid() => "";

/// Test seam (unused on non-Windows).
String Function()? windowsCurrentUserSidOverride;
