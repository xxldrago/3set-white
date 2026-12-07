#!/usr/bin/env bash
# deploy.sh — production deploy for 3set-white (D-76): git pull → build → up -d.
# Migrations run inside the image entrypoint (`prisma migrate deploy`, forward-only).
#
# BOTH compose files are mandatory. `docker-compose.ports.yml` carries the
# host-side `127.0.0.1:3001->3000` publish that the host nginx proxies to;
# dropping it recreates the web container without that mapping and takes the
# whole cabinet down with 502 (it happened once — never deploy with one file).
#
# Secrets are read only from the server `.env` (gitignored) and are never
# printed. Run `scripts/backup.sh` BEFORE deploying (see docs/DEPLOY.md).
set -euo pipefail

# Absolute path to this script, taken before the cd: the deploy re-executes
# itself after `git pull` when the pull rewrote this very file.
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

cd "$(dirname "$0")/.."

COMPOSE="docker compose -f docker-compose.prod.yml -f docker-compose.ports.yml"

echo "==> git pull"
SELF_BEFORE="$(git hash-object "$SELF" 2>/dev/null || true)"
git pull --ff-only

# bash reads a script lazily, so a pull that rewrites this file leaves the
# running copy finishing on the old body and new steps (the app-link check) get
# skipped silently — that happened on 2026-12-07. Re-exec on the new version.
if [ -z "${DEPLOY_SELF_RESTARTED:-}" ] && [ -n "$SELF_BEFORE" ] \
  && [ "$SELF_BEFORE" != "$(git hash-object "$SELF" 2>/dev/null || true)" ]; then
  echo "==> deploy.sh changed by git pull; restarting on the new version"
  export DEPLOY_SELF_RESTARTED=1
  exec bash "$SELF" "$@"
fi

echo "==> build images"
$COMPOSE build

echo "==> start services (migrations run in the web entrypoint)"
# `up -d` recreates changed containers; the web entrypoint runs
# `prisma migrate deploy && node server.js` on every start.
$COMPOSE up -d

echo "==> verify app-link association files"
# 200 + application/json and no redirect: Apple and Google fetch these URLs
# directly, so a broken proxy must fail the deploy. Pending TEAMID/REPLACE_WITH
# ids only warn here (the strict run is `npm run check:app-links`).
APP_LINKS_ALLOW_PLACEHOLDERS=1 node scripts/check-app-links.mjs

echo "==> verify containers"
$COMPOSE ps

echo "Deploy complete. Webhook/DNS/monitoring steps: docs/DEPLOY.md"
echo "Reminder: run scripts/backup.sh BEFORE the next deploy."
