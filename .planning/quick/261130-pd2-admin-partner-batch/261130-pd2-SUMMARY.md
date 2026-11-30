---
quick_id: 261130-pd2
slug: admin-partner-batch
status: complete
---

# Summary — admin/partner batch

- **Live data:** `3set.space` bound to IlyaESIM (user 8, code `3SET-X6SYTH`);
  host worker issued the cert and the vhost now 301s to `/r/3SET-X6SYTH`.
- **Docs:** all `81.90.31.102` occurrences → `212.192.14.166`.
- **Impersonation:** `lib/auth.ts` gained signed 1h actor tokens; new
  `/api/admin/users/[id]/impersonate` + `/api/admin/impersonate` (status/stop);
  "Вход под пользователем" button in the admin user drawer and a fixed
  "Вернуться в админку" bar in the root layout. Admin/staff targets refused.
- **Users filter:** `partner` added to the directory filter whitelist, WHERE
  clause, stats and quick-filter chips/command palette.
- **Referrals:** `loadAdminReferrals` now returns `invitees` (one row per
  referred account with inviter, purchases, revenue); a new table renders them.
  The partner table also includes every `admin_users.role='partner'` row even
  with zero activity (the original complaint: 3 partners showed as 1).
- **Per-code stats:** new `referred_by_code` column set by `pinReferrer`;
  `lib/partner-link-stats.ts` groups clicks/registrations/orders/revenue by
  exact referral code and by promo code; links/promos partner pages gained
  period chips + stats columns.
- **Tests:** 14 new unit tests (impersonation helpers/route, partner filter
  route, per-code stats grouping). Typecheck and Next build pass; no new lint
  errors.
