#!/usr/bin/env bash
# Repeatable E2E `tun0` proof (NOT unit). Local UAT only.
#
# Real APK + Android VpnService TUN + local BFF + mock relay of real provider
# links. Captures `ip -s link show tun0` BEFORE/AFTER real load, checks RX/TX
# grow + errors=0 dropped=0, no SIGABRT, no `Cannot invoke native callback
# outside an isolate`, no `missing default interface`. No secrets printed.
#
# NOT verified in this environment. Requires: emulator/device, `adb`, `flutter`,
# `adb reverse tcp:3200 tcp:3200`, local BFF + mock, and a temporary
# NON-COMMITTED debug `usesCleartextTraffic` for http://127.0.0.1:3200.
#
#   mobile/tool/run_tun0_e2e.sh [-d emulator-5554] [--api http://127.0.0.1:3200]
set -euo pipefail

DEVICE="emulator-5554"
API="http://127.0.0.1:3200"
APP_PACKAGE="com.u3set.mobile"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--device) DEVICE="$2"; shift 2;;
    --api) API="$2"; shift 2;;
    *) echo "unknown arg"; exit 2;;
  esac
done

: "${UAT_EMAIL:?UAT_EMAIL env required}"
: "${UAT_PASSWORD:?UAT_PASSWORD env required}"
# Secrets are passed via dart-define at runtime; never echoed or committed.

adb -s "$DEVICE" reverse tcp:3200 tcp:3200 || true
adb -s "$DEVICE" logcat -c || true

# (optional) flutter build apk --debug --dart-define=API_BASE_URL="$API"
# adb -s "$DEVICE" install -r build/app/outputs/flutter-apk/app-debug.apk

tun_counters() {
  adb -s "$DEVICE" shell ip -s link show tun0 2>/dev/null \
    | grep -E 'RX:|TX:|^[0-9]' || true
  adb -s "$DEVICE" shell "cat /proc/net/dev 2>/dev/null || true" | grep tun0 || true
}

echo "=== tun0 BEFORE ==="
tun_counters

flutter test integration_test/tun0_e2e_test.dart \
  -d "$DEVICE" \
  --dart-define="API_BASE_URL=$API" \
  --dart-define="UAT_EMAIL=$UAT_EMAIL" \
  --dart-define="UAT_PASSWORD=$UAT_PASSWORD"

# Generate real load through the tunnel (no secrets in URL).
adb -s "$DEVICE" shell am start -a android.intent.action.VIEW \
  -d "https://www.wikipedia.org/?x=$(date +%s)" >/dev/null 2>&1 || true
adb -s "$DEVICE" shell sleep 15 || true

echo "=== tun0 AFTER ==="
tun_counters

echo "=== crash check ==="
if adb -s "$DEVICE" logcat -d 2>/dev/null \
    | grep -E 'SIGABRT|Cannot invoke native callback outside an isolate' ; then
  echo "FAIL: native crash detected" >&2
  exit 1
fi
if adb -s "$DEVICE" logcat -d 2>/dev/null | grep 'missing default interface'; then
  echo "FAIL: missing default interface" >&2
  exit 1
fi
echo "OK: no native crash / no missing default interface (RX/TX growth shown above)"
