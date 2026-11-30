// /admin/partner/links — generate and copy referral links for the partner
// themself and for each direct subpartner. A subpartner link carries the
// subpartner's own code, so the buyer is attributed to them; the partner pays
// that subpartner the percent chosen here out of their own income, and keeps
// the rest (the ledger floors the residual at zero).
import Link from 'next/link';
import CopyButton from '@/components/CopyButton';
import PartnerDomainsManager from '@/components/admin/PartnerDomainsManager';
import PartnerLinksManager from '@/components/admin/PartnerLinksManager';
import SubpartnerRateForm from '@/components/admin/SubpartnerRateForm';
import { requirePartnerUserId } from '@/lib/admin-partner';
import { env } from '@/lib/env';
import { loadPartnerDomainsView } from '@/lib/partner-domains';
import { loadPartnerStats, normalizePartnerStatPeriod } from '@/lib/partner-link-stats';
import { getReferralSummary, listPartnerLinks, listSubpartnerLinks } from '@/lib/referrals';

export const dynamic = 'force-dynamic';

const CARD = 'flex flex-col gap-3 rounded-2xl border border-line p-6';

function rateText(rate: { kind: string; value: number }): string {
  if (rate.kind === 'percent') return `${rate.value}% с оборота`;
  if (rate.kind === 'fixed') return `${rate.value} ₽ за заказ`;
  return `${rate.value} дн. за заказ`;
}

