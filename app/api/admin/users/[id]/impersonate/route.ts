// POST /api/admin/users/[id]/impersonate — administrator-only "войти под
// пользователем". Replaces the session cookie with a 1-hour token carrying the
// TARGET's identity plus a signed `act` claim for the administrator. Normal
// gates see only the target's permissions; /api/admin/impersonate/* uses `act`
// to restore the original session.
//
// Self and administrator targets are refused, mirroring block/delete routes.
import { requireRole } from '../../../../../../lib/admin-auth';
import {
  buildSessionCookieWithMaxAge,
  signImpersonationSession,
} from '../../../../../../lib/auth';
import { env } from '../../../../../../lib/env';
import { logger } from '../../../../../../lib/logger';
import { prisma } from '../../../../../../lib/prisma';
import { AdminError, SessionError } from '../../../../../../lib/session';

export const dynamic = 'force-dynamic';

export async function POST(
  _req: Request,
  ctx: { params: Promise<{ id: string }> },
): Promise<Response> {
  let actorTelegramId: number;
  try {
    ({ telegramId: actorTelegramId } = await requireRole('administrator'));
  } catch (err) {
    if (err instanceof SessionError) {
      return Response.json({ error: 'unauthorized' }, { status: 401 });
    }
    if (err instanceof AdminError) {
      return Response.json({ error: 'not_found' }, { status: 404 });
    }
    logger.error({ route: 'admin-impersonate', outcome: 'session_error' });
    return Response.json({ error: 'internal' }, { status: 500 });
  }

  const { id } = await ctx.params;
  const userId = Number(id);
  if (!Number.isSafeInteger(userId) || userId <= 0) {
    return Response.json({ error: 'bad_request' }, { status: 400 });
  }

  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { id: true, telegramId: true, blockedAt: true },
  });
  if (!user) return Response.json({ error: 'not_found' }, { status: 404 });
  if (user.telegramId !== null && Number(user.telegramId) === actorTelegramId) {
    return Response.json({ error: 'bad_request' }, { status: 400 });
  }
  if (user.blockedAt !== null) {
    return Response.json({ error: 'bad_request' }, { status: 400 });
  }
  if (user.telegramId !== null) {
    const staff = await prisma.adminUser.findUnique({
      where: { telegramId: user.telegramId },
      select: { role: true },
    });
    // Impersonating another administrator would silently retain full
    // destructive rights — refuse, as block/delete already do.
    if (staff?.role === 'administrator') {
      return Response.json({ error: 'bad_request' }, { status: 400 });
    }
  }

  try {
    const token = await signImpersonationSession(
      user.id,
      user.telegramId === null ? null : Number(user.telegramId),
      actorTelegramId,
      env.SESSION_SECRET,
    );
    logger.info({
      route: 'admin-impersonate',
      outcome: 'started',
      actorTelegramId,
      userId,
    });
    return Response.json(
      { ok: true, userId },
      {
        headers: {
          // Cookie lifetime matches the token's 1h expiry — no stale cookie
          // outliving a session the server will already reject.
          'set-cookie': buildSessionCookieWithMaxAge(token, env.NODE_ENV === 'production', 3600),
        },
      },
    );
  } catch {
    logger.error({ route: 'admin-impersonate', outcome: 'sign_error' });
    return Response.json({ error: 'internal' }, { status: 500 });
  }
}
