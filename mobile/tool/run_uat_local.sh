#!/usr/bin/env bash
# Runs local UAT tests on an Android emulator/device, an iOS simulator or the
# macOS desktop app against a local backend and a local Telegram Bot API stub.
# Secrets are read from the environment or .env.local and are never printed.
#
# Required for uat19/tun0: UAT_EMAIL, UAT_PASSWORD (an account with an active
# key in the local database). Optional: UAT_TOKEN (otherwise the script logs
# in through the local backend).
#
# Environment:
#   PLATFORM=android|ios|macos   Target platform (default: android).
#   DEVICE=...                   Android device id (default: emulator-5554),
#                                iOS simulator UDID/name (default: first booted
#                                simulator), or macos (fixed).
#   UAT_PORT=3200                Local backend port.
#   STUB_PORT=3199               Telegram stub port.
#   LOG_DIR=/tmp/uat-local-logs
#
# On Android the script runs `adb reverse` for the backend port. iOS and macOS
# reach the host directly with API_BASE_URL=http://localhost:PORT.
#
# Tests: uat2, uat2b, uat3, uat4, uat19, tun0. uat19 and tun0 are Android-only.
#
# Usage:
#   UAT_EMAIL=... UAT_PASSWORD=... mobile/tool/run_uat_local.sh [tests...]
#   PLATFORM=ios DEVICE=<simulator-udid> mobile/tool/run_uat_local.sh uat2 uat2b uat3 uat4
#   PLATFORM=macos mobile/tool/run_uat_local.sh uat2 uat2b uat3 uat4
#   mobile/tool/run_uat_local.sh --help
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

PLATFORM="${PLATFORM:-android}"
case "$PLATFORM" in
  android|ios|macos) ;;
  *) echo "Unknown PLATFORM: $PLATFORM (expected android, ios or macos)" >&2; exit 2 ;;
esac

if [[ "$PLATFORM" == "ios" ]]; then
  if [[ -z "${DEVICE:-}" ]]; then
    DEVICE="$(xcrun simctl list devices booted 2>/dev/null | grep -Eo '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' | head -1 || true)"
    if [[ -z "$DEVICE" ]]; then
      echo "No booted iOS simulator found: boot one or set DEVICE" >&2
      exit 2
    fi
  fi
elif [[ "$PLATFORM" == "macos" ]]; then
  DEVICE=macos
else
  DEVICE="${DEVICE:-emulator-5554}"
fi
PORT="${UAT_PORT:-3200}"
STUB_PORT="${STUB_PORT:-3199}"
WEBHOOK_SECRET="uat18-local-secret" # hardcoded in uat4_telegram_local_test.dart
LOG_DIR="${LOG_DIR:-/tmp/uat-local-logs}"
TESTS=()

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d'
  exit 0
fi
if [[ $# -eq 0 ]]; then
  if [[ "$PLATFORM" == "ios" || "$PLATFORM" == "macos" ]]; then
    TESTS=(uat2 uat2b uat3 uat4)
  else
    TESTS=(uat3 uat4 uat19 tun0)
  fi
else
  TESTS=("$@")
fi

for t in "${TESTS[@]}"; do
  case "$t" in
    uat2|uat2b|uat3|uat4) ;;
    uat19|tun0)
      if [[ "$PLATFORM" != "android" ]]; then
        echo "Test $t is Android-only and cannot run on $PLATFORM" >&2
        exit 2
      fi
      ;;
    *) echo "Unknown test: $t (expected uat2, uat2b, uat3, uat4, uat19 or tun0)" >&2; exit 2 ;;
  esac
done

# --- Tooling ---------------------------------------------------------------
if [[ "$PLATFORM" == "android" ]]; then
  if [[ -z "${JAVA_HOME:-}" && -x /opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home/bin/java ]]; then
    export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
  fi
  if [[ -n "${JAVA_HOME:-}" ]]; then
    export PATH="$JAVA_HOME/bin:$PATH"
  fi
fi

# Read one value from .env.local without printing it.
env_value() {
  grep -E "^$1=" .env.local 2>/dev/null | head -1 | cut -d= -f2- || true
}

