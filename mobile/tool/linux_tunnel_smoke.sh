#!/usr/bin/env bash
# Live Linux test for the 3set VPN client.
#
# Proves the identity and the tunnel on a real Linux host:
#   * installs the root helper and names a standard user as the app user
#   * endpoint.json and the socket belong to that user alone
#   * another standard user can read neither the endpoint nor the token
#   * the app user pings the service and starts a real TUN
#   * the interface and the default route appear, then come back on stop
#
# Usage: sudo tool/linux_tunnel_smoke.sh [-Bundle <bundle-dir>]
#   bundle-dir  default: build/linux/x64/debug/bundle
set -euo pipefail

MOBILE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="${MOBILE_DIR}/build/linux/x64/debug/bundle"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -Bundle|--bundle)
      BUNDLE="$2"
      shift 2
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

DATA_DIR=/var/lib/3set-vpn
PROBE_USER=3setprobe
OTHER_USER=3setother
CLIENT="${MOBILE_DIR}/tool/linux_helper_client.py"

step() { echo "== $*"; }
fail() {
  echo "SMOKE TEST FAILED: $*" >&2
  exit 1
}

if [ "$(id -u)" -ne 0 ]; then
  fail "run this script as root (it installs a system service)"
fi

HELPER="${BUNDLE}/3setvpnhelper"
[ -x "${HELPER}" ] || fail "no 3setvpnhelper in ${BUNDLE}"
[ -f "${BUNDLE}/libboxshim.so" ] || fail "no libboxshim.so in ${BUNDLE}"
[ -f "${CLIENT}" ] || fail "no helper client at ${CLIENT}"
# The probe users run the client as themselves, so it must live where everyone
# can read it: CI checks the repository out under a private home directory.
CLIENT_FOR_USERS=/tmp/3set-helper-client.py
install -m 0644 "${CLIENT}" "${CLIENT_FOR_USERS}"

# ---------- users ----------
step "create the standard installer and other local users"
for user in "${PROBE_USER}" "${OTHER_USER}"; do
  if ! id "${user}" >/dev/null 2>&1; then
    useradd --create-home --shell /bin/bash "${user}"
  fi
done
PROBE_UID="$(id -u "${PROBE_USER}")"
OTHER_UID="$(id -u "${OTHER_USER}")"
echo "installer user: ${PROBE_USER} (uid ${PROBE_UID})"

as_user() {
  local user="$1"
  shift
  su "${user}" -s /bin/bash -c "$*"
}

# ---------- install ----------
step "install the helper service as the app does"
# A container without PID 1 systemd cannot register the unit; the helper then
# only prepares its files and the fallback below starts it directly.
if [ -d /run/systemd/system ]; then
  "${HELPER}" install "${PROBE_UID}" >/dev/null
else
  THREESET_SKIP_SYSTEMD=1 "${HELPER}" install "${PROBE_UID}" >/dev/null
fi
# systemd may be absent in a container; fall back to running the service
# directly so the rest of the test still exercises the real helper.
if ! systemctl is-active --quiet 3set-vpn-helper 2>/dev/null; then
  echo "systemd service is not active; starting the helper directly"
  "${DATA_DIR}/3setvpnhelper" run >/tmp/3set-helper.log 2>&1 &
fi

for _ in $(seq 1 80); do
  [ -f "${DATA_DIR}/endpoint.json" ] && break
  sleep 0.25
done
if [ ! -f "${DATA_DIR}/endpoint.json" ]; then
  sed -n '1,20p' /tmp/3set-helper.log 2>/dev/null || true
  fail "the helper wrote no endpoint.json"
fi

# ---------- IPC file ownership ----------
step "IPC file ownership"
ENDPOINT_OWNER="$(stat -c '%U' "${DATA_DIR}/endpoint.json")"
ENDPOINT_MODE="$(stat -c '%a' "${DATA_DIR}/endpoint.json")"
echo "endpoint.json owner: ${ENDPOINT_OWNER} mode ${ENDPOINT_MODE}"
[ "${ENDPOINT_OWNER}" = "${PROBE_USER}" ] || fail "endpoint.json is not owned by ${PROBE_USER}"
[ "${ENDPOINT_MODE}" = "400" ] || fail "endpoint.json mode is ${ENDPOINT_MODE}, expected 400"

TOKEN_OWNER="$(stat -c '%U' "${DATA_DIR}/auth.token")"
TOKEN_MODE="$(stat -c '%a' "${DATA_DIR}/auth.token")"
echo "auth.token owner: ${TOKEN_OWNER} mode ${TOKEN_MODE}"
[ "${TOKEN_OWNER}" = "root" ] || fail "auth.token is not owned by root"
[ "${TOKEN_MODE}" = "600" ] || fail "auth.token mode is ${TOKEN_MODE}, expected 600"

