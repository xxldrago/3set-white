// The partner links page must expose domain binding, not only the separate
// /admin/partner/domains page. Source contract test (server component).
import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';

const SOURCE = readFileSync(
  new URL('../../app/admin/partner/links/page.tsx', import.meta.url),
  'utf8',
);

describe('/admin/partner/links — domain binding', () => {
  it('loads the partner domain view', () => {
    expect(SOURCE).toContain('loadPartnerDomainsView(userId)');
  });

  it('renders the domain manager island with owner-scoped props', () => {
    expect(SOURCE).toContain('<PartnerDomainsManager');
    expect(SOURCE).toContain('domains={domainView.domains}');
    expect(SOURCE).toContain('codes={domainView.codes}');
    expect(SOURCE).toContain('serverIp={env.PARTNER_DOMAIN_SERVER_IP');
  });
});
