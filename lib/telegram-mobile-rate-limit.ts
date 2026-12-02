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
//
// KEYING: nonce is per (client IP, installation id) with a CGNAT-scale address
// backstop, because a tight per-address budget would block a shared carrier
// address. Poll is per (client IP, nonce) — behind CGNAT thousands of real users
// share one address, so an IP-wide poll budget would lock them all out after a
// few sign-ins. A per-flow bucket still bounds one nonce's flood, and the poll
// route only consumes a bucket for a nonce that actually exists, so spraying
// random nonces cannot grow the counter table.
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

/** Namespace prefix isolating the address backstop from every other bucket. */
const NONCE_NAMESPACE = "__tg_nonce__:";
/** Namespace prefix for one install's nonce bucket (IP + installation id). */
const NONCE_INSTALL_NAMESPACE = "__tg_nonce_install__:";
/** Namespace prefix isolating poll counters from every other bucket. */
const POLL_NAMESPACE = "__tg_poll__:";

/**
 * One install's nonce bucket: ten login taps per 10 min is far above any real
 * retry pattern and still stops one client from scripting row creation. Keyed
 * by (address, installation id), so CGNAT neighbours never share it.
 */
export const TELEGRAM_NONCE_BUDGET: WindowBudget = {
  maxRequests: 10,
  windowMs: 10 * 60 * 1000,
};

/**
 * Address backstop. A CGNAT address legitimately hosts thousands of users, so
 * the per-address ceiling is set to a crowd, not to one person: 300 creations
 * per 10 min (one every 2 s) still bounds a single scripted source while never
 * blocking a shared address. Tightened per install when the client sends its
 * `x-installation-id`; without it this backstop is the only limit.
 */
export const TELEGRAM_NONCE_IP_BUDGET: WindowBudget = {
  maxRequests: 300,
  windowMs: 10 * 60 * 1000,
};

/**
 * The app polls every ~2 s for the nonce's 10 min TTL (~300 requests per
 * sign-in). 600 per 15 min PER (IP, NONCE) admits a retried flow while bounding
 * one flow's flood.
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

/** Counter key for one poll flow: the same nonce from another IP, or another
 * nonce from the same IP, is a different bucket. */
export function telegramPollCounterKey(ip: string, nonce: string): string {
  return `${POLL_NAMESPACE}${ip}:${nonce}`;
}

/** Address-wide nonce backstop bucket. */
export function telegramNonceCounterKey(ip: string): string {
  return `${NONCE_NAMESPACE}${ip}`;
}

/** One install's nonce bucket; only used when a valid id is supplied. */
export function telegramNonceInstallCounterKey(
  ip: string,
  installationId: string,
): string {
  return `${NONCE_INSTALL_NAMESPACE}${ip}:${installationId}`;
}

/** Installation-id header shape accepted from the client (opaque, bounded). */
export const INSTALLATION_ID_SHAPE = /^[A-Za-z0-9_-]{8,64}$/;

/** Reads the optional installation id; anything malformed is ignored. */
export function installationIdFromHeader(
  raw: string | null,
): string | undefined {
  const value = raw?.trim();
  return value && INSTALLATION_ID_SHAPE.test(value) ? value : undefined;
}

/**
 * Counts one nonce request.
 *
 * Two buckets, both must allow:
 *   - the address backstop (CGNAT-scale, or it would lock out a shared IP);
 *   - one install's bucket when the client sends a valid installation id.
 * Rotating the id cannot escape the backstop, and CGNAT neighbours never share
 * the tight bucket.
 */
export async function consumeTelegramNonceAttempt(
  ip: string,
  installationId?: string,
): Promise<RateLimitDecision> {
  const address = await consumeWindow(
    telegramNonceCounterKey(ip),
    TELEGRAM_NONCE_IP_BUDGET,
  );
  if (!installationId) return address;

  const install = await consumeWindow(
    telegramNonceInstallCounterKey(ip, installationId),
    TELEGRAM_NONCE_BUDGET,
  );
  if (address.allowed && install.allowed) return { allowed: true };
  return {
    allowed: false,
    retryAfterSec: Math.max(
      address.retryAfterSec ?? 0,
      install.retryAfterSec ?? 0,
      1,
    ),
  };
}

/** Counts one request against a namespaced window row. */
async function consumeWindow(
  counterKey: string,
  budget: WindowBudget,
): Promise<RateLimitDecision> {
  const key = { email: counterKey, ip: EMAIL_ONLY_IP };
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
 * Counts one poll request for the trusted client IP AND the nonce being polled.
 * CGNAT safety: one address hosting thousands of users gets one bucket per
 * sign-in flow, not one shared budget.
 */
export function consumeTelegramPollAttempt(
  ip: string,
  nonce: string,
): Promise<RateLimitDecision> {
  return consumeWindow(
    telegramPollCounterKey(ip, nonce),
    TELEGRAM_POLL_BUDGET,
  );
}