if [[ -f .env.local ]]; then
  export DATABASE_URL="${DATABASE_URL:-$(env_value DATABASE_URL)}"
  export ARTEMIDA_API_KEY="${ARTEMIDA_API_KEY:-$(env_value ARTEMIDA_API_KEY)}"
  export SESSION_SECRET="${SESSION_SECRET:-$(env_value SESSION_SECRET)}"
fi
export DATABASE_URL="${DATABASE_URL:-}"
if [[ -z "$DATABASE_URL" ]]; then
  echo "DATABASE_URL is missing: set it or add it to .env.local" >&2
  exit 2
fi
if [[ -z "${SESSION_SECRET:-}" ]]; then
  SESSION_SECRET="$(openssl rand -hex 32)"
fi
export SESSION_SECRET

# Local-only overrides: dummy bot/payment values, bot calls go to the stub.
export BOT_TOKEN="${BOT_TOKEN:-dummy-local-bot-token}"
export BOT_TEST_TOKEN="${BOT_TEST_TOKEN:-dummy-local-test-token}"
export BOT_MODE=webhook
export TELEGRAM_API_ROOT="http://127.0.0.1:${STUB_PORT}"
export WEBHOOK_SECRET
export APP_BASE_URL="http://localhost:${PORT}"
export PLATEGA_MERCHANT_ID="${PLATEGA_MERCHANT_ID:-dummy}"
export PLATEGA_SECRET="${PLATEGA_SECRET:-dummy}"

# --- Required UAT data -----------------------------------------------------
need_test() { local n; for n in "${TESTS[@]}"; do [[ "$n" == "$1" ]] && return 0; done; return 1; }
if need_test tun0; then
  if [[ -z "${UAT_EMAIL:-}" || -z "${UAT_PASSWORD:-}" ]]; then
    echo "UAT_EMAIL and UAT_PASSWORD are required for tun0" >&2
    exit 2
  fi
fi
if need_test uat19 && [[ -z "${UAT_TOKEN:-}" ]]; then
  if [[ -z "${UAT_EMAIL:-}" || -z "${UAT_PASSWORD:-}" ]]; then
    echo "UAT_TOKEN or UAT_EMAIL and UAT_PASSWORD are required for uat19" >&2
    exit 2
  fi
fi

# --- Start stub and backend ------------------------------------------------
mkdir -p "$LOG_DIR"
chmod 700 "$LOG_DIR"
STUB_PID=""
NEXT_PID=""
cleanup() {
  [[ -n "$NEXT_PID" ]] && kill "$NEXT_PID" 2>/dev/null || true
  [[ -n "$STUB_PID" ]] && kill "$STUB_PID" 2>/dev/null || true
  if [[ "$PLATFORM" == "android" ]]; then
    adb -s "$DEVICE" reverse --remove "tcp:${PORT}" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

node mobile/tool/telegram_stub.mjs "$STUB_PORT" >"$LOG_DIR/telegram-stub.log" 2>&1 &
STUB_PID=$!

node node_modules/.bin/next start -p "$PORT" -H 127.0.0.1 >"$LOG_DIR/next.log" 2>&1 &
NEXT_PID=$!

for _ in $(seq 1 60); do
  code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT}/" || true)"
  [[ "$code" == "200" || "$code" == "307" || "$code" == "308" ]] && break
  sleep 1
done
if ! curl -s -o /dev/null "http://127.0.0.1:${PORT}/"; then
  echo "Local backend did not start; see $LOG_DIR/next.log" >&2
  exit 1
fi
echo "Backend ready on http://127.0.0.1:${PORT}; Telegram stub on 127.0.0.1:${STUB_PORT}"

if [[ "$PLATFORM" == "android" ]]; then
  adb -s "$DEVICE" reverse "tcp:${PORT}" "tcp:${PORT}" >/dev/null
fi

# --- Helpers ---------------------------------------------------------------
BASE="http://127.0.0.1:${PORT}"
APP_BASE="http://localhost:${PORT}"
PASSED=()
FAILED=()

