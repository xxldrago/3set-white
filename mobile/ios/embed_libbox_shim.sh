#!/bin/sh
# Embeds the libbox C-shared shim into Runner.app/Frameworks.
#
# The app is not linked against the shim, so dart:ffi opens it through
# `@rpath/libboxshim.dylib` (LD_RUNPATH_SEARCH_PATHS has
# @executable_path/Frameworks). Without this phase the ping falls back to TCP.
#
# The dylib is a gitignored build artifact, rebuilt from the Go sources with
# native/libbox_shim/build.sh (Go is required on the build machine).
set -eu

SHIM_GO_DIR="$SRCROOT/../native/libbox_shim"
BUILD_CMD=""

# Xcode script phases start with a minimal PATH; Go usually lives elsewhere.
PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/go/bin:$PATH"
export PATH

case "${PLATFORM_NAME:-iphoneos}" in
  iphoneos)
    SHIM_SRC="$SRCROOT/../build/ios-arm64/libboxshim.dylib"
    BUILD_CMD="ios"
    ;;
  iphonesimulator)
    # Without a concrete destination xcodebuild reports CURRENT_ARCH as
    # "undefined_arch", so fall back to the host architecture.
    ARCH="${CURRENT_ARCH:-}"
    case "$ARCH" in
      ''|undefined_arch) ARCH="$(uname -m)" ;;
    esac
    SHIM_SRC="$SRCROOT/../build/ios-simulator-${ARCH}/libboxshim.dylib"
    BUILD_CMD="ios-simulator ${ARCH}"
    ;;
  *)
    echo "warning: no libbox shim slice for PLATFORM_NAME=${PLATFORM_NAME:-unset}." >&2
    exit 0
    ;;
esac

if [ -f "$SHIM_SRC" ] &&
  [ -z "$(find "$SHIM_GO_DIR" -name '*.go' -newer "$SHIM_SRC" -print -quit)" ]; then
  : # Up to date.
elif command -v go >/dev/null 2>&1; then
  # build.sh resolves its module from the working directory.
  (cd "$SHIM_GO_DIR" && ./build.sh $BUILD_CMD)
elif [ -f "$SHIM_SRC" ]; then
  echo "warning: the libbox shim is older than its Go sources and Go is not" >&2
  echo "warning: installed; embedding the existing $SHIM_SRC." >&2
else
  # No Go and no artifact: a missing shim only downgrades the ping to the TCP
  # fallback, so it must not fail the whole iOS build.
  echo "warning: libboxshim.dylib is not built and Go is not installed; the" >&2
  echo "warning: iOS bundle ships without the libbox shim and server ping" >&2
  echo "warning: falls back to TCP. Run native/libbox_shim/build.sh $BUILD_CMD" >&2
  echo "warning: to add it." >&2
  exit 0
fi

DEST="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$DEST"
ditto "$SHIM_SRC" "$DEST/libboxshim.dylib"

# The bundle is signed after this phase; an unsigned nested dylib is rejected
# at load time, so sign it with the same identity (skipped when unsigned).
if [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp=none \
    --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$DEST/libboxshim.dylib"
fi
