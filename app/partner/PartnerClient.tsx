'use client';

// Standalone partner module: referral codes, partner links, partner/agent
// registration entry. Guests/participants see the program; partners get their
// personal referral code + link + stats.

import { useState } from 'react';
import Link from 'next/link';
import { t, tp } from '@/lib/i18n';
import type { ReferralSummary } from '@/lib/referrals';

interface PartnerClientProps {
  isPartner: boolean;
  summary: ReferralSummary | null;
  referralLink: string | null;
}

function rateText(rate: ReferralSummary['myRate'] | null | undefined): string {
  if (!rate) return '—';
  if (rate.kind === 'percent') return `${rate.value}%`;
  if (rate.kind === 'fixed') return `${rate.value} ₽`;
  return `${rate.value} дн.`;
}

export default function PartnerClient({ isPartner, summary, referralLink }: PartnerClientProps) {
  const [copied, setCopied] = useState(false);

  const copyReferralLink = async () => {
    if (!referralLink) return;
    try {
      await navigator.clipboard.writeText(referralLink);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      // Clipboard may be unavailable; the user can copy from the input.
    }
  };

  const steps = (
    <ol className="steps">
      <li>
        <span className="n">1</span>
        {t('home.refStep1')}
      </li>
      <li>
        <span className="n">2</span>
        {t('home.refStep2')}
      </li>
      <li>
        <span className="n">3</span>
        {t('home.refStep3')}
      </li>
    </ol>
  );

  return (
    <section className="flex flex-col gap-6">
      {/* Program intro: referral codes, partner links, agent registration. */}
      <div className="card">
        <span className="kicker">Партнёрство</span>
        <h2 className="sec-title">Стань партнёром</h2>
        <p className="muted" style={{ fontSize: 13.5, margin: 0 }}>
          {t('home.refText', { m: '₽', friendDays: tp('home.refDay', 7) })}
        </p>
        {steps}
        <div className="flex flex-wrap items-center gap-2" style={{ marginTop: 18 }}>
          <Link href="/login" className="btn btn-primary">
            {t('auth.loginViaBot')}
          </Link>
          <Link href="/login?mode=register" className="btn btn-ghost">
            {t('auth.registerCta')}
          </Link>
        </div>
      </div>

      {/* Partner module: personal referral code + link + stats. */}
      {isPartner && summary && referralLink ? (
        <div className="card">
          <span className="kicker">{t('admin.partnerTitle')}</span>
          <h2 className="sec-title">{t('admin.partnerTitle')}</h2>
          <p className="muted" style={{ fontSize: 13.5, margin: 0 }}>
            {t('admin.partnerSubtitle')}
          </p>

          <div className="mt-4 flex flex-col gap-2">
            <span className="text-sm text-muted">{t('auth.refYourLink')}</span>
            <div className="link-val" style={{ flex: 1, minWidth: 220 }}>
              <code>{referralLink}</code>
            </div>
            <button type="button" className="btn btn-primary" onClick={() => void copyReferralLink()}>
              {copied ? t('auth.refCopied') : t('auth.refCopy')}
            </button>
          </div>

          <dl className="mt-6 grid grid-cols-2 gap-2 sm:grid-cols-4">
            <div className="rounded-2xl bg-panel p-3">
              <dt className="text-xs text-muted">{t('auth.refStatsInvited')}</dt>
              <dd className="mt-1 text-lg font-semibold tabular-nums text-foreground">
                {summary.referrals}
              </dd>
            </div>
            <div className="rounded-2xl bg-panel p-3">
              <dt className="text-xs text-muted">{t('auth.refStatsEarned')}</dt>
              <dd className="mt-1 text-lg font-semibold tabular-nums text-foreground">
                {summary.earned} ₽
              </dd>
            </div>
            <div className="rounded-2xl bg-panel p-3">
              <dt className="text-xs text-muted">{t('auth.refStatsBalance')}</dt>
              <dd className="mt-1 text-lg font-semibold tabular-nums text-foreground">
                {summary.balance} ₽
              </dd>
            </div>
            <div className="rounded-2xl bg-panel p-3">
              <dt className="text-xs text-muted">{t('auth.refMyRate', { rate: rateText(summary.myRate) })}</dt>
              <dd className="mt-1 text-lg font-semibold tabular-nums text-foreground">
                {rateText(summary.myRate)}
              </dd>
            </div>
          </dl>

          <div className="mt-6">
            <Link href="/admin/partner/promos" className="btn btn-ghost">
              {t('admin.partnerPromoTitle')}
            </Link>
          </div>
        </div>
      ) : null}
    </section>
  );
}
