// CAB-01 cache-first read vectors (D-29 / T-02-14): the rendered status is
// derived from `expiresAt` against `now`, never from the stored status string;
// `revalidateKeys` upserts by the unique (userId, keyId) pair without
// duplicating rows. Runs against the real local Postgres (auth-flow.test.ts
// integration style) with a spied `artemida.listKeys` so no network is hit.
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { artemida, type NormalizedKey } from '../../lib/artemida';
import {
  getKeyForUser,
  getSubscriptionForUser,
  listDevices,
  listKeys,
  revalidateKeys,
  sanitizeKeyName,
} from '../../lib/keys-service';
import { prisma } from '../../lib/prisma';

const TELEGRAM_ID = BigInt('200000040');
const OTHER_TELEGRAM_ID = BigInt('200000041');
const DAY = 86_400_000;

function key(overrides: Partial<NormalizedKey> & { id: string }): NormalizedKey {
  return {
    name: null,
    status: 'active',
    isTrial: false,
    expiresAt: null,
    deviceLimit: null,
    devices: null,
    subscriptionUrl: null,
    customerRef: null,
    trafficUsedBytes: null,
    trafficLimitBytes: null,
    ...overrides,
  };
}

async function cleanupUser(telegramId: bigint): Promise<void> {
  const user = await prisma.user.findUnique({
    where: { telegramId },
    select: { id: true },
  });
  if (user) await prisma.keyCache.deleteMany({ where: { userId: user.id } });
  await prisma.user.deleteMany({ where: { telegramId } });
}

async function cleanup(): Promise<void> {
  await cleanupUser(TELEGRAM_ID);
  await cleanupUser(OTHER_TELEGRAM_ID);
}

describe('sanitizeKeyName — provider brand never reaches a user surface', () => {
  it('strips the real provider name, including the Greek Xi homoglyph', () => {
    // `api_ARTΞMIDA API` is what the provider actually stores (verified in the
    // production keys_cache table). A literal "ARTEMIDA" match alone misses it.
    expect(sanitizeKeyName('api_ARTΞMIDA API')).toBeNull();
    expect(sanitizeKeyName('api_ARTEMIDA API')).toBeNull();
    expect(sanitizeKeyName('Artemida VPN')).toBeNull();
    expect(sanitizeKeyName('api_client_845912')).toBeNull();
  });

  it('keeps genuine user-facing names intact', () => {
    expect(sanitizeKeyName('Мой домашний VPN')).toBe('Мой домашний VPN');
    expect(sanitizeKeyName('ART VPN')).toBe('ART VPN');
    expect(sanitizeKeyName('3set VPN')).toBe('3set VPN');
  });

  it('returns null for an absent name so callers pick their own default', () => {
    expect(sanitizeKeyName(null)).toBeNull();
    expect(sanitizeKeyName(undefined)).toBeNull();
    expect(sanitizeKeyName('')).toBeNull();
  });
});

