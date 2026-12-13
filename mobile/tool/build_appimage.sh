#!/usr/bin/env bash
# Package the Linux Flutter bundle as a single AppImage file.
#
# Usage: tool/build_appimage.sh [bundle-dir] [output-file]
#   bundle-dir  default: build/linux/x64/release/bundle
#   output      default: build/3set-vpn-x86_64.AppImage
#
# The bundle already contains the app, libboxshim.so and the root helper
# (linux/CMakeLists.txt installs both). appimagetool is downloaded on demand;
# it is unpacked with --appimage-extract so the build works on a machine
# without FUSE (CI runners included).
set -euo pipefail

MOBILE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="${1:-${MOBILE_DIR}/build/linux/x64/release/bundle}"
OUTPUT="${2:-${MOBILE_DIR}/build/3set-vpn-x86_64.AppImage}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

if [ ! -x "${BUNDLE}/mobile" ]; then
  echo "No Linux bundle at ${BUNDLE}; run flutter build linux --release first." >&2
  exit 1
fi
for file in 3setvpnhelper libboxshim.so; do
  if [ ! -f "${BUNDLE}/${file}" ]; then
    echo "${file} is missing from ${BUNDLE}; run native/libbox_shim/build.sh linux amd64." >&2
    exit 1
  fi
done

APPDIR="${WORK}/AppDir"
mkdir -p "${APPDIR}/usr/bin"
cp -a "${BUNDLE}/." "${APPDIR}/usr/bin/"

# Desktop entry and icon make the file open from a file manager.
cat > "${APPDIR}/3set-vpn.desktop" <<'ENTRY'
[Desktop Entry]
Type=Application
Name=3set VPN
Comment=VPN client for 3set
Exec=mobile
Icon=3set-vpn
Categories=Network;
Terminal=false
ENTRY

ICON="${MOBILE_DIR}/assets/icon/icon.png"
if [ -f "${ICON}" ]; then
  cp "${ICON}" "${APPDIR}/3set-vpn.png"
else
  # appimagetool requires an icon; a 1x1 transparent PNG keeps the build valid.
  printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=' \
    | base64 -d > "${APPDIR}/3set-vpn.png"
fi

cat > "${APPDIR}/AppRun" <<'RUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "${HERE}/usr/bin/mobile" "$@"
RUN
chmod +x "${APPDIR}/AppRun"

TOOL="${WORK}/appimagetool"
if command -v appimagetool >/dev/null 2>&1; then
  cp "$(command -v appimagetool)" "${TOOL}"
else
  curl -fsSL -o "${TOOL}" \
    https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
fi
chmod +x "${TOOL}"
# Unpack instead of running the AppImage: builds without FUSE in containers.
# Run the unpack in WORK: --appimage-extract writes ./squashfs-root to the cwd.
( cd "${WORK}" && "${TOOL}" --appimage-extract >/dev/null )
ARCH=x86_64 "${WORK}/squashfs-root/AppRun" --no-appstream "${APPDIR}" "${OUTPUT}"

echo "AppImage: ${OUTPUT}"
