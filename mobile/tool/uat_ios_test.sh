#!/usr/bin/env bash
# Runs local UAT tests (uat2, uat2b, uat3, uat4) on an iOS simulator against a
# local backend and a local Telegram Bot API stub. Uses no adb reverse: the
# simulator reaches the host at http://localhost:3200 (API_BASE_URL).
# Secrets are read from the environment or .env.local and are never printed.
#
# Environment:
#   DEVICE=...      iOS simulator UDID or name (default: first booted simulator).
#   UAT_PORT=3200   Local backend port.
#   STUB_PORT=3199  Telegram stub port.
#   LOG_DIR=/tmp/uat-local-logs
#
# Usage:
#   mobile/tool/uat_ios_test.sh                 # uat2, uat2b, uat3, uat4
#   mobile/tool/uat_ios_test.sh uat2 uat3       # selected tests
#   mobile/tool/uat_ios_test.sh --help
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d'
  exit 0
fi

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PLATFORM=ios
exec bash "$TOOL_DIR/run_uat_local.sh" "$@"
