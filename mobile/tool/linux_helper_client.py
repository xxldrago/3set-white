#!/usr/bin/env python3
"""One JSON-line request to the 3set Linux helper socket.

Used by tool/linux_tunnel_smoke.sh and handy for manual checks:

    python3 tool/linux_helper_client.py '{"cmd":"ping"}'

The token is read from /var/lib/3set-vpn/endpoint.json as the current user, so
run it as the app user to prove that user's grant works.
"""
import json
import socket
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: linux_helper_client.py '<json request>'", file=sys.stderr)
        return 2
    endpoint = json.load(open("/var/lib/3set-vpn/endpoint.json", encoding="utf-8"))
    request = json.loads(sys.argv[1])
    request["token"] = endpoint["token"]

    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client.settimeout(30)
    client.connect(endpoint["socket"])
    client.sendall((json.dumps(request) + "\n").encode("utf-8"))
    data = b""
    while b"\n" not in data:
        chunk = client.recv(65536)
        if not chunk:
            break
        data += chunk
    client.close()
    print(data.split(b"\n")[0].decode("utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
