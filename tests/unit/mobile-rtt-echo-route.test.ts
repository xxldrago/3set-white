// Contract for GET /api/mobile/rtt/echo (Phase 23): a thin 204 with no body,
// no request id, no auth and no cache, so the client's round trip through the
// live tunnel is the only measurement and no cached answer can stand in.
import { describe, expect, it } from 'vitest';

import { GET } from '../../app/api/mobile/rtt/echo/route';

describe('GET /api/mobile/rtt/echo — thin tunnel echo (Phase 23)', () => {
  it('answers 204 with no body and a no-store cache directive', async () => {
    const response = await GET();

    expect(response.status).toBe(204);
    expect(response.headers.get('cache-control')).toContain('no-store');
    expect(await response.text()).toBe('');
  });

  it('emits no request id and no identity headers', async () => {
    const response = await GET();

    expect(response.headers.has('x-request-id')).toBe(false);
    expect(response.headers.has('set-cookie')).toBe(false);
  });
});
