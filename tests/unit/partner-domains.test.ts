// Partner proxy domains: pure validation + the host-worker queue state machine.
// Prisma is faked in-memory so these tests run without a database.
/* eslint-disable @typescript-eslint/no-explicit-any -- in-memory Prisma fake mirrors loosely typed query args */
import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.hoisted(() => {
  process.env.PARTNER_DOMAIN_PROVISIONER_SECRET = 'unit-test-provisioner-secret-1234567890';
});

type Row = {
  id: string;
  ownerId: number;
  domain: string;
  code: string;
  status: string;
  lastError: string | null;
  nextAttemptAt: Date;
  activeAt: Date | null;
  createdAt: Date;
};

const store = vi.hoisted(() => {
  const rows: Row[] = [];
  const pick = (row: Row, select?: Record<string, unknown>): Record<string, unknown> => {
    if (!select) return { ...row };
    return Object.fromEntries(Object.keys(select).map((key) => [key, (row as any)[key]]));
  };
  const match = (row: Row, where: any): boolean => {
    if (!where) return true;
    if (typeof where.id === 'string' && row.id !== where.id) return false;
    if (where.domain !== undefined && row.domain !== where.domain) return false;
    if (where.ownerId !== undefined && row.ownerId !== where.ownerId) return false;
    if (where.id?.in && !where.id.in.includes(row.id)) return false;
    if (where.status?.in && !where.status.in.includes(row.status)) return false;
    if (where.status?.not && row.status === where.status.not) return false;
    if (where.nextAttemptAt?.lte && row.nextAttemptAt > where.nextAttemptAt.lte) return false;
    return true;
  };
  return {
    rows,
    prisma: {
      partnerDomain: {
        findMany: vi.fn(async ({ where, select }: any) =>
          store.rows.filter((row) => match(row, where)).map((row) => pick(row, select)),
        ),
        findFirst: vi.fn(async ({ where }: any) => {
          const row = store.rows.find((item) => match(item, where));
          return row ? pick(row) : null;
        }),
        count: vi.fn(async ({ where }: any) => store.rows.filter((row) => match(row, where)).length),
        create: vi.fn(async ({ data, select }: any) => {
          if (store.rows.some((row) => row.domain === data.domain)) {
            const error = new Error('unique_violation') as Error & { code: string };
            error.code = 'P2002';
            throw error;
          }
          const row: Row = {
            id: `pd-${store.rows.length + 1}`,
            lastError: null,
            activeAt: null,
            createdAt: new Date(),
            nextAttemptAt: new Date(),
            status: 'pending',
            ...data,
          };
          store.rows.push(row);
          return pick(row, select);
        }),
        update: vi.fn(async ({ where, data }: any) => {
          const row = store.rows.find((item) => match(item, where));
          if (!row) throw new Error('not_found');
          Object.assign(row, data);
          return pick(row);
        }),
        updateMany: vi.fn(async ({ where, data }: any) => {
          let count = 0;
          for (const row of store.rows) {
            if (match(row, where)) {
              Object.assign(row, data);
              count += 1;
            }
          }
          return { count };
        }),
        delete: vi.fn(async ({ where }: any) => {
          const index = store.rows.findIndex((row) => match(row, where));
          if (index >= 0) store.rows.splice(index, 1);
          return pick(store.rows[index] ?? {});
        }),
      },
      user: {
        findUnique: vi.fn(async ({ where }: any) =>
          where.id === 1 ? { referralCode: '3SET-AAAAAA' } : null,
        ),
        findMany: vi.fn(async () => [
          {
            id: 2,
            referralCode: '3SET-BBBBBB',
            firstName: 'Sub',
            lastName: null,
            username: null,
            email: 'sub@example.com',
          },
        ]),
      },
      referralLink: {
        findMany: vi.fn(async () => [
          {
            code: '3SET-CCCCCC',
            label: 'Telegram',
            target: { firstName: 'Sub', lastName: null, username: null, email: null },
          },
        ]),
      },
    },
  };
});

vi.mock('../../lib/prisma', () => ({ prisma: store.prisma }));

import {
  applyPartnerDomainResults,
  claimPartnerDomainWork,
  createPartnerDomain,
  deletePartnerDomain,
  isProvisionerConfigured,
  isProvisionerSecret,
  listAttachableCodes,
  normalizePartnerDomain,
  partnerDomainRedirectUrl,
} from '../../lib/partner-domains';

