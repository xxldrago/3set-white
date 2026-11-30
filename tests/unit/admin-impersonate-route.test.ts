// POST /api/admin/users/[id]/impersonate — administrator-only, refuses self
// and administrator targets, and sets a session cookie for a valid target.
/* eslint-disable @typescript-eslint/no-explicit-any -- hoisted fake DB row */
import { beforeEach, describe, expect, it, vi } from 'vitest';

const state = vi.hoisted(() => ({
  signedOut: false,
  target: { id: 42, telegramId: BigInt(777), blockedAt: null } as any,
  staffRole: null as string | null,
}));

vi.mock('../../lib/admin-auth', () => ({
  requireRole: vi.fn(async () => {
    if (state.signedOut) {
      const { SessionError } = await import('../../lib/session');
      throw new SessionError();
    }
    return { telegramId: 999, role: 'administrator' };
  }),
}));

vi.mock('../../lib/prisma', () => ({
  prisma: {
    user: { findUnique: vi.fn(async () => state.target) },
    adminUser: { findUnique: vi.fn(async () => (state.staffRole ? { role: state.staffRole } : null)) },
  },
}));

import { POST } from '../../app/api/admin/users/[id]/impersonate/route';

const call = (id: string) => POST(new Request('http://localhost/impersonate'), { params: Promise.resolve({ id }) });

beforeEach(() => {
  state.signedOut = false;
  state.target = { id: 42, telegramId: BigInt(777), blockedAt: null };
  state.staffRole = null;
});

describe('POST /api/admin/users/[id]/impersonate', () => {
  it('rejects a signed-out caller with 401', async () => {
    state.signedOut = true;
    expect((await call('42')).status).toBe(401);
  });

  it('refuses self and administrator targets', async () => {
    state.target = { id: 42, telegramId: BigInt(999), blockedAt: null };
    expect((await call('42')).status).toBe(400);
    state.target = { id: 42, telegramId: BigInt(777), blockedAt: null };
    state.staffRole = 'administrator';
    expect((await call('42')).status).toBe(400);
  });

  it('mints an impersonation cookie for a normal target', async () => {
    const res = await call('42');
    expect(res.status).toBe(200);
    const cookie = res.headers.get('set-cookie') ?? '';
    expect(cookie).toContain('3set_session=');
    expect(cookie).toContain('HttpOnly');
  });
});
