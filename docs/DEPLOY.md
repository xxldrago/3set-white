# 3set-white — Deploy Runbook (OPS-01)

Production deploy of the single-server topology to **212.192.14.166**, public
cabinet **`dash.3set.online`**, White Label subscription host
**`sub.my.3set.online` → 144.31.93.193** (ARTEMIDA's IP, not ours).

> **Secret hygiene (D-77):** every real secret lives only in the server `.env`
> (mode `0600`) and a secret manager. Nothing in this runbook, the Dockerfile,
> the Compose file, the Nginx config, or the scripts contains a real secret —
> all placeholders are generated on the server. The root password is rotated and
> moved to the secret manager; SSH key access replaces password auth.

---

## 1. Prerequisites

On the server (`212.192.14.166`):

- Docker Engine + the Compose v2 plugin (`docker compose version`).
- The repo checked out at `/opt/3set-white` (or set `BACKUP_DIR` accordingly).
- SSH key access (password auth disabled); the rotated root password lives in
  the secret manager only.

## 2. Server `.env` (secrets, never committed)

Create `/opt/3set-white/.env` with `chmod 600`:

```bash
# In /opt/3set-white, as root
touch .env && chmod 600 .env
openssl rand -hex 32   # -> SESSION_SECRET
openssl rand -hex 24   # -> WEBHOOK_SECRET (>=16 chars)
openssl rand -hex 24   # -> DB_PASSWORD
openssl rand -hex 16   # -> CRON_SECRET (optional; closes /api/cron/reconcile if unset)
```

Populate the required vars (see `.env.example` for the full list). Required by
the fail-fast schema: `BOT_TOKEN`, `BOT_TEST_TOKEN`, `DATABASE_URL`,
`SESSION_SECRET` (≥32), `WEBHOOK_SECRET` (≥16), `ARTEMIDA_API_KEY`,
`PLATEGA_MERCHANT_ID`, `PLATEGA_SECRET`. Also set in prod: `DB_PASSWORD`,
`BOT_MODE=webhook`, `ADMIN_TELEGRAM_IDS`, `WHITELABEL_HOST=sub.my.3set.online`,
`ARTEMIDA_LOW_BALANCE_RUB`. The Compose `web.environment` override rewrites
`DATABASE_URL` to the internal `db` host, but a value must still be present.

## 3. DNS checklist (Pitfall 6 / A8)

In Cloudflare:

| Record | Type | Value | Proxy |
|--------|------|-------|-------|
| `dash.3set.online` | A | `212.192.14.166` | **DNS only (grey cloud)** for first cert issuance |
| `sub.my.3set.online` | A | `144.31.93.193` | **DNS only (grey cloud)** |

- **No AAAA** records on either name. Verify: `dig AAAA sub.my.3set.online`
  must return **empty** (else paid users' sub-links break).
- `dash.3set.online` stays DNS-only (grey cloud) for HTTP-01 first issuance; it
  may be re-proxied after the cert is issued, but DNS-only avoids Platega /
  Telegram webhook origin-IP surprises.

## 4. First TLS issuance (one-off)

The certbot sidecar only *renews*; first issuance is manual. Stop nginx so
certbot can bind 80 for HTTP-01:

```bash
cd /opt/3set-white
docker compose -f docker-compose.prod.yml stop nginx
docker compose -f docker-compose.prod.yml run --rm certbot certonly \
  --standalone -d dash.3set.online \
  --agree-tos --no-eff-email -m you@example.com --preferred-challenges http
docker compose -f docker-compose.prod.yml up -d nginx
```

The sidecar loop then renews via webroot (`/.well-known/acme-challenge/`).

## 5. Deploy

```bash
cd /opt/3set-white
scripts/backup.sh            # ALWAYS back up first (Pitfall 7)
scripts/deploy.sh            # git pull -> build -> up -d
```

Migrations run in the image entrypoint (`prisma migrate deploy`, forward-only —
never `migrate dev` in prod). First boot also runs `prisma generate` in the
builder, so the generated Prisma 7 client is present.

### Landing static performance (nginx)

The landing is a static site served from `/var/www/3set.online` by the **host**
nginx (`/etc/nginx/sites-enabled/3set-landing.conf`, repo copy:
`nginx/3set-landing.conf` — byte-identical, synced 2026-10-29). It is not the
Compose nginx: `docker-compose.prod.yml` mounts only `dash.3set.online.conf`.
`nginx/3set.online.conf` is legacy and must not be used for the landing.

Deploy it with:

```bash
rsync -az --delete landing/ root@<host>:/var/www/3set.online/
```

Repo `landing/` is the canonical copy since 2026-10-29 (server ↔ repo diff is
empty, `privacy/` and `terms/` included). Notes on `--delete`:

- It removes `index.html.bak-*` and `._*` files that only exist on the host —
  those are editor/OS leftovers, not content; deleting them is intended.
- Never point `--delete` at a docroot that still holds content missing from the
  repo, or the legal pages and backups go with it (this happened during the
  2026-10-29 Metrika deploy and was caught by a dry run first).


Three edge settings carry most of the speed:

- **gzip + brotli for text assets** — Ubuntu ships `gzip_types` commented out,
  so only HTML is compressed. Apply `nginx/nginx-http-perf.conf` inside the
  `http { }` block of `/etc/nginx/nginx.conf`; brotli needs the
  `libnginx-mod-http-brotli-filter` and `libnginx-mod-http-brotli-static`
  packages (Ubuntu 24.04).
- **Cache-Control** — immutable assets (`woff2/webp/png/...`) get 1 year
  `immutable`, `css/js` 7 days, HTML 5 minutes. Without it every visit
  revalidates all fonts and images.
- **HTTP/2** — add `http2` to every `listen ... 443 ssl` on the host. Mixing
  HTTP/2 and non-HTTP/2 listeners on the same address:port logs
  "protocol options redefined" and can downgrade the shared listener to 1.1.

## 6. Webhooks + Telegram delivery (must be HTTPS on dash.3set.online)

- **Telegram uses LONG POLLING (`BOT_MODE=polling`), not a webhook.** Telegram
  never delivers inbound webhook POSTs to this host's IP: no SYN from
  `149.154.0.0/16` or `91.108.4.0/22` ever reaches it (verified with tcpdump
  while `getWebhookInfo` reported `Connection timed out`); port 443 itself is
  reachable from the internet. The old host `64.188.97.106` did receive
  deliveries (`200`) until the 2026-10-08 migration, so this is a change in the
  delivery path, not a defect in the app. Polling only needs OUTBOUND calls,
  which work (they go through the Cloudflare worker `TELEGRAM_API_ROOT`).
  - Before switching back to webhook mode, confirm with `tcpdump` that Telegram
    ranges actually reach the box, and revert `BOT_MODE` in `.env`.
  - `deleteWebhook` must be issued when switching to polling — `getUpdates`
    fails with a conflict while a webhook is registered.
- **Platega:** set the callback URL in the Platega LK to
  `https://dash.3set.online/api/platega/callback` (header-verified, no signature).
  Platega reaches us fine — only Telegram's inbound path is affected.

## 7. Backup schedule + restore (D-78)

Cron (daily), as root:

```cron
0 3 * * * cd /opt/3set-white && scripts/backup.sh
# analytics nightly rollup (D-13): 03:05 — 03:00 belongs to pg_dump
5 3 * * * curl -fsS -X POST -H "x-cron-secret: $CRON_SECRET" https://dash.3set.online/api/cron/analytics
# RFM nightly recompute (D-11): 03:10 — after analytics rollup
10 3 * * * curl -fsS -X POST -H "x-cron-secret: $CRON_SECRET" https://dash.3set.online/api/cron/rfm
```

- DB: `pg_dump` gzip to `/opt/3set-white/backups/db-<stamp>.sql.gz`.
- Uploads: ticket-attachment volume archive `uploads-<stamp>.tar.gz`.
- Retention: `+7` days pruned (`BACKUP_DIR`/`RETENTION_DAYS` overridable).
- **Copy both off-box** (the single server is also the only copy otherwise).

### Analytics rollup + backfill (ANL-15 / D-13 / D-14)

- The nightly cron above re-rolls the last 7 MSK days (upsert is absolute — re-running never distorts values). First check the cron secret is set in `.env` (`CRON_SECRET=…`) and a fetch returns 200 after deploy:
  `curl -sS -X POST -H "x-cron-secret: $CRON_SECRET" -o /dev/null -w '%{http_code}\n' https://dash.3set.online/api/cron/analytics`.
- One-off history backfill (after first deploy, or after a data fix):

  ```bash
  docker compose -f docker-compose.prod.yml exec web npx tsx scripts/backfill-analytics.ts
  ```

  Defaults to iterating from the first paid-order day through yesterday (MSK),
  printed and upserted in month chunks; safe to re-run.
- Confirm `tsx` is present in the image before trying the backfill:
  `docker compose -f docker-compose.prod.yml exec web npx tsx --version`
  (Pitfall 10 — the runner only has standalone + copied `scripts/`/`node_modules`).

Restore (dry run): `gunzip -c db-<stamp>.sql.gz | docker compose -f docker-compose.prod.yml exec -T db psql -U setwhite setwhite`.

## 8. Rollback (Pitfall 7 — honest caveat)

```bash
scripts/rollback.sh /opt/3set-white/backups/db-<pre-deploy>.sql.gz
```

This restores the pre-deploy `pg_dump` AND checks out the previous commit.

> **An image redeploy alone does NOT roll back a migration.** Prisma has no
> automatic production rollback. The DB restore reverses a bad migration only
> if the dump predates it (plain-format dumps do not drop objects the migration
> added); otherwise ship a **forward-fix migration** and redeploy.

## 8b. Partner proxy domains ("прокладки")

Partners can bind their own domain to a referral link in
`/admin/partner/domains`. The partner creates an **A record → this server**
(DNS-only / grey cloud; no AAAA, no proxy during issuance). The app stores the
binding with status `pending`; a host-side worker does the TLS + nginx work.

One-time owner setup on the server:

1. In `/opt/3set-white/.env` add:
   ```bash
   PARTNER_DOMAIN_PROVISIONER_SECRET=$(openssl rand -hex 24)
   PARTNER_DOMAIN_SERVER_IP=212.192.14.166   # the A-record value shown to partners
   CERTBOT_EMAIL=admin@3set.online         # used for Let's Encrypt registration
   ```
   The web container reads the same `.env` — no restart-specific config beyond
   `docker compose -f docker-compose.prod.yml up -d`.
2. The Compose nginx now mounts `./nginx/partner-domains:/etc/nginx/partner-domains:ro`
   and `default.conf` includes `partner-domains/*.conf`. Redeploy once:
   `scripts/deploy.sh` (the directory is in git, generated `.conf` files are
   gitignored).
3. Install the cron line (runs as root, needs docker compose + python3):
   ```cron
   */2 * * * * cd /opt/3set-white && python3 scripts/provision_partner_domains.py --once >> /var/log/partner-domains.log 2>&1
   ```
   For a continuous daemon instead: `python3 scripts/provision_partner_domains.py --loop`.

What the worker does per claimed domain: verifies the A record, issues/reuses
an HTTP-01 cert via the **existing** certbot sidecar (`--webroot -w
/var/www/certbot`), writes a vhost 301 → `https://dash.3set.online/r/<code>`,
runs `nginx -t` + reload, and reports the result. Retry on failure is 15 min;
the existing 12h certbot renewal loop covers these certs too. Without the
secret the worker API answers 503 and domains stay `pending` — safe default.

## 8c. App-link association check (hourly cron)

`scripts/check-app-links.mjs` checks the two files Apple and Google fetch
themselves: `/.well-known/assetlinks.json` and
`/.well-known/apple-app-site-association`. It fails on a non-200 status, a
redirect, any content type other than `application/json`, invalid JSON, a
wrong identity (`com.u3set.mobile`, `<TEAMID>.com.3set.mobile`) or a path
scope wider than `/reset/confirm`.

It checks **every host the app claims**, not just the cabinet: the hosts come
from `mobile/android/app/src/main/AndroidManifest.xml` (`android:host` in the
`autoVerify` intent-filter) and `mobile/ios/Runner/Runner.entitlements`
(`applinks:` entries), and each host gets both files. Google and Apple fetch
the association files per host, so `3set.online` answering 404 while
`dash.3set.online` is healthy still breaks App Links / Universal Links. A host
listed here must therefore actually serve the files: the Compose nginx does
this by proxying `/.well-known/` on `3set.online` to `web:3000` (the same
`public/.well-known` copy the cabinet serves), so there is only one file to
update when the Play fingerprint or Team ID changes.

`scripts/deploy.sh` runs it right after `up -d`, so a deploy that breaks the
files fails visibly. The hourly job below covers the rest of the time: a proxy
or nginx change made between deploys (redirect, rewritten content type, stale
file) would otherwise break verification silently.

Manual run. The strict form fails while the Play fingerprint / Team ID are
still placeholders (`REPLACE_WITH…`, `TEAMID`):

```bash
cd /opt/3set-white
npm run check:app-links                                      # every claimed host
node scripts/check-app-links.mjs https://dash.3set.online      # one host only
node scripts/check-app-links.mjs http://127.0.0.1:3001         # the web container
```

The first line prints `APP_LINKS_BASES: https://3set.online https://dash.3set.online`
so the covered hosts are visible in the cron log; an explicit argument or
`APP_LINKS_BASE_URL` overrides discovery for a single-origin check.

### Editing the vhost needs a container recreate

`docker-compose.prod.yml` bind-mounts the vhost as a **single file**
(`./nginx/dash.3set.online.conf:/etc/nginx/conf.d/default.conf`), and Docker
pins that file's inode when the container is created. A pull or an edit rewrites
the path, so `nginx -s reload` — and `deploy.sh`'s `up -d`, which only recreates
services whose definition changed — keeps serving the **old** content while
`nginx -t` on the host validates the **new** file. That is how the 3set.online
`.well-known` block looked deployed but still answered 404. After touching that
file:

```bash
docker compose -f docker-compose.prod.yml -f docker-compose.ports.yml \
  up -d --force-recreate nginx
# proof the container sees the edit, then the real URLs:
docker compose -f docker-compose.prod.yml -f docker-compose.ports.yml \
  exec -T nginx grep -c 'App-link associations' /etc/nginx/conf.d/default.conf
curl -sS -o /dev/null -w '%{http_code} %{content_type}\n' \
  https://3set.online/.well-known/apple-app-site-association
```

### Cron (hourly at :07)

Each run appends a timestamped result block to `/var/log/app-links-check.log`
and writes a syslog line (`logger -t app-links-check`) when the check exits
non-zero. A failing run also DMs the administrators through the Bot API, using
`BOT_TOKEN` and `ADMIN_TELEGRAM_IDS` from `.env` (`TELEGRAM_API_ROOT` is
honoured, so a blocked egress still works through the worker; secrets are never
printed). Only a timeout, a dropped connection or a proxy 5xx is retried;
`ECONNREFUSED`, `ENOTFOUND` and a blocked port fail on the very first attempt
and are logged as that errno, so a dead endpoint cannot hold the job for two
timeouts. `ADMIN_TELEGRAM_IDS` must list the telegram id of the `admin_users`
row whose role is `administrator` (the same allow-list also seeds the first
admin row), comma-separated for several recipients; a run that reaches a chat
logs `APP_LINKS_NOTIFIED chat <id>`, so the delivery is verifiable from the
cron log. `APP_LINKS_NOTIFY=0` silences the DM, and
`APP_LINKS_REQUEST_TIMEOUT_MS` (default 15000) aborts each request so a proxy
that accepts the connection and never answers cannot stall the hourly job.
`APP_LINKS_ALLOW_PLACEHOLDERS=1` keeps the still-pending identifiers as
warnings only — the same mode the deploy step uses — so a real proxy regression
stands out (and does not DM anyone); remove that variable to make placeholders
fatal.

Install (idempotent, keeps the existing crontab):

```bash
crontab -l > /tmp/ct
grep -q check-app-links.mjs /tmp/ct || cat >> /tmp/ct <<'CRON'
# 3set-white: verify /.well-known app-link files hourly between deploys
7 * * * * cd /opt/3set-white && { echo "--- $(date -Is)"; APP_LINKS_ALLOW_PLACEHOLDERS=1 /usr/bin/node scripts/check-app-links.mjs || logger -t app-links-check "app-link association check failed"; } >> /var/log/app-links-check.log 2>&1
CRON
crontab /tmp/ct && rm -f /tmp/ct
```

### Log rotation

The log is bounded by a logrotate drop-in. `su root root` is required: on this
host logrotate refuses `/var/log` paths without it (parent directory
permissions).

```bash
install -m 644 /dev/stdin /etc/logrotate.d/app-links-check <<'ROTATE'
/var/log/app-links-check.log {
    su root root
    weekly
    rotate 4
    compress
    missingok
    notifempty
    copytruncate
}
ROTATE
logrotate -d /etc/logrotate.d/app-links-check   # dry run, parses the config
```

### Verifying the schedule

```bash
tail -5 /var/log/app-links-check.log                  # latest OK / WARN / FAIL lines
grep app-links-check /var/log/syslog                  # failures only
journalctl -u cron --since "-5min" | grep check-app-links   # cron really ran it
```

To confirm the job fires without waiting for :07, add a temporary `* * * * *`
copy of the line writing to `/tmp/cron-probe.log`, wait a minute, check the
file and the `CRON` line in the journal, then remove that entry and keep the
hourly one. A failing run looks like `APP_LINKS_FAIL: <url>: content-type …`
with exit code 1 — that is the signal that verification is broken, not noise to
ignore.

## 9. Monitoring checklist (D-78)

- **Health:** `curl -f https://dash.3set.online/api/health` → `200`
  (`{ status:"ok", worker:true }`).
- **Worker:** `worker` must be `true`; if `false`, the outbox/broadcast/reminder
  drain is down.
- **ARTEMIDA balance:** watch `/admin` balance chip vs `ARTEMIDA_LOW_BALANCE_RUB`;
  `critical` (≤ 0) stops key issuance.
- **Disk/log caps:** `docker system df`; JSON logs are capped 10m×3 (Pitfall 8).
- **Cert renewals:** `docker compose -f docker-compose.prod.yml logs certbot`.

## 10. Dockerfile fixes (resolved this plan)

1. **Build-stage env:** the builder now sets non-secret placeholder ENV
   (`BOT_TOKEN=build-placeholder`, etc.) so `next build` passes the fail-fast
   `lib/env.ts` without any real secret in the image.
2. **Generated Prisma client:** the runner copies
   `--from=builder /app/generated ./generated` (Prisma 7 emits the client there)
   with a `next.config.ts` `outputFileTracingIncludes` entry as insurance.
