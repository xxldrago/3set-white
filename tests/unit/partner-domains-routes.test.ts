// Route-level contract for partner proxy domains: partner scope on the
// cabinet API, shared-secret scope on the host-worker API.
/* eslint-disable @typescript-eslint/no-explicit-any -- one-off service mock result narrowing */
import { beforeEach, describe, expect, it, vi } from 'vitest';

const state = vi.hoisted(() => ({
  partner: { ok: true as boolean, userId: 7, error: 'not_found' as string },
  configured: true,
  secretOk: true,
  list: vi.fn(async () => [{ id: 'pd-1', domain: 'vpn.example.com' }]),
  create: vi.fn(async () => ({
    ok: true as boolean,
    reason: 'taken' as string,
    row: { id: 'pd-1', domain: 'vpn.example.com' },
  })),
  remove: vi.fn(async () => true),
  claim: vi.fn(async () => [{ id: 'pd-1' }]),
  apply: vi.fn(async () => 1),
}));

vi.mock('../../lib/admin-partner', () => ({
  resolvePartnerApiUserId: vi.fn(async () => state.partner),
}));

vi.mock('../../lib/partner-domains', () => ({
  listPartnerDomains: state.list,
  createPartnerDomain: state.create,
  deletePartnerDomain: state.remove,
  claimPartnerDomainWork: state.claim,
  applyPartnerDomainResults: state.apply,
  isProvisionerConfigured: () => state.configured,
  isProvisionerSecret: () => state.secretOk,
}));

import { DELETE, GET, POST } from '../../app/api/partner/domains/route';
import { GET as WORKER_GET, POST as WORKER_POST } from '../../app/api/partner/domains/worker/route';

beforeEach(() => {
  state.partner = { ok: true, userId: 7, error: 'not_found' };
  state.configured = true;
  state.secretOk = true;
  vi.clearAllMocks();
});

const post = (body: unknown): Promise<Response> =>
  POST(new Request('http://localhost/api/partner/domains', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  }));

describe('/api/partner/domains', () => {
  it('rejects non-partners with 401/404', async () => {
    state.partner = { ok: false, userId: 0, error: 'unauthorized' };
    expect((await GET()).status).toBe(401);
    expect((await post({ domain: 'vpn.example.com', code: '3SET-AAAAAA' })).status).toBe(401);
    state.partner = { ok: false, userId: 0, error: 'not_found' };
    expect((await GET()).status).toBe(404);
  });

  it('lists and creates domains for the signed-in partner', async () => {
    const list = await GET();
    expect(list.status).toBe(200);
    expect((await list.json()).domains).toHaveLength(1);

    const created = await post({ domain: 'vpn.example.com', code: '3SET-AAAAAA' });
    expect(created.status).toBe(201);
    expect(state.create).toHaveBeenCalledWith(7, {
      domain: 'vpn.example.com',
      code: '3SET-AAAAAA',
    });
  });

  it('validates the body and maps service outcomes', async () => {
    expect((await post({ domain: 'x', code: 'short' })).status).toBe(400);
    state.create.mockResolvedValueOnce({ ok: false, reason: 'taken' } as any);
    expect((await post({ domain: 'vpn.example.com', code: '3SET-AAAAAA' })).status).toBe(409);
  });

  it('deletes only with an id', async () => {
    expect(
      (await DELETE(new Request('http://localhost/api/partner/domains'))).status,
    ).toBe(400);
    const res = await DELETE(
      new Request('http://localhost/api/partner/domains?id=pd-1'),
    );
    expect(res.status).toBe(200);
    expect(state.remove).toHaveBeenCalledWith(7, 'pd-1');
  });
});

describe('/api/partner/domains/worker', () => {
  const headers = { 'x-provisioner-secret': 'unit-secret' };

  it('closes the queue when no secret is configured (503)', async () => {
    state.configured = false;
    expect((await WORKER_GET(new Request('http://localhost/worker', { headers }))).status).toBe(503);
    expect((await WORKER_POST(new Request('http://localhost/worker', { headers }))).status).toBe(503);
  });

  it('rejects a wrong secret with 401', async () => {
    state.secretOk = false;
    expect((await WORKER_GET(new Request('http://localhost/worker', { headers }))).status).toBe(401);
  });

  it('claims and accepts results with the right secret', async () => {
    const claimed = await WORKER_GET(new Request('http://localhost/worker', { headers }));
    expect(claimed.status).toBe(200);
    expect((await claimed.json()).items).toHaveLength(1);

    const reported = await WORKER_POST(
      new Request('http://localhost/worker', {
        method: 'POST',
        headers: { ...headers, 'content-type': 'application/json' },
        body: JSON.stringify({
          results: [{ id: 'pd-1', domain: 'vpn.example.com', ok: true }],
        }),
      }),
    );
    expect(reported.status).toBe(200);
    expect((await reported.json()).updated).toBe(1);
    expect(state.apply).toHaveBeenCalled();
  });
});
