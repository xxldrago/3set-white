// Unified Telegram identity: dual HMAC verifiers + one jose session (D-09/D-10/D-11).
//
// Pure module by design: node:crypto + jose only, secrets passed as params.
// No next/headers, no env import — unit tests and the integration flow import
// this without a Next runtime. Cookie serialization is a string builder here;
// the auth route sets it as a raw Set-Cookie header (same flags the
// next/headers pattern prescribes: httpOnly, lax, secure-in-prod only).
import { createHash, createHmac, timingSafeEqual } from "node:crypto";
import { SignJWT, jwtVerify } from "jose";

/** 24h auth_date window (D-11): Widget/initData older than this is stale. */
export const AUTH_MAX_AGE_SEC = 86_400;

export const SESSION_COOKIE = "3set_session";
const SESSION_TTL = "30d";
const SESSION_MAX_AGE_SEC = 60 * 60 * 24 * 30;

export interface WidgetPayload {
  id: number;
  first_name?: string;
  last_name?: string;
  username?: string;
  photo_url?: string;
  auth_date: number;
  hash: string;
  [key: string]: unknown;
}

/**
 * Length-guarded timing-safe hex comparison (Pitfall 2): === leaks timing,
 * bare timingSafeEqual throws on length mismatch (DoS via crafted hash).
 * Garbage input → false, never a throw.
 */
function timingSafeEqualHex(computed: Buffer, receivedHex: unknown): boolean {
  if (typeof receivedHex !== "string" || receivedHex.length === 0) return false;
  let received: Buffer;
  try {
    received = Buffer.from(receivedHex, "hex");
  } catch {
    return false;
  }
  if (received.length !== computed.length) return false;
  try {
    return timingSafeEqual(computed, received);
  } catch {
    return false;
  }
}

/**
 * Classic Login Widget verifier (core.telegram.org/widgets/login-legacy):
 * secret_key = SHA256(bot_token), data-check-string = sorted key=<value>
 * lines joined by \n, hex(HMAC_SHA256) compared timing-safe. 24h window.
 */
export function verifyWidget(
  data: WidgetPayload,
  botToken: string,
  maxAgeSec = AUTH_MAX_AGE_SEC,
): boolean {
  if (!data || typeof data !== "object") return false;
  if (typeof data.id !== "number" || !Number.isFinite(data.id)) return false;
  if (typeof data.auth_date !== "number" || !Number.isFinite(data.auth_date)) return false;
  const { hash, ...fields } = data;
  const dataCheckString = Object.keys(fields)
    .sort()
    .map((k) => `${k}=${String(fields[k])}`)
    .join("\n");
  const secretKey = createHash("sha256").update(botToken).digest();
  const computed = createHmac("sha256", secretKey).update(dataCheckString).digest();
  if (!timingSafeEqualHex(computed, hash)) return false;
  const now = Math.floor(Date.now() / 1000);
  if (data.auth_date > now) return false; // future-dated payloads are forged
  return now - data.auth_date <= maxAgeSec;
}

/**
 * WebApp initData verifier (core.telegram.org/bots/webapps):
 * secret_key = HMAC_SHA256(bot_token, "WebAppData"), same check-string
 * construction over initData pairs. Returns the verified fields (caller
 * JSON.parses `user`) or null. Same compare discipline + auth_date window.
 */
export function verifyInitData(
  initData: string,
  botToken: string,
  maxAgeSec = AUTH_MAX_AGE_SEC,
): Record<string, string> | null {
  if (typeof initData !== "string" || initData.length === 0) return null;
  let pairs: URLSearchParams;
  try {
    pairs = new URLSearchParams(initData);
  } catch {
    return null;
  }
  const hash = pairs.get("hash");
  if (!hash) return null;
  pairs.delete("hash");
  const dataCheckString = [...pairs.entries()]
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
    .map(([k, v]) => `${k}=${v}`)
    .join("\n");
  const secretKey = createHmac("sha256", "WebAppData").update(botToken).digest();
  const computed = createHmac("sha256", secretKey).update(dataCheckString).digest();
  if (!timingSafeEqualHex(computed, hash)) return null;
  const out: Record<string, string> = {};
  pairs.forEach((v, k) => {
    out[k] = v;
  });
  const authDate = Number(out["auth_date"]);
  if (!Number.isFinite(authDate)) return null;
  const now = Math.floor(Date.now() / 1000);
  if (authDate > now || now - authDate > maxAgeSec) return null;
  return out;
}

/** Mint a Phase 6 userId-subject session JWT (30d expiry, D-82). */
export async function signSession(
  userId: number,
  telegramId: number | null,
  secret: string,
): Promise<string>;
/**
 * Legacy tid-only mint (pre-Phase-6 tokens + old unit tests). New code MUST
 * use the 3-arg form; this overload exists so previously minted sessions and
 * existing callers keep verifying without a flag day.
 */
export async function signSession(telegramId: number, secret: string): Promise<string>;
export async function signSession(
  userIdOrTelegramId: number,
  telegramIdOrSecret: number | string | null,
  secretOrNothing?: string,
): Promise<string> {
  const claims =
    typeof secretOrNothing === "string"
      ? {
          uid: userIdOrTelegramId,
          ...(typeof telegramIdOrSecret === "number" ? { tid: telegramIdOrSecret } : {}),
        }
      : { tid: userIdOrTelegramId };
  const secret = (
    typeof secretOrNothing === "string" ? secretOrNothing : telegramIdOrSecret
  ) as string;
  return new SignJWT(claims)
    .setProtectedHeader({ alg: "HS256" })
    .setIssuedAt()
    .setExpirationTime(SESSION_TTL)
    .sign(new TextEncoder().encode(secret));
}