export default async function PartnerLinksPage({
  searchParams,
}: {
  searchParams?: Promise<{ period?: string }>;
}) {
  const userId = await requirePartnerUserId();
  const period = normalizePartnerStatPeriod(Number((await searchParams)?.period));
  const [summary, subpartners, links, stats, domainView] = await Promise.all([
    getReferralSummary(userId),
    listSubpartnerLinks(userId),
    listPartnerLinks(userId),
    loadPartnerStats(userId, period),
    loadPartnerDomainsView(userId),
  ]);
  const ownLink = `${env.APP_BASE_URL}/signup?ref=${summary.code}`;
  const statByCode = new Map(stats.links.map((row) => [row.code, row]));
  const ownStats = statByCode.get(summary.code);
  // The cap for a subpartner percent: nobody can promise more than they earn.
  const maxPercent = summary.myRate.kind === 'percent' ? summary.myRate.value : null;

  return (
    <section className="flex flex-col gap-6">
      <div className="flex flex-col gap-1">
        <h2 className="text-xl font-semibold text-foreground">Реферальные ссылки</h2>
        <p className="text-sm text-muted">
          Ваша ссылка и ссылки ваших субпартнёров. Каждая ссылка несёт код владельца —
          покупки по ней закрепляются за ним автоматически.
        </p>
      </div>

      <div className="flex flex-wrap items-center gap-2">
        <span className="text-sm text-muted">Период статистики:</span>
        {[7, 30, 90, 365].map((days) => (
          <Link
            key={days}
            href={`/admin/partner/links?period=${days}`}
            className={`rounded-lg border border-line px-3 py-1.5 text-sm transition-colors ${
              period === days ? 'bg-foreground text-lime' : 'text-muted hover:text-foreground'
            }`}
          >
            {days} дн.
          </Link>
        ))}
      </div>

      <div className={CARD}>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-col gap-1">
            <h3 className="text-base font-semibold text-foreground">Ваша ссылка</h3>
            <p className="text-sm text-muted">
              Код <span className="font-mono text-foreground">{summary.code}</span> · ваша ставка:{' '}
              <span className="text-foreground">{rateText(summary.myRate)}</span>
            </p>
          </div>
          <CopyButton value={ownLink} />
        </div>
        <code className="break-all rounded-xl bg-panel p-3 font-mono text-sm text-foreground">
          {ownLink}
        </code>
        <div className="grid grid-cols-2 gap-2 text-center sm:grid-cols-4">
          {[
            ['Клики', ownStats?.clicks ?? 0],
            ['Регистрации', ownStats?.registrations ?? 0],
            ['Оплаты', ownStats?.purchases ?? 0],
            ['Оборот', `${ownStats?.revenue ?? 0} ₽`],
          ].map(([label, value]) => (
            <div key={String(label)} className="flex flex-col gap-1 rounded-xl bg-panel p-3">
              <span className="text-xs text-muted">{label}</span>
              <b className="text-lg tabular-nums text-foreground">{value}</b>
            </div>
          ))}
        </div>
      </div>

      <div className={CARD}>
        <div className="flex flex-col gap-1">
          <h3 className="text-base font-semibold text-foreground">Мои ссылки</h3>
          <p className="text-sm text-muted">
            Создавайте сколько нужно: отдельная ссылка на каждый канал, объявление или
            субпартнёра. У каждой свой код — все регистрации и оплаты по ней закрепляются за
            выбранным аккаунтом автоматически, статистика и начисления идут как обычно.
          </p>
        </div>
        <PartnerLinksManager
          baseUrl={env.APP_BASE_URL}
          ownUserId={userId}
          links={links.map((row) => ({
            id: row.id,
            code: row.code,
            label: row.label,
            targetUserId: row.targetUserId,
            targetName: row.targetName,
          }))}
          subpartners={subpartners.map((row) => ({
            userId: row.userId,
            displayName: row.displayName,
            email: row.email,
          }))}
          stats={Object.fromEntries(stats.links.map((row) => [row.code, {
            clicks: row.clicks,
            registrations: row.registrations,
            purchases: row.purchases,
            revenue: row.revenue,
          }]))}
        />
      </div>

      <div className={CARD}>
        <div className="flex flex-col gap-1">
          <h3 className="text-base font-semibold text-foreground">Свои домены (прокладки)</h3>
          <p className="text-sm text-muted">
            Привяжите свой домен к любой из ссылок выше: HTTPS-сертификат и редирект настроятся
            автоматически. Полная страница —{' '}
            <Link href="/admin/partner/domains" className="text-foreground underline">
              Управление доменами
            </Link>
            .
          </p>
        </div>
        <PartnerDomainsManager
          domains={domainView.domains}
          codes={domainView.codes}
          serverIp={env.PARTNER_DOMAIN_SERVER_IP ?? null}
          appUrl={env.APP_BASE_URL.replace(/\/+$/, '')}
        />
      </div>

      <div className={CARD}>
        <div className="flex flex-col gap-1">
          <h3 className="text-base font-semibold text-foreground">Ссылки субпартнёров</h3>
          <p className="text-sm text-muted">
            Передайте субпартнёру его ссылку и выберите, какой процент от своего дохода ему
            платить. Остаток разницы остаётся вам, начисление идёт автоматически после каждой
            оплаты.
            {maxPercent !== null && (
              <>
                {' '}
                Максимум для вас — <span className="text-foreground">{maxPercent}%</span>.
              </>
            )}
          </p>
        </div>
        {subpartners.length === 0 ? (
          <p className="text-sm text-muted">
            Субпартнёров пока нет. Пригласите первого по своей ссылке — он появится здесь
            вместе со своей ссылкой.
          </p>
        ) : (
          <div className="overflow-x-auto rounded-2xl border border-line">
            <table className="w-full min-w-[48rem] text-left text-sm">
              <thead>
                <tr className="border-b border-line">
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">
                    Субпартнёр
                  </th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">
                    Код
                  </th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">Клики</th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">Рег.</th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">Оплаты</th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">Оборот</th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">
                    Ссылка
                  </th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">
                    Процент субпартнёру
                  </th>
                  <th scope="col" className="px-3 py-2 font-semibold text-muted">
                    <span className="sr-only">Копировать</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {subpartners.map((row) => {
                  const link = `${env.APP_BASE_URL}/signup?ref=${row.code}`;
                  const s = statByCode.get(row.code);
                  return (
                    <tr key={row.userId} className="border-b border-line last:border-0">
                      <td className="px-3 py-3 align-middle">
                        <div className="flex flex-col">
                          <span className="font-medium text-foreground">
                            {row.displayName ?? row.email ?? `#${row.userId}`}
                          </span>
                          {row.email && row.displayName && (
                            <span className="text-xs text-muted">{row.email}</span>
                          )}
                        </div>
                      </td>
                      <td className="px-3 py-3 align-middle font-mono text-xs">{row.code}</td>
                      <td className="px-3 py-3 align-middle tabular-nums">{s?.clicks ?? 0}</td>
                      <td className="px-3 py-3 align-middle tabular-nums">{s?.registrations ?? 0}</td>
                      <td className="px-3 py-3 align-middle tabular-nums">{s?.purchases ?? 0}</td>
                      <td className="px-3 py-3 align-middle tabular-nums">{s?.revenue ?? 0} ₽</td>
                      <td className="px-3 py-3 align-middle">
                        <code className="break-all font-mono text-xs text-muted">{link}</code>
                      </td>
                      <td className="px-3 py-3 align-middle">
                        <SubpartnerRateForm
                          userId={row.userId}
                          initialPercent={row.partnerPercent}
                          maxPercent={maxPercent}
                        />
                      </td>
                      <td className="px-3 py-3 align-middle">
                        <CopyButton value={link} />
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </section>
  );
}
