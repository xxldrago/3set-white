// Partner per-link/per-promo stats: grouping and owner scoping with a faked
// Prisma client (no DB needed).
/* eslint-disable @typescript-eslint/no-explicit-any -- in-memory Prisma fake mirrors loosely typed query args */
import { beforeEach, describe, expect, it, vi } from 'vitest';

const fake = vi.hoisted(() => ({
  user: {
    findUnique: vi.fn(async () => ({ referralCode: '3SET-AAAAAA' })),
    findMany: vi.fn(async () => []),
    groupBy: vi.fn(async () => [
      { referredByCode: '3SET-BBBBBB', _count: { _all: 2 } },
    ]),
  },
  referralLink: {
    findMany: vi.fn(async () => [
      {
        id: 'link-1',
        code: '3SET-BBBBBB',
        label: 'Telegram',
        targetUserId: 7,
        createdAt: new Date(),
        target: { firstName: 'Sub', lastName: null, username: null, email: null },
      },
    ]),
  },
  referralClick: {
    groupBy: vi.fn(async ({ where }: any) =>
      where.kind === 'referral'
        ? [
            { code: '3SET-AAAAAA', _count: { _all: 5 } },
            { code: '3SET-BBBBBB', _count: { _all: 3 } },
          ]
        : [{ code: 'PROMO1', _count: { _all: 4 } }],
    ),
  },
  order: {
    findMany: vi.fn(async ({ where }: any) =>
      where.user
        ? [
            {
              finalAmount: 1000,
              balanceUsed: 100,
              user: { referredByCode: '3SET-BBBBBB' },
            },
          ]
        : [{ promoCode: 'PROMO1', finalAmount: 500, balanceUsed: 0 }],
    ),
  },
  promoCode: {
    findMany: vi.fn(async () => [
      { id: 'promo-1', code: 'PROMO1', usedCount: 2 },
    ]),
  },
  partnerDomain: { findMany: vi.fn(async () => []) },
}));

vi.mock('../../lib/prisma', () => ({ prisma: fake }));

import { loadPartnerStats, normalizePartnerStatPeriod } from '../../lib/partner-link-stats';

beforeEach(() => vi.clearAllMocks());

describe('partner-link-stats', () => {
  it('normalizes the period to the whitelist', () => {
    expect(normalizePartnerStatPeriod(7)).toBe(7);
    expect(normalizePartnerStatPeriod(999)).toBe(30);
    expect(normalizePartnerStatPeriod(undefined)).toBe(30);
  });

  it('groups clicks, registrations and paid revenue by the exact referral code', async () => {
    const stats = await loadPartnerStats(1, 30);
    expect(stats.links.map((row) => row.code)).toEqual(['3SET-AAAAAA', '3SET-BBBBBB']);
    const link = stats.links[1]!;
    expect(link).toMatchObject({
      clicks: 3,
      registrations: 2,
      purchases: 1,
      revenue: 900,
      targetUserId: 7,
    });
    // Queries are scoped to the partner's own code set — no foreign codes.
    const clickWhere = fake.referralClick.groupBy.mock.calls[0]![0] as any;
    expect(clickWhere.where.code.in).toEqual(['3SET-AAAAAA', '3SET-BBBBBB']);
    expect(clickWhere.where.kind).toBe('referral');
  });

  it('reports promo clicks and orders from owner-scoped codes', async () => {
    const stats = await loadPartnerStats(1, 30);
    expect(stats.promos[0]).toMatchObject({
      code: 'PROMO1',
      clicks: 4,
      orders: 1,
      revenue: 500,
      usedCount: 2,
    });
  });
});
