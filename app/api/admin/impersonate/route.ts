// /api/admin/impersonate — return from a "войти под пользователем" session.
//
// There is no second admin cookie: the 1h impersonation token carries a signed
// `act` claim, and this route re-checks that the actor STILL holds the
// administrator role (and is not blocked) before re-minting a normal session.
// GET powers the small "Вернуться в админку" bar rendered in the root layout.
import { cookies } from 'next/headers';
import {
  SESSION_COOKIE,
  buildClearSessionCookie,
  buildSessionCookie,
  signSession,
  verifyImpersonationSession,
} from '../../../../lib/auth';
import { env } from '../../../../lib/env';
import { logger } from '../../../../lib/logger';
import { prisma } from '../../../../lib/prisma';

export const dynamic = 'force-dynamic';

async function currentImpersonation() {
  const jar = await cookies();
  const token = jar.get(SESSION_COOKIE)?.value;
  if (!token) return null;
  return verifyImpersonationSession(token, env.SESSION_SECRET);
}

/** Is the visitor currently impersonating? Never exposes the actor id to JS. */
export async function GET(): Promise<Response> {
  const claims = await currentImpersonation();
  return Response.json({ ok: true, active: claims !== null });
}

export async function POST(): Promise<Response> {
  const claims = await currentImpersonation();
  if (!claims) return Response.json({ error: 'bad_request' }, { status: 400 });

  // Re-check the role at stop time: a demoted or blocked administrator must
  // not be able to restore an admin session from an old impersonation token.
  const [staff, actor] = await Promise.all([
    prisma.adminUser.findUnique({
      where: { telegramId: BigInt(claims.actorTelegramId) },
      select: { role: true },
    }),
    prisma.user.findUnique({
      where: { telegramId: BigInt(claims.actorTelegramId) },
      select: { id: true, blockedAt: true },
    }),
  ]);
  if (staff?.role !== 'administrator' || !actor || actor.blockedAt !== null) {
    return Response.json(
      { error: 'unauthorized' },
      {
        status: 401,
        headers: { 'set-cookie': buildClearSessionCookie(env.NODE_ENV === 'production') },
      },
    );
  }

  try {
    const token = await signSession(
      actor.id,
      claims.actorTelegramId,
      env.SESSION_SECRET,
    );
    logger.info({
      route: 'admin-impersonate',
      outcome: 'stopped',
      actorTelegramId: claims.actorTelegramId,
    });
    return Response.json(
      { ok: true },
      {
        headers: {
          'set-cookie': buildSessionCookie(token, env.NODE_ENV === 'production'),
        },
      },
    );
  } catch {
    logger.error({ route: 'admin-impersonate', outcome: 'restore_error' });
    return Response.json({ error: 'internal' }, { status: 500 });
  }
}
