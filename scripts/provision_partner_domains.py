#!/usr/bin/env python3
"""Host-side worker for partner proxy domains ("прокладки").

Runs on the server next to the Compose stack. It polls the cabinet's
secret-authenticated work queue and, for each claimed domain:

  1. verifies the A record points at this host (PARTNER_DOMAIN_SERVER_IP),
  2. issues/reuses a Let's Encrypt HTTP-01 cert through the EXISTING certbot
     sidecar (shared `certbot_www` webroot volume, no new ACME code),
  3. writes a vhost into nginx/partner-domains/ that 301s to
     https://dash.3set.online/r/<referral code>,
  4. runs `nginx -t` + reload in the nginx container,
  5. reports success/failure back to the app (status + retry backoff).

Cert renewal stays with the certbot sidecar's existing 12h loop — it renews
every cert in the shared volume, including these. No ports are opened and no
new containers are added; just one cron line (see docs/DEPLOY.md).

Requires python3 (stdlib only), docker compose v2 and the repo checkout.
Usage:
    python3 scripts/provision_partner_domains.py --once
    python3 scripts/provision_partner_domains.py --loop        # every 120s
"""
from __future__ import annotations

import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

REPO = Path(__file__).resolve().parent.parent
VHOST_DIR = REPO / "nginx" / "partner-domains"
COMPOSE_FILE = REPO / "docker-compose.prod.yml"
DOMAIN_RE = re.compile(
    r"^(?=.{4,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"
)
REDIRECT_RE = re.compile(r"^https://[^/\s]+/r/3SET-[A-Z0-9]{6}$")


def log(message: str) -> None:
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    print(f"[{stamp}] {message}", flush=True)


def load_dotenv() -> None:
    """Minimal KEY=VALUE loader; real env always wins over the file."""
    path = REPO / ".env"
    if not path.exists():
        return
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.removeprefix("export ").strip()
        value = value.strip().strip('"').strip("'")
        os.environ.setdefault(key, value)


def config() -> tuple[str, str, str, str]:
    secret = os.environ.get("PARTNER_DOMAIN_PROVISIONER_SECRET", "")
    app_url = os.environ.get("APP_BASE_URL", "https://dash.3set.online").rstrip("/")
    email = os.environ.get("CERTBOT_EMAIL", "admin@3set.online")
    server_ip = os.environ.get("PARTNER_DOMAIN_SERVER_IP", "").strip()
    return secret, app_url, email, server_ip


def api(url: str, secret: str, body: dict | None = None) -> dict:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = Request(
        url,
        data=data,
        method="POST" if data is not None else "GET",
        headers={
            "x-provisioner-secret": secret,
            "content-type": "application/json",
        },
    )
    with urlopen(req, timeout=30) as response:
        return json.loads(response.read().decode("utf-8"))


