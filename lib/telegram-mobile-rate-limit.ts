// lib/telegram-mobile-rate-limit.ts — per-IP throttle for the UNAUTHENTICATED
// Telegram mobile handshake (`POST /api/mobile/auth/telegram/nonce` and
// `GET /api/mobile/auth/telegram/poll`).
//
// Both routes are reachable by anyone: nonce CREATES a `telegram_link_token`
// row per call (an unauthenticated table-growth/DoS primitive) and poll is a
// lookup an attacker can flood. They share the existing DB-backed counter table
// (`LoginAttempt`) under their own namespaces — the same no-migration pattern
// already used by `__register__:`, `__reset__:` and `__support__:` in
// lib/auth-rate-limit.ts — so counters survive restarts and never alias a real
// login bucket.
//
// Unlike login, these are FIXED-WINDOW budgets, not exponential locks: a
// legitimate poll loop is expected to repeat every ~2 s for the nonce's 10 min
// TTL, so the window end is stored in `lockedUntil` while the request is still
// allowed, and the counter resets when that instant passes. `attempts` caps at
// the budget so a denied flood cannot inflate the row.
import { prisma } from "./prisma";
import { EMAIL_ONLY_IP, type RateLimitDecision } from "./auth-rate-limit";

/** Requests allowed per client IP inside one window. */
export interface WindowBudget {
  maxRequests: number;
  windowMs: number;
}

/** The stored counter shape (a `LoginAttempt` row). */
export interface WindowRow {
  attempts: number;
  lockedUntil: Date | null;
}

/** The pure decision produced for one request. */
export interface WindowStep {
  nextAttempts: number;
  windowEndsAtMs: number;
  decision: RateLimitDecision;
}

/** Namespace prefix isolating nonce counters from every other bucket. */
const NONCE_NAMESPACE = "__tg_nonce__:";
/** Namespace prefix isolating poll counters from every other bucket. */
const POLL_NAMESPACE = "__tg_poll__:";

/**
 * One login tap creates one nonce; ten per IP per 10 min is far above any real
 * retry pattern and still stops a scripted row-creation flood.
 */
export const TELEGRAM_NONCE_BUDGET: WindowBudget = {
  maxRequests: 10,
  windowMs: 10 * 60 * 1000,
};

/**
 * The app polls every ~2 s for the nonce's 10 min TTL (~300 requests per
 * sign-in). 600 per 15 min admits two full flows from one IP while bounding a
 * flood.
 */
export const TELEGRAM_POLL_BUDGET: WindowBudget = {
  maxRequests: 600,
  windowMs: 15 * 60 * 1000,
};

/**
 * Pure fixed-window step. A missing row, a missing window end or an elapsed
 * window starts a fresh window with `attempts = 1`; otherwise the counter
 * increments and a request past `maxRequests` is denied until the window ends.
 */
export function decideWindowedAttempt(
  existing: WindowRow | null,
  nowMs: number,
  budget: WindowBudget,
): WindowStep {
  const previousEnd = existing?.lockedUntil?.getTime() ?? 0;
  const windowActive = previousEnd > nowMs;

  if (!existing || !windowActive) {
    return {
      nextAttempts: 1,
      windowEndsAtMs: nowMs + budget.windowMs,
      decision: { allowed: true },
    };
  }

  const attempts = existing.attempts + 1;
  if (attempts > budget.maxRequests) {
    return {
      nextAttempts: budget.maxRequests,
      windowEndsAtMs: previousEnd,
      decision: {
        allowed: false,
        retryAfterSec: Math.max(1, Math.ceil((previousEnd - nowMs) / 1000)),
      },
    };
  }

  return {
    nextAttempts: attempts,
    windowEndsAtMs: previousEnd,
    decision: { allowed: true },
  };
}

/** Counts one request against a namespaced per-IP window. */
async function consumeWindow(
  namespace: string,
  ip: string,
  budget: WindowBudget,
): Promise<RateLimitDecision> {
  const key = { email: `${namespace}${ip}`, ip: EMAIL_ONLY_IP };
  const row = await prisma.loginAttempt.findUnique({
    where: { email_ip: key },
    select: { attempts: true, lockedUntil: true },
  });

  const step = decideWindowedAttempt(row, Date.now(), budget);
  const lockedUntil = new Date(step.windowEndsAtMs);

  await prisma.loginAttempt.upsert({
    where: { email_ip: key },
    update: { attempts: step.nextAttempts, lockedUntil },
    create: { ...key, attempts: step.nextAttempts, lockedUntil },
  });

  return step.decision;
}

/**
 * Counts one nonce request for the trusted client IP. Never keyed on anything
 * client-supplied: the nonce does not exist yet.
 */
export function consumeTelegramNonceAttempt(
  ip: string,
): Promise<RateLimitDecision> {
  return consumeWindow(NONCE_NAMESPACE, ip, TELEGRAM_NONCE_BUDGET);
}

/** Counts one poll request for the trusted client IP. */
export function consumeTelegramPollAttempt(
  ip: string,
): Promise<RateLimitDecision> {
  return consumeWindow(POLL_NAMESPACE, ip, TELEGRAM_POLL_BUDGET);
}
