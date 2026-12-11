import type { Metadata } from 'next';
import PartnerClient from './PartnerClient';
import { getSessionUser, type SessionUser } from '@/lib/session';
import { getAdminRole } from '@/lib/admin-auth';
import { getReferralSettings, getReferralSummary, type ReferralSummary } from '@/lib/referrals';
import { logger } from '@/lib/logger';
import { env } from '@/lib/env';
import { prisma } from '@/lib/prisma';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Партнёрство — 3set VPN',
  description:
    'Приглашай друзей в 3set VPN и получай вознаграждение. Реферальные коды, партнёрские ссылки и регистрация партнёра.',
};

// Standalone partner module: referral codes, partner links and the
// partner/agent registration entry. Guests see the program; signed-in
// partners get their personal referral code + link + stats below.
export default async function PartnerPage() {
  const user: SessionUser | null = await getSessionUser();
  let isPartner = false;
  let summary: ReferralSummary | null = null;

  if (user?.userId) {
    if (user.telegramId) {
      try {
        isPartner = (await getAdminRole(user.telegramId)) === 'partner';
      } catch {
        // Cosmetic: an admin lookup failure must not take the page down.
      }
    }
    if (isPartner) {
      try {
        summary = await getReferralSummary(user.userId);
      } catch {
        // Cosmetic: a referral-summary failure must not take the page down.
        logger.error({ route: 'partner', outcome: 'referral_summary_failed' });
      }
    }
  }

  const referralLink = summary ? `${env.APP_BASE_URL}/signup?ref=${summary.code}` : null;

  let activeKeys = 0;
  try {
    activeKeys = await prisma.keyCache.count({
      where: { isTrial: false, expiresAt: { gt: new Date() } },
    });
  } catch {
    // Cosmetic counter only — never fail the page on a count query.
  }

  // Real referral policy (days granted to the invited account), so the copy
  // never hardcodes a bonus that the settings no longer match.
  let inviteeDays = 5;
  try {
    inviteeDays = (await getReferralSettings()).inviteeDays;
  } catch {
    // Cosmetic: fall back to the default copy.
  }

  return (
    <PartnerClient
      isPartner={isPartner}
      summary={summary}
      referralLink={referralLink}
      legalBaseUrl={env.LEGAL_BASE_URL}
      activeKeys={activeKeys}
      inviteeDays={inviteeDays}
    />
  );
}