/** Resolved session identity (D-82): userId subject, telegramId optional. */
export interface SessionClaims {
  /** Present on Phase 6 tokens; null on legacy tid-only tokens. */
  userId: number | null;
  /** Present on Telegram-linked sessions; null on email-only accounts. */
  telegramId: number | null;
}

function toFiniteNumber(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

/**
 * Session identity plus the token's issue time (WR-01 revocation). `issuedAt`
 * is the second-truncated `iat`; null when absent/non-finite. Kept SEPARATE
 * from the public `SessionClaims` shape so `verifySession`'s exact
 * `{ userId, telegramId }` contract (asserted by exact-match tests) is
 * untouched.
 */
export interface VerifiedSessionClaims extends SessionClaims {
  issuedAt: number | null;
}

/**
 * Verify a session JWT with an explicit HS256 allow-list (rejects alg:none
 * and wrong-secret tokens) and surface the token issue time for the
 * credential-watermark gate. Accepts Phase 6 `{ uid, tid? }` tokens AND
 * legacy `{ tid }` tokens (userId null — the caller resolves it via the
 * `User.telegramId` row). Returns null — never throws.
 */
export async function verifySessionWithIssuedAt(
  token: string,
  secret: string,
): Promise<VerifiedSessionClaims | null> {
  try {
    const { payload } = await jwtVerify(token, new TextEncoder().encode(secret), {
      algorithms: ["HS256"],
    });
    const userId = toFiniteNumber(payload["uid"]);
    const telegramId = toFiniteNumber(payload["tid"]);
    if (userId === null && telegramId === null) return null;
    return { userId, telegramId, issuedAt: toFiniteNumber(payload["iat"]) };
  } catch {
    return null;
  }
}

/**
 * Verify a session JWT. Returns EXACTLY `{ userId, telegramId }` (no `iat`) so
 * the existing exact-match assertions stay green; the watermark gate uses
 * `verifySessionWithIssuedAt` instead. Returns null — never throws.
 */
export async function verifySession(
  token: string,
  secret: string,
): Promise<SessionClaims | null> {
  const claims = await verifySessionWithIssuedAt(token, secret);
  if (claims === null) return null;
  return { userId: claims.userId, telegramId: claims.telegramId };
}

// Admin "login as user" sessions are deliberately SHORT (1h) and carry the
// actor's telegram id in an `act` claim. Normal gates ignore that claim, so the
// impersonated session has exactly the target's permissions; the dedicated
// stop route reads it to restore the administrator's own session.
const IMPERSONATION_TTL = "1h";

export interface ImpersonationClaims {
  userId: number;
  telegramId: number | null;
  actorTelegramId: number;
}

/** Mint a short-lived session with a signed admin-actor claim. */
export async function signImpersonationSession(
  userId: number,
  telegramId: number | null,
  actorTelegramId: number,
  secret: string,
): Promise<string> {
  return new SignJWT({
    uid: userId,
    ...(telegramId === null ? {} : { tid: telegramId }),
    act: actorTelegramId,
  })
    .setProtectedHeader({ alg: "HS256" })
    .setIssuedAt()
    .setExpirationTime(IMPERSONATION_TTL)
    .sign(new TextEncoder().encode(secret));
}

/** Verify an impersonation session; a plain session never has `act`. */
export async function verifyImpersonationSession(
  token: string,
  secret: string,
): Promise<ImpersonationClaims | null> {
  try {
    const { payload } = await jwtVerify(token, new TextEncoder().encode(secret), {
      algorithms: ["HS256"],
    });
    const userId = toFiniteNumber(payload["uid"]);
    const actorTelegramId = toFiniteNumber(payload["act"]);
    if (userId === null || actorTelegramId === null) return null;
    return {
      userId,
      telegramId: toFiniteNumber(payload["tid"]),
      actorTelegramId,
    };
  } catch {
    return null;
  }
}

/** Serialize the httpOnly session cookie (secure only in production, Pitfall 4). */
export function buildSessionCookie(token: string, secure: boolean): string {
  return buildSessionCookieWithMaxAge(token, secure, SESSION_MAX_AGE_SEC);
}

/** Same flags, explicit lifetime — used by the 1h admin impersonation token. */
export function buildSessionCookieWithMaxAge(
  token: string,
  secure: boolean,
  maxAgeSec: number,
): string {
  const parts = [
    `${SESSION_COOKIE}=${token}`,
    "Path=/",
    `Max-Age=${Math.max(1, Math.trunc(maxAgeSec))}`,
    "HttpOnly",
    "SameSite=Lax",
  ];
  if (secure) parts.push("Secure");
  return parts.join("; ");
}

/** Serialize the session-clearing cookie for logout (shared by all auth methods, D-86). */
export function buildClearSessionCookie(secure: boolean): string {
  const parts = [`${SESSION_COOKIE}=`, "Path=/", "Max-Age=0", "HttpOnly", "SameSite=Lax"];
  if (secure) parts.push("Secure");
  return parts.join("; ");
}
