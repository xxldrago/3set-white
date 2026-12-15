#!/usr/bin/env bash
# Runs local UAT tests (uat2, uat2b, uat3, uat4) on the macOS desktop app against
# a local backend and a local Telegram Bot API stub. Uses no adb reverse: the
# app reaches the host at http://localhost:3200 (API_BASE_URL).
# Secrets are read from the environment or .env.local and are never printed.
#
# Environment:
#   UAT_PORT=3200   Local backend port.
#   STUB_PORT=3199  Telegram stub port.
#   LOG_DIR=/tmp/uat-local-logs
#
# Usage:
#   mobile/tool/uat_macos_test.sh                 # uat2, uat2b, uat3, uat4
#   mobile/tool/uat_macos_test.sh uat2 uat3       # selected tests
#   mobile/tool/uat_macos_test.sh --help
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d'
  exit 0
fi

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PLATFORM=macos
exec bash "$TOOL_DIR/run_uat_local.sh" "$@"
