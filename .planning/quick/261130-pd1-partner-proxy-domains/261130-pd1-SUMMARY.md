---
quick_id: 261130-pd1
slug: partner-proxy-domains
status: complete
---

# Summary — Partner proxy domains

Implemented the full feature end-to-end.

- **DB:** `partner_domains` table (domain unique, owner, code, status, backoff,
  last error, active timestamp) + migration `20261130000000_partner_domains`.
- **Service (`lib/partner-domains.ts`):** strict domain normalization (rejects
  IP/wildcards/our own `3set.online` space), attachable-code resolution (own,
  partner links, direct subpartners), 10-per-partner / 200-global caps,
  claim/lease and result state machine, constant-time worker secret.
- **APIs:** partner-scoped CRUD and a secret-guarded host-worker queue
  (503 when the secret is unset, 401 on mismatch).
- **Redirect:** `/r/[code]` records a `partner_domain` click, pins a signed-in
  visitor, forwards to `/signup?ref=<code>`. Middleware now treats both
  `panel.` and `dash.` as cabinet hosts so `/r/…` stays on the cabinet origin.
- **Cabinet:** `/admin/partner/domains` with DNS instructions, code picker,
  status table, polling for pending/deleting rows, and partner nav/dashboard links.
- **Provisioning:** host-side `scripts/provision_partner_domains.py` reuses the
  existing certbot webroot sidecar, installs a 301 vhost into the new nginx
  include directory, reloads nginx and reports results. Compose mounts the
  directory read-only; generated `.conf` files are gitignored. Deploy runbook
  documents the one-time cron install.
- **Tests:** 13 new unit tests (service state machine + both route contracts).
  Typecheck, lint (no new errors), and Next build pass.

Owner-side remaining: add the two env vars, redeploy, install the cron line,
then smoke-test a real partner domain.
