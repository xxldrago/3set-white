// Reads the SID of the unelevated app process, so endpoint.json can grant
// the app user even when UAC is approved with different admin credentials.
import "dart:ffi" as ffi;
import "dart:io";

import "package:ffi/ffi.dart";

/// Test seam: supplies the SID without calling the OS. Tests set it and reset
/// it to `null` in tearDown.
String Function()? windowsCurrentUserSidOverride;

/// Returns the SID of the current process token (the unelevated app user).
/// Honors [windowsCurrentUserSidOverride] when set.
String windowsCurrentUserSid() {
  final override = windowsCurrentUserSidOverride;
  if (override != null) return override();
  if (!Platform.isWindows) return "";

  final advapi = ffi.DynamicLibrary.open("advapi32.dll");
  var buffer = ffi.nullptr.cast<ffi.Uint8>();
  var sidString = ffi.nullptr.cast<ffi.Uint16>();
  var token = 0;
  try {
    final getCurrentProcess = advapi
        .lookupFunction<ffi.Handle Function(), int Function()>(
          "GetCurrentProcess",
        );
    final openToken = advapi
        .lookupFunction<
          ffi.Int32 Function(ffi.Handle, ffi.Uint32, ffi.Pointer<ffi.Uint64>),
          int Function(int, int, ffi.Pointer<ffi.Uint64>)
        >("OpenProcessToken");
    final getInfo = advapi
        .lookupFunction<
          ffi.Int32 Function(
            ffi.Handle,
            ffi.Int32,
            ffi.Pointer<ffi.Void>,
            ffi.Uint32,
            ffi.Pointer<ffi.Uint32>,
          ),
          int Function(
            int,
            int,
            ffi.Pointer<ffi.Void>,
            int,
            ffi.Pointer<ffi.Uint32>,
          )
        >("GetTokenInformation");
    const tokenQuery = 0x0008;
    const tokenUserClass = 1;

    final tokenHandle = malloc<ffi.Uint64>();
    try {
      if (openToken(getCurrentProcess(), tokenQuery, tokenHandle) == 0) {
        throw Exception("advapi32.dll: OpenProcessToken failed");
      }
      token = tokenHandle.value.toInt();
    } finally {
      malloc.free(tokenHandle);
    }

    final needed = malloc<ffi.Uint32>();
    try {
      getInfo(token, tokenUserClass, ffi.nullptr.cast(), 0, needed);
      final size = needed.value;
      if (size == 0) {
        throw Exception("advapi32.dll: GetTokenInformation returned 0");
      }
      buffer = malloc<ffi.Uint8>(size);
      if (getInfo(token, tokenUserClass, buffer.cast(), size, needed) == 0) {
        throw Exception("advapi32.dll: GetTokenInformation(TokenUser) failed");
      }
    } finally {
      malloc.free(needed);
    }

    final tokenUser = buffer.cast<_TokenUser>();
    final sid = tokenUser.ref.user.sid;

    final stringSid = malloc<ffi.Pointer<ffi.Uint16>>();
    try {
      final convert = advapi
          .lookupFunction<
            ffi.Int32 Function(
              ffi.Handle,
              ffi.Pointer<ffi.Pointer<ffi.Uint16>>,
            ),
            int Function(int, ffi.Pointer<ffi.Pointer<ffi.Uint16>>)
          >("ConvertSidToStringSidW");
      if (convert(sid.address, stringSid) == 0) {
        throw Exception("advapi32.dll: ConvertSidToStringSid failed");
      }
      sidString = stringSid.value;
      final units = <int>[];
      for (var i = 0; sidString[i + i] != 0; i++) {
        units.add(sidString[i + i]);
      }
      return String.fromCharCodes(units);
    } finally {
      malloc.free(stringSid);
    }
  } finally {
    if (sidString != ffi.nullptr) {
      final localFree = advapi
          .lookupFunction<ffi.Handle Function(ffi.Handle), int Function(int)>(
            "LocalFree",
          );
      localFree(sidString.address);
    }
    if (buffer != ffi.nullptr) malloc.free(buffer.cast());
    if (token != 0) {
      final closeHandle = advapi
          .lookupFunction<ffi.Int32 Function(ffi.Uint64), int Function(int)>(
            "CloseHandle",
          );
      closeHandle(token);
    }
  }
}

final class _SidAndAttributes extends ffi.Struct {
  external ffi.Pointer<ffi.Void> sid;

  @ffi.Array(1)
  external ffi.Array<ffi.Uint32> attributes;
}

final class _TokenUser extends ffi.Struct {
  external _SidAndAttributes user;
}
