---
quick_id: 261130-pd3
slug: links-domain-balance
status: complete
---

# Summary — links domain binding + balance adjustment

- `lib/partner-domains.ts` gained `loadPartnerDomainsView(userId)`; both
  `/admin/partner/domains` and `/admin/partner/links` now use it.
- `/admin/partner/links` renders `PartnerDomainsManager` with the same
  owner-scoped codes, server IP and domain rows as the dedicated page.
- Added a source-contract unit test for the links page.
- Live DB: a `-100` `admin_adjustment` wallet row was appended for user 8
  (IlyaESIM) referencing the old E2E `referral_bonus` row, bringing the balance
  to 0 without deleting history.
