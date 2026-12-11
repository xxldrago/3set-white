#!/usr/bin/env bash
# Fetch the pinned Wintun DLL that sing-box needs to create a TUN adapter on
# Windows. Binaries are build artifacts and are gitignored; the app ships the
# DLL next to mobile.exe and the helper service copies it to ProgramData.
#
# Usage: ./fetch_wintun.sh [amd64|arm64]
set -euo pipefail

SHIM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOBILE_DIR="$(cd "${SHIM_DIR}/../.." && pwd)"
ARCH="${1:-amd64}"

# wintun 0.14.1, published at https://www.wintun.net/builds/wintun-0.14.1.zip
WINTUN_URL="https://www.wintun.net/builds/wintun-0.14.1.zip"
WINTUN_SHA256="07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51"

case "${ARCH}" in
  amd64) WINTUN_DIR="amd64" ;;
  arm64) WINTUN_DIR="arm64" ;;
  *)
    echo "Unsupported Windows arch: ${ARCH} (use amd64 or arm64)." >&2
    exit 2
    ;;
esac

OUT_DIR="${MOBILE_DIR}/build/windows-${ARCH}"
OUT="${OUT_DIR}/wintun.dll"
if [ -s "${OUT}" ]; then
  echo "wintun ${ARCH}: ${OUT}"
  exit 0
fi
mkdir -p "${OUT_DIR}"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
curl -sSL -o "${TMP}/wintun.zip" "${WINTUN_URL}"

if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL="$(sha256sum "${TMP}/wintun.zip" | cut -d' ' -f1)"
else
  ACTUAL="$(shasum -a 256 "${TMP}/wintun.zip" | cut -d' ' -f1)"
fi
if [ "${ACTUAL}" != "${WINTUN_SHA256}" ]; then
  echo "wintun.zip hash mismatch: ${ACTUAL}" >&2
  exit 1
fi

# Git Bash on Windows runners often has no unzip, and its GNU tar cannot read
# zip files, so fall back to PowerShell there. bsdtar (macOS) reads zip.
if command -v unzip >/dev/null 2>&1; then
  unzip -p "${TMP}/wintun.zip" "wintun/bin/${WINTUN_DIR}/wintun.dll" > "${OUT}"
elif command -v powershell.exe >/dev/null 2>&1; then
  ARCHIVE="${TMP}/wintun.zip"
  DEST="${TMP}/unpacked"
  if command -v cygpath >/dev/null 2>&1; then
    ARCHIVE="$(cygpath -w "${ARCHIVE}")"
    DEST="$(cygpath -w "${DEST}")"
  fi
  powershell.exe -NoProfile -NonInteractive -Command \
    "Expand-Archive -LiteralPath '${ARCHIVE}' -DestinationPath '${DEST}' -Force" >/dev/null
  cp "${TMP}/unpacked/wintun/bin/${WINTUN_DIR}/wintun.dll" "${OUT}"
else
  tar -xf "${TMP}/wintun.zip" -C "${TMP}" "wintun/bin/${WINTUN_DIR}/wintun.dll"
  cp "${TMP}/wintun/bin/${WINTUN_DIR}/wintun.dll" "${OUT}"
fi
test -s "${OUT}"
echo "wintun ${ARCH}: ${OUT}"