run_flutter() {
  local file="$1"; shift
  (cd mobile && flutter test "integration_test/${file}" -d "$DEVICE" --dart-define="API_BASE_URL=${APP_BASE}" -r compact "$@")
}

# On Android, --no-uninstall keeps app data between launches (tokens for uat3).
run_flutter_keep() {
  if [[ "$PLATFORM" == "android" ]]; then
    run_flutter "$@" --no-uninstall
  else
    run_flutter "$@"
  fi
}

# UAT2b logs in and leaves a session in secure storage for UAT3.
run_uat2b() {
  ensure_fixture_user
  run_flutter_keep uat2b_login_local_test.dart
}

# UAT2 test fixture: uat2b_login_local_test.dart logs in with this account.
ensure_fixture_user() {
  curl -s -o /dev/null -X POST "${BASE}/api/mobile/auth/register" \
    -H 'Content-Type: application/json' \
    -d '{"email":"uat18-local@example.com","password":"uatpassword123","confirmPassword":"uatpassword123"}' || true
}

# Logs in through the local backend and prints only the access token on stdout.
local_token() {
  UAT_BASE="$BASE" node -e '
    const { email, password } = process.env;
    fetch(process.env.UAT_BASE + "/api/mobile/auth/login", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ email, password }),
    })
      .then((r) => r.json())
      .then((j) => { if (j && j.accessToken) process.stdout.write(j.accessToken); })
      .catch(() => {});
  '
}

record() {
  if [[ "$2" == "0" ]]; then PASSED+=("$1"); echo "[PASS] $1"; else FAILED+=("$1"); echo "[FAIL] $1"; fi
}

# --- Tests -----------------------------------------------------------------
for t in "${TESTS[@]}"; do
  case "$t" in
    uat2)
      rc=0
      run_flutter uat2_auth_local_test.dart || rc=$?
      record "uat2_auth_local_test.dart" "$rc"
      ;;
    uat2b)
      rc=0
      run_uat2b || rc=$?
      record "uat2b_login_local_test.dart" "$rc"
      ;;
    uat3)
      # UAT3 reads tokens saved by UAT2b.
      run_uat2b || true
      rc=0
      run_flutter_keep uat3_restore_local_test.dart || rc=$?
      record "uat3_restore_local_test.dart" "$rc"
      ;;
    uat4)
      rc=0
      run_flutter uat4_telegram_local_test.dart || rc=$?
      record "uat4_telegram_local_test.dart" "$rc"
      ;;
    uat19)
      TOKEN="${UAT_TOKEN:-}"
      if [[ -z "$TOKEN" ]]; then
        TOKEN="$(local_token)"
      fi
      if [[ -z "$TOKEN" ]]; then
        echo "[FAIL] uat19_libbox_rtt_test.dart (no token: check UAT_EMAIL/UAT_PASSWORD)"
        FAILED+=(uat19_libbox_rtt_test.dart)
        continue
      fi
      rc=0
      (cd mobile && flutter test integration_test/uat19_libbox_rtt_test.dart -d "$DEVICE" \
        --dart-define="UAT_API=${APP_BASE}" \
        --dart-define="UAT_TOKEN=${TOKEN}" -r compact) || rc=$?
      unset TOKEN
      record "uat19_libbox_rtt_test.dart" "$rc"
      ;;
    tun0)
      rc=0
      (cd mobile && UAT_EMAIL="$UAT_EMAIL" UAT_PASSWORD="$UAT_PASSWORD" \
        bash tool/run_tun0_e2e.sh -d "$DEVICE" --api "http://127.0.0.1:${PORT}") || rc=$?
      record "tun0_e2e_test.dart" "$rc"
      ;;
  esac
done

echo "----------------------------------------"
echo "Passed: ${#PASSED[@]}; Failed: ${#FAILED[@]}"
for t in "${PASSED[@]:-}"; do [[ -n "$t" ]] && echo "  PASS $t"; done
for t in "${FAILED[@]:-}"; do [[ -n "$t" ]] && echo "  FAIL $t"; done
echo "Logs: $LOG_DIR (may contain test data; delete after use)"
[[ ${#FAILED[@]} -eq 0 ]]