describe('keys-service — cache-first subscription list (D-29)', () => {
  let userId: number;
  let otherUserId: number;

  beforeAll(async () => {
    await cleanup();
    const [user, other] = await Promise.all([
      prisma.user.create({ data: { telegramId: TELEGRAM_ID }, select: { id: true } }),
      prisma.user.create({ data: { telegramId: OTHER_TELEGRAM_ID }, select: { id: true } }),
    ]);
    userId = user.id;
    otherUserId = other.id;
  });

  afterAll(async () => {
    vi.restoreAllMocks();
    await cleanup();
  });

  it('derives statusKind from expiresAt, never the stored status string', async () => {
    await prisma.keyCache.deleteMany({ where: { userId } });
    const now = Date.now();
    await prisma.keyCache.createMany({
      data: [
        // Stored status LIES in both directions; expiry must win.
        { userId, keyId: 'k_active', status: 'expired', expiresAt: new Date(now + 30 * DAY) },
        { userId, keyId: 'k_expiring', status: 'active', expiresAt: new Date(now + 1 * DAY) },
        { userId, keyId: 'k_expired', status: 'active', expiresAt: new Date(now - DAY) },
        { userId, keyId: 'k_unknown', status: 'active', expiresAt: null },
      ],
    });

    const rendered = await listKeys(TELEGRAM_ID);
    const byId = new Map(rendered.map((r) => [r.id, r]));

    expect(byId.get('k_active')?.statusKind).toBe('active');
    expect(byId.get('k_expiring')?.statusKind).toBe('expiring');
    expect(byId.get('k_expired')?.statusKind).toBe('expired');
    expect(byId.get('k_unknown')?.statusKind).toBe('unknown');
    // An expired key can never render as active (prohibition).
    expect(rendered.find((r) => r.id === 'k_expired')?.statusKind).not.toBe('active');
  });

  it('orders active → expiring → expired → pending → unknown', async () => {
    await prisma.keyCache.deleteMany({ where: { userId } });
    const now = Date.now();
    await prisma.keyCache.createMany({
      data: [
        { userId, keyId: 'k_unknown', status: 'weird', expiresAt: null },
        { userId, keyId: 'k_expired', status: 'active', expiresAt: new Date(now - DAY) },
        { userId, keyId: 'k_pending', status: 'pending', expiresAt: null },
        { userId, keyId: 'k_expiring', status: 'active', expiresAt: new Date(now + DAY) },
        { userId, keyId: 'k_active', status: 'active', expiresAt: new Date(now + 30 * DAY) },
      ],
    });

    const rendered = await listKeys(TELEGRAM_ID);
    expect(rendered.map((r) => r.statusKind)).toEqual([
      'active',
      'expiring',
      'expired',
      'pending',
      'unknown',
    ]);
  });

  it('preserves the isTrial badge flag and maps cache fields', async () => {
    await prisma.keyCache.deleteMany({ where: { userId } });
    await prisma.keyCache.create({
      data: {
        userId,
        keyId: 'k_trial',
        name: 'Trial',
        status: 'active',
        isTrial: true,
        expiresAt: new Date(Date.now() + DAY),
        deviceLimit: 2,
        devices: 1,
        subscriptionUrl: 'https://example.test/sub',
        customerRef: 'ref-1',
        trafficUsedBytes: BigInt(1024),
        trafficLimitBytes: null,
      },
    });

    const [rendered] = await listKeys(TELEGRAM_ID);
    expect(rendered?.isTrial).toBe(true);
    expect(rendered?.name).toBe('Trial');
    expect(rendered?.devices).toBe(1);
    expect(rendered?.deviceLimit).toBe(2);
    expect(rendered?.trafficUsedBytes).toBe(1024);
    expect(rendered?.subscriptionUrl).toBe('https://example.test/sub');
  });

  it('revalidateKeys upserts by unique (userId, keyId) without duplicating', async () => {
    await prisma.keyCache.deleteMany({ where: { userId } });
    const ownedRef = String(TELEGRAM_ID);
    const listKeysSpy = vi.spyOn(artemida, 'listKeys').mockResolvedValue({
      items: [
        key({
          id: 'k_sync_1',
          name: 'First',
          expiresAt: new Date(Date.now() + 5 * DAY).toISOString(),
          customerRef: ownedRef,
        }),
        key({
          id: 'k_sync_2',
          name: 'Second',
          expiresAt: new Date(Date.now() + 6 * DAY).toISOString(),
          customerRef: ownedRef,
        }),
      ],
      count: 2,
      query: '',
    });

    await revalidateKeys(TELEGRAM_ID);

    // Second refresh updates (not inserts) an existing unique pair.
    listKeysSpy.mockResolvedValue({
      items: [
        key({
          id: 'k_sync_1',
          name: 'First updated',
          expiresAt: new Date(Date.now() + 5 * DAY).toISOString(),
          customerRef: ownedRef,
        }),
      ],
      count: 1,
      query: '',
    });
    await revalidateKeys(TELEGRAM_ID);

    const rows = await prisma.keyCache.findMany({
      where: { userId },
      orderBy: { keyId: 'asc' },
    });
    expect(rows).toHaveLength(2); // no duplicate row for k_sync_1
    const first = rows.find((r) => r.keyId === 'k_sync_1');
    expect(first?.name).toBe('First updated');
    expect(first?.lastSyncedAt).toBeInstanceOf(Date);
  });

  it("ownership: revalidateKeys(A) never mirrors B's key into A's cache", async () => {
    await prisma.keyCache.deleteMany({ where: { userId: { in: [userId, otherUserId] } } });
    vi.spyOn(artemida, 'listKeys').mockResolvedValue({
      items: [key({ id: 'KEY_B', customerRef: String(OTHER_TELEGRAM_ID) })],
      count: 1,
      query: '',
    });

    await revalidateKeys(TELEGRAM_ID);

    const aRows = await prisma.keyCache.findMany({ where: { userId } });
    expect(aRows).toHaveLength(0);
  });

  it('ownership: a mixed account-wide list populates each user only with their own keys', async () => {
    await prisma.keyCache.deleteMany({ where: { userId: { in: [userId, otherUserId] } } });
    vi.spyOn(artemida, 'listKeys').mockResolvedValue({
      items: [
        key({ id: 'KEY_A', customerRef: String(TELEGRAM_ID) }),
        key({ id: 'KEY_B', customerRef: String(OTHER_TELEGRAM_ID) }),
      ],
      count: 2,
      query: '',
    });

    await revalidateKeys(TELEGRAM_ID);
    await revalidateKeys(OTHER_TELEGRAM_ID);

    const aRows = await prisma.keyCache.findMany({ where: { userId } });
    const bRows = await prisma.keyCache.findMany({ where: { userId: otherUserId } });
    expect(aRows.map((r) => r.keyId)).toEqual(['KEY_A']);
    expect(bRows.map((r) => r.keyId)).toEqual(['KEY_B']);
  });

  it('ownership: a key with null customerRef is never upserted (absence ≠ ownership)', async () => {
    await prisma.keyCache.deleteMany({ where: { userId: { in: [userId, otherUserId] } } });
    vi.spyOn(artemida, 'listKeys').mockResolvedValue({
      items: [key({ id: 'KEY_UNKNOWN', customerRef: null })],
      count: 1,
      query: '',
    });

    await revalidateKeys(TELEGRAM_ID);

    const aRows = await prisma.keyCache.findMany({ where: { userId } });
    expect(aRows).toHaveLength(0);
  });

  it('preserves a good cached subscription_url when a 2xx normalizes to null (gap #7)', async () => {
    await prisma.keyCache.deleteMany({ where: { userId } });
    await prisma.keyCache.create({
      data: {
        userId,
        keyId: 'k_sub_keep',
        status: 'active',
        subscriptionUrl: 'https://good.test/sub',
      },
    });
    vi.spyOn(artemida, 'getSubscriptionLinks').mockResolvedValue({
      subscriptionUrl: null,
      links: [],
    });
    vi.spyOn(artemida, 'getTraffic').mockResolvedValue({ usedBytes: null, limitBytes: null });

    const result = await getSubscriptionForUser(TELEGRAM_ID, 'k_sub_keep');

    expect(result?.subscriptionUrl).toBeNull();
    const row = await prisma.keyCache.findFirst({ where: { userId, keyId: 'k_sub_keep' } });
    expect(row?.subscriptionUrl).toBe('https://good.test/sub');
  });

  it('refreshes the cached subscription_url when the provider returns a real URL', async () => {
    await prisma.keyCache.deleteMany({ where: { userId } });
    await prisma.keyCache.create({
      data: {
        userId,
        keyId: 'k_sub_refresh',
        status: 'active',
        subscriptionUrl: 'https://old.test/sub',
      },
    });
    vi.spyOn(artemida, 'getSubscriptionLinks').mockResolvedValue({
      subscriptionUrl: 'https://new.test/sub',
      links: ['vless://new'],
    });
    vi.spyOn(artemida, 'getTraffic').mockResolvedValue({ usedBytes: 10, limitBytes: 100 });

    const result = await getSubscriptionForUser(TELEGRAM_ID, 'k_sub_refresh');

    expect(result?.subscriptionUrl).toBe('https://new.test/sub');
    const row = await prisma.keyCache.findFirst({ where: { userId, keyId: 'k_sub_refresh' } });
    expect(row?.subscriptionUrl).toBe('https://new.test/sub');
    expect(row?.trafficUsedBytes).toBe(BigInt(10));
  });

  it('ownership: a key owned only by B is not readable or mutable by A after revalidation', async () => {
    await prisma.keyCache.deleteMany({ where: { userId: { in: [userId, otherUserId] } } });
    vi.spyOn(artemida, 'listKeys').mockResolvedValue({
      items: [key({ id: 'KEY_B', customerRef: String(OTHER_TELEGRAM_ID) })],
      count: 1,
      query: '',
    });

    await revalidateKeys(TELEGRAM_ID);

    expect(await getKeyForUser(TELEGRAM_ID, 'KEY_B')).toBeNull();
    expect(await getSubscriptionForUser(TELEGRAM_ID, 'KEY_B')).toBeNull();
    expect(await listDevices(TELEGRAM_ID, 'KEY_B')).toBeNull();
    const foreignRows = await prisma.keyCache.findMany({ where: { userId, keyId: 'KEY_B' } });
    expect(foreignRows).toHaveLength(0);
  });
});
