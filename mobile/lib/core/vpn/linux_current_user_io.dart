import "dart:ffi" as ffi;
import "dart:io";

/// Overrides the uid reader in tests; the bridge must not need libc there.
int Function()? linuxCurrentUserUidOverride;

/// The uid of the unelevated process that runs the app, or 0 when unknown.
///
/// The app passes this uid to the root helper so `endpoint.json` and the
/// helper socket are granted to that user, never to the admin account that
/// approved the polkit prompt.
int linuxCurrentUserUid() {
  final override = linuxCurrentUserUidOverride;
  if (override != null) return override();
  if (!Platform.isLinux) return 0;
  try {
    final libc = ffi.DynamicLibrary.process();
    final getuid =
        libc.lookupFunction<ffi.Uint32 Function(), int Function()>("getuid");
    return getuid();
  } on Object {
    return 0;
  }
}
