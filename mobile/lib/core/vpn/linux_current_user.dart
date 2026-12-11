/// Picks the real libc uid reader on Linux and the stub elsewhere.
library;

export "linux_current_user_stub.dart"
    if (dart.library.io) "linux_current_user_io.dart"
    show linuxCurrentUserUid, linuxCurrentUserUidOverride;