step "the installer user (the app user) reads the endpoint and pings the service"
as_user "${PROBE_USER}" "python3 '${CLIENT_FOR_USERS}' '{\"cmd\":\"ping\"}'" >/tmp/3set-ping.json
cat /tmp/3set-ping.json
grep -q '"ok":true' /tmp/3set-ping.json || fail "the app user could not ping the helper"
PING_VERSION="$(python3 -c 'import json,sys; print(json.load(open("/tmp/3set-ping.json")).get("version",""))')"
[ "${PING_VERSION}" = "2" ] || fail "ping version is '${PING_VERSION}', expected 2"

step "another standard user cannot read the endpoint or the token"
if as_user "${OTHER_USER}" "cat '${DATA_DIR}/endpoint.json'" >/dev/null 2>&1; then
  fail "the other user could read endpoint.json"
fi
echo "other user: cannot read endpoint.json"
if as_user "${OTHER_USER}" "cat '${DATA_DIR}/auth.token'" >/dev/null 2>&1; then
  fail "the other user could read auth.token"
fi
echo "other user: cannot read auth.token"
if as_user "${OTHER_USER}" "python3 '${CLIENT_FOR_USERS}' '{\"cmd\":\"ping\"}'" >/dev/null 2>&1; then
  fail "the other user could connect to the helper socket"
fi
echo "other user: cannot connect to the helper socket"

# ---------- tunnel ----------
step "start the tunnel"
CONFIG="$(mktemp /tmp/3set-config.XXXXXX.json)"
chmod 644 "${CONFIG}"
cat >"${CONFIG}" <<'JSON'
{
  "log": {"level": "warn"},
  "inbounds": [
    {
      "type": "tun",
      "tag": "tun-in",
      "address": ["172.19.0.1/30"],
      "mtu": 1500,
      "dns_mode": "hijack",
      "dns_address": ["172.19.0.2"],
      "auto_route": true,
      "strict_route": false,
      "stack": "gvisor"
    }
  ],
  "outbounds": [{"type": "direct", "tag": "direct"}],
  "route": {"rules": [], "final": "direct"}
}
JSON
START_REPLY="$(as_user "${PROBE_USER}" "python3 '${CLIENT_FOR_USERS}' '$(python3 -c 'import json,sys; print(json.dumps({"cmd":"start","config":json.load(open(sys.argv[1]))}))' "${CONFIG}")'")"
echo "start reply: ${START_REPLY}"
grep -q '"ok":true' <<<"${START_REPLY}" || fail "the helper refused the config"

for _ in $(seq 1 60); do
  ip link show 3set >/dev/null 2>&1 && break
  sleep 0.5
done
ip link show 3set >/dev/null 2>&1 || fail "interface 3set did not appear"
ip -brief addr show 3set
echo "-- default route:"
ip route show default
echo "-- policy rules:"
ip rule show
echo "-- tunnel routes:"
ip route show table all | grep '3set' || true
# sing-tun keeps the main default route and steers traffic with policy rules
# and its own table when strict_route is off, so either form is a pass.
if ip route show default | grep -q '3set'; then
  echo "traffic follows the tunnel through the main table"
elif ip route show table all | grep -q 'dev 3set'; then
  echo "traffic follows the tunnel through a policy table"
else
  fail "no route sends traffic into 3set"
fi

TRAFFIC="$(as_user "${PROBE_USER}" "python3 '${CLIENT_FOR_USERS}' '{\"cmd\":\"traffic\"}'")"
echo "traffic reply: ${TRAFFIC}"
grep -q '"available":true' <<<"${TRAFFIC}" || fail "traffic counters are not available"

step "stop the tunnel"
STOP_REPLY="$(as_user "${PROBE_USER}" "python3 '${CLIENT_FOR_USERS}' '{\"cmd\":\"stop\"}'")"
echo "stop reply: ${STOP_REPLY}"
for _ in $(seq 1 60); do
  ip link show 3set >/dev/null 2>&1 || break
  sleep 0.5
done
if ip link show 3set >/dev/null 2>&1; then
  fail "interface 3set is still present after stop"
fi
ip route show default
if ip route show default | grep -q '3set'; then
  fail "the default route still points at 3set after stop"
fi
echo "after stop: network restored"

rm -f "${CONFIG}" /tmp/3set-ping.json "${CLIENT_FOR_USERS}"
echo "SMOKE TEST PASSED"
