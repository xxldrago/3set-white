// Chooses the implementation that reads the unelevated app user's SID.
// Windows uses the real token reader; other platforms get the stub, because
// windows_vpn_bridge.dart only runs on Windows.
export "windows_current_user_sid_stub.dart"
    if (dart.library.io) "windows_current_user_sid_io.dart"
    show windowsCurrentUserSid, windowsCurrentUserSidOverride;