beforeEach(() => {
  store.rows.length = 0;
});

describe('partner-domains - validation', () => {
  it('normalizes pasted domains and rejects unsafe values', () => {
    expect(normalizePartnerDomain(' HTTPS://VPN.Example.COM/promo?x=1 ')).toBe('vpn.example.com');
    expect(normalizePartnerDomain('a.example.co.uk.')).toBe('a.example.co.uk');
    expect(normalizePartnerDomain('127.0.0.1')).toBeNull();
    expect(normalizePartnerDomain('*.example.com')).toBeNull();
    expect(normalizePartnerDomain('partner.3set.online')).toBeNull();
    expect(normalizePartnerDomain('-bad.example.com')).toBeNull();
    expect(normalizePartnerDomain('bad-.example.com')).toBeNull();
  });

  it('builds a fixed redirect target and guards the worker secret', () => {
    expect(partnerDomainRedirectUrl('3SET-AAAAAA')).toBe('http://localhost:3000/r/3SET-AAAAAA');
    expect(isProvisionerConfigured()).toBe(true);
    expect(isProvisionerSecret('unit-test-provisioner-secret-1234567890')).toBe(true);
    expect(isProvisionerSecret('wrong')).toBe(false);
    expect(isProvisionerSecret(null)).toBe(false);
  });

  it('lists only codes the partner is allowed to attach', async () => {
    const codes = await listAttachableCodes(1);
    expect(codes.map((row) => row.code)).toEqual([
      '3SET-AAAAAA',
      '3SET-CCCCCC',
      '3SET-BBBBBB',
    ]);
    expect(codes[0]?.label).toBe('Моя ссылка');
  });
});

describe('partner-domains - binding lifecycle', () => {
  it('creates a pending binding and rejects foreign codes / duplicate domains', async () => {
    const created = await createPartnerDomain(1, {
      domain: 'vpn.example.com',
      code: '3SET-CCCCCC',
    });
    expect(created.ok).toBe(true);
    if (created.ok) expect(created.row.status).toBe('pending');

    expect((await createPartnerDomain(1, { domain: 'other.example.com', code: '3SET-ZZZZZZ' })).ok).toBe(false);
    const duplicate = await createPartnerDomain(1, {
      domain: 'vpn.example.com',
      code: '3SET-AAAAAA',
    });
    expect(duplicate.ok).toBe(false);
    if (!duplicate.ok) expect(duplicate.reason).toBe('taken');
    expect(store.rows).toHaveLength(1);
  });

  it('claims due work with a lease and applies success/failure/deletion results', async () => {
    await createPartnerDomain(1, { domain: 'vpn.example.com', code: '3SET-AAAAAA' });
    const claimed = await claimPartnerDomainWork();
    expect(claimed).toHaveLength(1);
    expect(claimed[0]?.redirectUrl).toBe('http://localhost:3000/r/3SET-AAAAAA');
    // Leased rows are not claimed twice.
    expect(await claimPartnerDomainWork()).toHaveLength(0);

    const id = claimed[0]!.id;
    expect(
      await applyPartnerDomainResults([
        { id, domain: 'vpn.example.com', ok: false, error: 'dns_missing' },
      ]),
    ).toBe(1);
    expect(store.rows[0]?.status).toBe('failed');
    expect(await claimPartnerDomainWork()).toHaveLength(0); // 15-minute backoff

    expect(
      await applyPartnerDomainResults([{ id, domain: 'vpn.example.com', ok: true }]),
    ).toBe(1);
    expect(store.rows[0]?.status).toBe('active');

    // Active rows need worker teardown before their DB row disappears.
    expect(await deletePartnerDomain(1, id)).toBe(true);
    expect(store.rows[0]?.status).toBe('deleting');
    expect(await claimPartnerDomainWork()).toHaveLength(1);
    expect(
      await applyPartnerDomainResults([{ id, domain: 'vpn.example.com', ok: true }]),
    ).toBe(1);
    expect(store.rows).toHaveLength(0);
  });

  it('ignores mismatched worker results (id + domain must agree)', async () => {
    await createPartnerDomain(1, { domain: 'vpn.example.com', code: '3SET-AAAAAA' });
    const [item] = await claimPartnerDomainWork();
    expect(
      await applyPartnerDomainResults([
        { id: item!.id, domain: 'evil.example.com', ok: true },
      ]),
    ).toBe(0);
    expect(store.rows[0]?.status).toBe('pending');
  });
});