def command(args: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(args, capture_output=True, text=True, timeout=600)
    if check and result.returncode != 0:
        tail = (result.stderr or result.stdout).strip().splitlines()
        detail = tail[-1] if tail else f"exit {result.returncode}"
        raise RuntimeError(f"{' '.join(args[:4])}: {detail[:300]}")
    return result


def compose() -> list[str]:
    return ["docker", "compose", "-f", str(COMPOSE_FILE)]


def dns_points_here(domain: str, server_ip: str) -> bool:
    try:
        addresses = {
            info[4][0]
            for info in socket.getaddrinfo(domain, 443, family=socket.AF_INET)
        }
    except OSError:
        return False
    if not addresses:
        return False
    return server_ip in addresses if server_ip else True


def vhost(domain: str, redirect_url: str) -> str:
    """Static template — both values are regex-validated by the caller."""
    return f"""# Managed by scripts/provision_partner_domains.py — do not edit.
# Partner domain {domain}: HTTPS + 301 to the partner's referral link.
server {{
    listen 80;
    listen [::]:80;
    server_name {domain};

    location /.well-known/acme-challenge/ {{
        root /var/www/certbot;
    }}

    location / {{
        return 301 https://$host$request_uri;
    }}
}}

server {{
    listen 443 ssl;
    listen [::]:443 ssl;
    server_name {domain};

    ssl_certificate /etc/letsencrypt/live/{domain}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/{domain}/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;

    location / {{
        return 301 {redirect_url};
    }}
}}
"""


def reload_nginx() -> None:
    command(compose() + ["exec", "-T", "nginx", "nginx", "-t"])
    command(compose() + ["exec", "-T", "nginx", "nginx", "-s", "reload"])


def issue_cert(domain: str, email: str) -> None:
    command(
        compose()
        + [
            "run",
            "--rm",
            "--entrypoint",
            "certbot",
            "certbot",
            "certonly",
            "--webroot",
            "-w",
            "/var/www/certbot",
            "--non-interactive",
            "--agree-tos",
            "--no-eff-email",
            "-m",
            email,
            "-d",
            domain,
            "--keep-until-expiring",
        ]
    )


def provision(item: dict, email: str, server_ip: str) -> tuple[bool, str | None]:
    domain = str(item.get("domain", "")).strip().lower().rstrip(".")
    status = item.get("status")
    redirect_url = str(item.get("redirectUrl", ""))
    if not DOMAIN_RE.fullmatch(domain):
        return False, "invalid_domain_from_worker"
    if status == "deleting":
        log(f"tearing down {domain}")
        target = VHOST_DIR / f"{domain}.conf"
        if target.exists():
            target.unlink()
        # Best effort: a missing/foreign cert must not block vhost removal.
        command(
            compose()
            + [
                "run",
                "--rm",
                "--entrypoint",
                "certbot",
                "certbot",
                "delete",
                "--cert-name",
                domain,
                "--non-interactive",
            ],
            check=False,
        )
        reload_nginx()
        return True, None
    if not REDIRECT_RE.fullmatch(redirect_url):
        return False, "invalid_redirect_from_worker"
    if not dns_points_here(domain, server_ip):
        return (
            False,
            f"A-record for {domain} must point to {server_ip or 'this server'} (DNS-only, no proxy)",
        )
    log(f"issuing cert for {domain} -> {redirect_url}")
    issue_cert(domain, email)
    target = VHOST_DIR / f"{domain}.conf"
    tmp = VHOST_DIR / f".{domain}.conf.tmp"
    tmp.write_text(vhost(domain, redirect_url), encoding="utf-8")
    os.replace(tmp, target)
    reload_nginx()
    return True, None


def run_once(secret: str, app_url: str, email: str, server_ip: str) -> int:
    if not secret:
        log("PARTNER_DOMAIN_PROVISIONER_SECRET is unset — nothing to do")
        return 0
    try:
        claimed = api(f"{app_url}/api/partner/domains/worker", secret)
    except (HTTPError, URLError, TimeoutError, json.JSONDecodeError) as err:
        log(f"claim failed: {err}")
        return 1
    items = claimed.get("items", [])
    if not items:
        return 0
    results = []
    for item in items:
        item_id = str(item.get("id", ""))
        domain = str(item.get("domain", ""))
        try:
            ok, error = provision(item, email, server_ip)
        except Exception as err:  # one bad domain must not block the batch
            ok, error = False, str(err)[:400]
        log(f"{domain}: {'ok' if ok else 'failed'}{'' if ok else f' — {error}'}")
        results.append({"id": item_id, "domain": domain, "ok": ok, "error": error})
    try:
        report = api(f"{app_url}/api/partner/domains/worker", secret, {"results": results})
        log(f"reported {report.get('updated', 0)} result(s)")
        return 0
    except (HTTPError, URLError, TimeoutError, json.JSONDecodeError) as err:
        log(f"report failed (will retry next run): {err}")
        return 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once", action="store_true", help="process one batch (default)")
    parser.add_argument("--loop", action="store_true", help="run every 120 seconds")
    args = parser.parse_args()
    load_dotenv()
    secret, app_url, email, server_ip = config()
    VHOST_DIR.mkdir(parents=True, exist_ok=True)
    if args.loop:
        while True:
            run_once(secret, app_url, email, server_ip)
            time.sleep(120)
    return run_once(secret, app_url, email, server_ip)


if __name__ == "__main__":
    sys.exit(main())
