#!/bin/sh
# Embeds the libbox C-shared shim into Runner.app/Contents/Frameworks.
#
# macOS cannot use DynamicLibrary.process() here: the app is not linked against
# the shim, so dart:ffi opens it by bundle path. Without this phase the app
# silently falls back to the Socket.connect ping.
#
# The dylib is a gitignored build artifact, rebuilt from the Go sources with
# native/libbox_shim/build.sh host (Go is required on the build machine).
set -eu

SHIM_GO_DIR="$SRCROOT/../native/libbox_shim"
SHIM_SRC="$SRCROOT/../build/libboxshim.dylib"

# Xcode script phases start with a minimal PATH; Go usually lives elsewhere.
PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/go/bin:$PATH"
export PATH

if [ -f "$SHIM_SRC" ] &&
  [ -z "$(find "$SHIM_GO_DIR" -name '*.go' -newer "$SHIM_SRC" -print -quit)" ]; then
  : # Up to date.
elif command -v go >/dev/null 2>&1; then
  # build.sh resolves its module from the working directory.
  (cd "$SHIM_GO_DIR" && ./build.sh host)
elif [ -f "$SHIM_SRC" ]; then
  echo "warning: the libbox shim is older than its Go sources and Go is not" >&2
  echo "warning: installed; embedding the existing $SHIM_SRC." >&2
else
  # No Go and no artifact: a missing shim only downgrades the ping to the TCP
  # fallback, so it must not fail the whole macOS build.
  echo "warning: libboxshim.dylib is not built and Go is not installed; the" >&2
  echo "warning: macOS bundle ships without the libbox shim and server ping" >&2
  echo "warning: falls back to TCP. Run native/libbox_shim/build.sh host to add it." >&2
  exit 0
fi

DEST="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$DEST"
ditto "$SHIM_SRC" "$DEST/libboxshim.dylib"

# The bundle is signed after this phase; an unsigned nested dylib fails library
# validation when loaded, so sign it with the same identity (ad-hoc if none).
if [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp=none \
    --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$DEST/libboxshim.dylib"
fi
