// The partner quick filter must survive the route's zod whitelist and reach
// the directory read model as a real server-side filter.
import { describe, expect, it, vi } from 'vitest';

const state = vi.hoisted(() => ({ params: undefined as unknown, roleOk: true }));

vi.mock('../../lib/admin-auth', () => ({
  requireRole: vi.fn(async () => {
    if (!state.roleOk) throw new Error('denied');
    return { telegramId: 100, role: 'administrator' };
  }),
}));

vi.mock('../../lib/admin-users-directory', async (importOriginal) => {
  const actual = await importOriginal<typeof import('../../lib/admin-users-directory')>();
  return {
    ...actual,
    adminUsersDirectory: vi.fn(async (params: unknown) => {
      state.params = params;
      return { rows: [], total: 0, page: 1, pageSize: 10, pageCount: 1, stats: {}, series: [], truncated: false };
    }),
  };
});

import { GET } from '../../app/api/admin/users/directory/route';
import { DIRECTORY_FILTERS } from '../../lib/admin-users-directory';

describe('/api/admin/users/directory — partner filter', () => {
  it('whitelists the partner filter', () => {
    expect(DIRECTORY_FILTERS).toContain('partner');
  });

  it('passes filter=partner to the read model', async () => {
    const res = await GET(new Request('http://localhost/api/admin/users/directory?filter=partner'));
    expect(res.status).toBe(200);
    expect((state.params as { filter: string }).filter).toBe('partner');
  });

  it('rejects an unknown filter with 400', async () => {
    const res = await GET(new Request('http://localhost/api/admin/users/directory?filter=nope'));
    expect(res.status).toBe(400);
  });
});
