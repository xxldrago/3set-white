// Admin login-as-user: the short-lived actor token must be usable as a normal
// session by the target, but distinguishable from a plain session at the stop
// route. Pure jose helpers — no Next runtime required.
import { describe, expect, it } from 'vitest';
import {
  SESSION_COOKIE,
  buildSessionCookie,
  buildSessionCookieWithMaxAge,
  signImpersonationSession,
  signSession,
  verifyImpersonationSession,
  verifySessionWithIssuedAt,
} from '../../lib/auth';

const SECRET = 'unit-test-session-secret-at-least-32-characters';

describe('admin impersonation sessions', () => {
  it('the impersonation token resolves to the target identity for normal gates', async () => {
    const token = await signImpersonationSession(42, 777, 999, SECRET);
    const claims = await verifySessionWithIssuedAt(token, SECRET);
    expect(claims).toMatchObject({ userId: 42, telegramId: 777 });
  });

  it('carries a signed actor claim readable only by the dedicated verifier', async () => {
    const token = await signImpersonationSession(42, 777, 999, SECRET);
    expect(await verifyImpersonationSession(token, SECRET)).toEqual({
      userId: 42,
      telegramId: 777,
      actorTelegramId: 999,
    });
  });

  it('a plain admin session is never accepted as an impersonation', async () => {
    const plain = await signSession(1, 999, SECRET);
    expect(await verifyImpersonationSession(plain, SECRET)).toBeNull();
  });

  it('rejects a wrong secret / tampered token', async () => {
    const token = await signImpersonationSession(42, 777, 999, SECRET);
    expect(await verifyImpersonationSession(token, 'another-secret-with-32-chars-minimum')).toBeNull();
    expect(await verifyImpersonationSession(`${token}x`, SECRET)).toBeNull();
  });

  it('uses the same httpOnly cookie shape as every other login route', () => {
    const cookie = buildSessionCookie('jwt', true);
    expect(cookie).toContain(`${SESSION_COOKIE}=jwt`);
    expect(cookie).toContain('HttpOnly');
    expect(cookie).toContain('SameSite=Lax');
    expect(cookie).toContain('Secure');
    const short = buildSessionCookieWithMaxAge('jwt', true, 3600);
    expect(short).toContain('Max-Age=3600');
  });
});
