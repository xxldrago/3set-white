// /admin/referrals: every role='partner' row must appear in "Участники", even
// with zero clicks/regs/bonuses — otherwise 3 partners show as 1.
/* eslint-disable @typescript-eslint/no-explicit-any -- in-memory Prisma fake mirrors loosely typed query args */
import { describe, expect, it, vi } from 'vitest';

vi.mock('../../lib/referrals', () => ({
  getReferralSettings: vi.fn(async () => ({
    inviterKind: 'percent', inviterValue: 10, inviteeValue: 0,
    userMode: 'money', userDays: 5, inviteeDays: 5, partnerInviteeDays: 5, minWithdraw: 500,
  })),
}));
vi.mock('../../lib/referral-stats', () => ({
  funnelStats: vi.fn(async () => ({ clicks: 0, registrations: 0, purchases: 0, revenue: 0, devices: 0 })),
}));

const rows = [
  { id: 8, username: 'ilya', firstName: 'Ilya', telegramId: BigInt(111), email: null, referralCode: '3SET-AAAAAA', customInviterReward: null, customInviterKind: null },
  { id: 50, username: 'nata', firstName: 'Nata', telegramId: BigInt(222), email: null, referralCode: null, customInviterReward: null, customInviterKind: null },
  { id: 56, username: 'test', firstName: 'Test', telegramId: BigInt(333), email: null, referralCode: null, customInviterReward: null, customInviterKind: null },
];

vi.mock('../../lib/prisma', () => ({
  prisma: {
    withdrawal: { findMany: vi.fn(async () => []), groupBy: vi.fn(async () => []) },
    referralClick: { groupBy: vi.fn(async () => [{ ownerUserId: 8, _count: { _all: 3 } }]) },
    walletTx: { groupBy: vi.fn(async () => []), findMany: vi.fn(async () => []), aggregate: vi.fn(async () => ({ _sum: { amount: 0 } })) },
    order: { findMany: vi.fn(async () => []) },
    user: {
      groupBy: vi.fn(async () => []),
      findMany: vi.fn(async ({ where }: any) => {
        const ids = where?.OR?.[0]?.id?.in ?? [];
        const telegrams = where?.OR?.[1]?.telegramId?.in ?? [];
        return rows.filter(
          (row) => ids.includes(row.id) || telegrams.some((tid: bigint) => tid === row.telegramId),
        );
      }),
      aggregate: vi.fn(async () => ({ _sum: { bonusDays: 0 } })),
    },
    adminUser: { findMany: vi.fn(async () => [{ telegramId: BigInt(111) }, { telegramId: BigInt(222) }, { telegramId: BigInt(333) }]) },
  },
}));

import { loadAdminReferrals } from '../../lib/admin-referrals';

describe('loadAdminReferrals — partners without activity', () => {
  it('includes all three partners, not only the one with clicks', async () => {
    const data = await loadAdminReferrals();
    expect(data.partners.map((row) => row.id).sort((a, b) => a - b)).toEqual([8, 50, 56]);
    expect(data.partners.find((row) => row.id === 50)?.clicks).toBe(0);
  });
});
