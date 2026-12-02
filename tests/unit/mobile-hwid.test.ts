// Deterministic per-user HWID + HWID-gated subscription fallback helpers.
// Pure logic: no network, no Prisma. Unit-tested so the mobile HWID path cannot
// regress into placeholders (`0.0.0.0:1`) or leak the provider URL/token.
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  allPlaceholderLinks,
  deriveUserHwid,
  fetchSubscriptionLinksWithHwid,
  isPlaceholderLink,
  MOBILE_HWID_HEADERS,
} from '../../lib/mobile-hwid';

const UUID = /^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/;

describe('deriveUserHwid', () => {
  it('returns an uppercase UUID v4 shape', () => {
    expect(deriveUserHwid(1)).toMatch(UUID);
    expect(deriveUserHwid(987654)).toMatch(UUID);
  });

  it('is stable for the same user and different across users', () => {
    expect(deriveUserHwid(42)).toBe(deriveUserHwid(42));
    expect(deriveUserHwid(42)).not.toBe(deriveUserHwid(43));
  });

  it('never leaks the raw user id', () => {
    const hwid = deriveUserHwid(12345);
    expect(hwid).not.toContain('12345');
    expect(hwid).toHaveLength(36);
  });
});

describe('placeholder detection', () => {
  it('flags the provider placeholder host', () => {
    expect(isPlaceholderLink('vless://u@0.0.0.0:1?type=tcp#x')).toBe(true);
    expect(isPlaceholderLink('vless://u@127.0.0.1:1#x')).toBe(true);
    expect(isPlaceholderLink('vless://u@localhost:1#x')).toBe(true);
  });

  it('accepts a real outbound', () => {
    expect(isPlaceholderLink('vless://u@192.144.78.10:443?security=reality#x')).toBe(false);
  });

  it('treats malformed input as not-placeholder (no false fallback)', () => {
    expect(isPlaceholderLink('not a link')).toBe(false);
  });

  it('allPlaceholderLinks requires at least one link', () => {
    expect(allPlaceholderLinks([])).toBe(false);
    expect(allPlaceholderLinks(['vless://u@0.0.0.0:1#a', 'vless://u@127.0.0.1:1#b'])).toBe(true);
    expect(allPlaceholderLinks(['vless://u@0.0.0.0:1#a', 'vless://u@1.2.3.4:443#b'])).toBe(false);
  });
});

describe('fetchSubscriptionLinksWithHwid', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  const base64 = (value: string) => Buffer.from(value, 'utf8').toString('base64');

  it('sends the HWID header and decodes a base64 body into links', async () => {
    const body = base64('vless://u@1.2.3.4:443#A\nvless://u@5.6.7.8:443#B\n');
    const fetchMock = vi.fn().mockResolvedValue(new Response(body, { status: 200 }));
    vi.stubGlobal('fetch', fetchMock);

    const links = await fetchSubscriptionLinksWithHwid('https://provider.test/sub', 'HWID-1');

    expect(links).toEqual(['vless://u@1.2.3.4:443#A', 'vless://u@5.6.7.8:443#B']);
    const init = fetchMock.mock.calls[0]?.[1] as RequestInit;
    expect((init.headers as Record<string, string>)['x-hwid']).toBe('HWID-1');
    expect((init.headers as Record<string, string>)['User-Agent']).toBe(MOBILE_HWID_HEADERS['User-Agent']);
  });

  it('handles an already-plain body', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('vless://u@1.1.1.1:443#A', { status: 200 })));
    expect(await fetchSubscriptionLinksWithHwid('https://p.test/s', 'H')).toEqual(['vless://u@1.1.1.1:443#A']);
  });

  it('drops non-link lines and returns empty on a non-2xx response', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('nope', { status: 500 })));
    expect(await fetchSubscriptionLinksWithHwid('https://p.test/s', 'H')).toEqual([]);
  });

  it('returns empty (never throws) when the request fails', async () => {
    vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new Error('network down')));
    expect(await fetchSubscriptionLinksWithHwid('https://p.test/s', 'H')).toEqual([]);
  });
});
