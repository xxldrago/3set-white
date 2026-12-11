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


def build_request(argv: list[str]) -> dict:
    if len(argv) == 1:
        return json.loads(argv[0])
    if argv[0] == "start" and len(argv) == 2:
        config = json.load(open(argv[1], encoding="utf-8"))
        return {"cmd": "start", "config": config}
    if len(argv) == 1 and argv[0] in ("ping", "stop", "status", "traffic"):
        return {"cmd": argv[0]}
    raise ValueError("bad arguments")


def main() -> int:
    if len(sys.argv) < 2:
        print(
            "usage: linux_helper_client.py '<json request>' | ping | stop | "
            "status | traffic | start <config.json>",
            file=sys.stderr,
        )
        return 2
    endpoint = json.load(open("/var/lib/3set-vpn/endpoint.json", encoding="utf-8"))
    try:
        request = build_request(sys.argv[1:])
    except ValueError as error:
        print(f"bad arguments: {error}", file=sys.stderr)
        return 2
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
