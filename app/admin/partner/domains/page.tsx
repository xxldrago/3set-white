// /admin/partner/domains — bind a partner-owned domain ("прокладка") to one
// of the partner's referral links. The partner sets the A record themselves;
// the host worker issues TLS and installs the 301 vhost (see DEPLOY.md).
import PartnerDomainsManager from '@/components/admin/PartnerDomainsManager';
import { requirePartnerUserId } from '@/lib/admin-partner';
import { env } from '@/lib/env';
import { listAttachableCodes, listPartnerDomains } from '@/lib/partner-domains';
import { ensureReferralCode } from '@/lib/referrals';

export const dynamic = 'force-dynamic';

const CARD = 'flex flex-col gap-3 rounded-2xl border border-line p-6';

export default async function PartnerDomainsPage() {
  const userId = await requirePartnerUserId();
  await ensureReferralCode(userId);
  const [domains, codes] = await Promise.all([
    listPartnerDomains(userId),
    listAttachableCodes(userId),
  ]);

  return (
    <section className="flex flex-col gap-6">
      <div className="flex flex-col gap-1">
        <h2 className="text-xl font-semibold text-foreground">Свои домены (прокладки)</h2>
        <p className="text-sm text-muted">
          Привяжите свой домен к реферальной ссылке: сертификат HTTPS и редирект на вашу
          ссылку настроятся автоматически.
        </p>
      </div>

      <div className={CARD}>
        <PartnerDomainsManager
          domains={domains.map((row) => ({
            id: row.id,
            domain: row.domain,
            code: row.code,
            status: row.status,
            lastError: row.lastError,
            createdAt: row.createdAt.toISOString(),
            activeAt: row.activeAt?.toISOString() ?? null,
          }))}
          codes={codes}
          serverIp={env.PARTNER_DOMAIN_SERVER_IP ?? null}
          appUrl={env.APP_BASE_URL.replace(/\/+$/, '')}
        />
      </div>
    </section>
  );
}
