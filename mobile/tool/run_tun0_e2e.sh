#!/usr/bin/env bash
# Repeatable E2E `tun0` proof (NOT unit). `set -euo pipefail` + RX/TX compare.
#
# Real APK + Android VpnService TUN + local BFF + mock relay of real provider
# links. Rebuilds harness: `flutter test tun0_e2e_test.dart` runs in background
# while `adb` reads kernel `tun0` counters (app cannot read /proc itself).
# `tun0_e2e_test.dart` does NOT stop the tunnel in tearDown; we capture `tun0`
# BEFORE/AFTER real load while still connected, then `wait` for the test.
#
# Captures `ip -s link show tun0` + `/proc/net/dev tun0`, asserts:
#   RX bytes+packets grow, TX bytes+packets grow, errors=0, dropped=0,
#   no SIGABRT, no `Cannot invoke native callback outside an isolate`,
#   no `missing default interface`. No secrets printed.
#
# NOT verified in this environment. Requires emulator/device + `adb` +
# `flutter` + `adb reverse tcp:3200 tcp:3200` + local BFF + mock + temporary
# NON-COMMITTED debug `usesCleartextTraffic` for http://127.0.0.1:3200.
#
#   cd mobile && tool/run_tun0_e2e.sh -d emulator-5554 --api http://127.0.0.1:3200
set -euo pipefail

DEVICE="emulator-5554"
API="http://127.0.0.1:3200"
APP_PACKAGE="com.u3set.mobile"
LOAD_WAIT_SECS="${LOAD_WAIT_SECS:-15}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--device) DEVICE="$2"; shift 2;;
    --api) API="$2"; shift 2;;
    *) echo "unknown arg"; exit 2;;
  esac
done

: "${UAT_EMAIL:?UAT_EMAIL env required}"
: "${UAT_PASSWORD:?UAT_PASSWORD env required}"
# Secrets only via dart-define at runtime; never echoed or committed.

adb -s "$DEVICE" reverse tcp:3200 tcp:3200 || true
adb -s "$DEVICE" logcat -c || true

# tun0 -> "RX_BYTES RX_PKTS RX_ERRS RX_DROP TX_BYTES TX_PKTS TX_ERRS TX_DROP"
snapshot() {
  local line
  line="$(adb -s "$DEVICE" shell cat /proc/net/dev 2>/dev/null | grep tun0 || true)"
  if [[ -z "$line" ]]; then echo "0 0 0 0 0 0 0 0"; return; fi
  printf '%s\n' "$line" | tr ':' ' ' | awk '{print $2,$3,$4,$5,$10,$11,$12,$13}'
}

echo "=== ip -s link show tun0 BEFORE ==="
adb -s "$DEVICE" shell ip -s link show tun0 2>/dev/null || true

# Run the real integration test in background; it logs in + connects + no stop.
flutter test integration_test/tun0_e2e_test.dart \
  -d "$DEVICE" \
  --dart-define="API_BASE_URL=$API" \
  --dart-define="UAT_EMAIL=$UAT_EMAIL" \
  --dart-define="UAT_PASSWORD=$UAT_PASSWORD" &
FLUTTER_PID=$!

# Wait until a real `tun0` exists AND the test had time to connect; then load.
for _ in $(seq 1 60); do
  if adb -s "$DEVICE" shell ip -s link show tun0 >/dev/null 2>&1; then break; fi
  sleep 1 || true
done
sleep 5 || true

LOAD_BEFORE="$(snapshot)"
echo "=== tun0 LOAD-BEFORE ==="; echo "$LOAD_BEFORE"
echo "=== ip -s link show tun0 LOAD-BEFORE ==="; adb -s "$DEVICE" shell ip -s link show tun0 2>/dev/null || true

# Real load through the tunnel; no secrets in URL.
adb -s "$DEVICE" shell am start -a android.intent.action.VIEW \
  -d "https://www.wikipedia.org/?x=$(date +%s)" >/dev/null 2>&1 || true
adb -s "$DEVICE" shell sleep "$LOAD_WAIT_SECS" 2>/dev/null || sleep "$LOAD_WAIT_SECS"

LOAD_AFTER="$(snapshot)"
echo "=== tun0 LOAD-AFTER ==="; echo "$LOAD_AFTER"
echo "=== ip -s link show tun0 LOAD-AFTER ==="; adb -s "$DEVICE" shell ip -s link show tun0 2>/dev/null || true

echo "=== tun0 AFTER ==="
adb -s "$DEVICE" shell ip -s link show tun0 2>/dev/null || true

# Crash / routing checks on logcat.
if adb -s "$DEVICE" logcat -d 2>/dev/null \
    | grep -E 'SIGABRT|Cannot invoke native callback outside an isolate'; then
  echo "FAIL: native crash detected" >&2; kill "$FLUTTER_PID" 2>/dev/null || true; exit 1
fi
if adb -s "$DEVICE" logcat -d 2>/dev/null | grep 'missing default interface'; then
  echo "FAIL: missing default interface" >&2; kill "$FLUTTER_PID" 2>/dev/null || true; exit 1
fi

# set -e + RX/TX numeric comparison (RX bytes+pkts, TX bytes+pkts; errs/drop==0).
read -r b_rx_bytes b_rx_pkts b_rx_errs b_rx_drop b_tx_bytes b_tx_pkts b_tx_errs b_tx_drop <<<"$LOAD_BEFORE"
read -r a_rx_bytes a_rx_pkts a_rx_errs a_rx_drop a_tx_bytes a_tx_pkts a_tx_errs a_tx_drop <<<"$LOAD_AFTER"

fail() { echo "FAIL: $1" >&2; kill "$FLUTTER_PID" 2>/dev/null || true; exit 1; }

[[ "$a_rx_bytes" -gt "$b_rx_bytes" ]] || fail "RX bytes did not grow ($b_rx_bytes -> $a_rx_bytes)"
[[ "$a_rx_pkts"  -gt "$b_rx_pkts"  ]] || fail "RX packets did not grow ($b_rx_pkts -> $a_rx_pkts)"
[[ "$a_tx_bytes" -gt "$b_tx_bytes" ]] || fail "TX bytes did not grow ($b_tx_bytes -> $a_tx_bytes)"
[[ "$a_tx_pkts"  -gt "$b_tx_pkts"  ]] || fail "TX packets did not grow ($b_tx_pkts -> $a_tx_pkts)"
[[ "$a_rx_errs" -eq 0 && "$a_tx_errs" -eq 0 ]] || fail "tun0 errors nonzero RX=$a_rx_errs TX=$a_tx_errs"
[[ "$a_rx_drop" -eq 0 && "$a_tx_drop" -eq 0 ]] || fail "tun0 dropped nonzero RX=$a_rx_drop TX=$a_tx_drop"

# Wait for the integration test itself; propagate its status under `set -e`.
wait "$FLUTTER_PID"

echo "OK: tun0 RX/TX grew, errors=0 dropped=0, no crash, no missing default interface; test passed"
