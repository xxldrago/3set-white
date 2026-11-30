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
