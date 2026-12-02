// Mobile Telegram deep-link nonce flow (Phase 18 UAT gap #1).
//
// Regression guard for the P0 found in UAT #4: the app issues a `nonce_<32hex>`
// token and the bot must bind it, otherwise `telegram/poll` stays 202 forever.
// Exercises parse → bind → poll (202 → 200 token pair) against real Postgres,
// plus every rejection path: cabinet `link_` tokens, re-aimed nonces, expiry,
// double consumption, and the other start-payload branches.
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import type { NextRequest } from "next/server";

import { GET as pollGET } from "../../app/api/mobile/auth/telegram/poll/route";
import { POST as noncePOST } from "../../app/api/mobile/auth/telegram/nonce/route";
import { prisma } from "../../lib/prisma";
import {
  TELEGRAM_NONCE_BUDGET,
  TELEGRAM_NONCE_IP_BUDGET,
  TELEGRAM_POLL_BUDGET,
} from "../../lib/telegram-mobile-rate-limit";
import {
  bindMobileNonce,
  NONCE_PREFIX,
  NONCE_TOKEN_SHAPE,
  parseNonceStartPayload,
} from "../../lib/telegram-mobile-nonce";
import { LOGIN_START_PREFIX } from "../../lib/telegram-login";
import { LINK_START_PREFIX } from "../../lib/telegram-link";

const TG = 960000801;
const OTHER_TG = 960000802;

// The handshake routes are per-client-IP throttled (lib/telegram-mobile-rate-limit):
// every run takes its own two buckets so a repeated run cannot inherit an
// earlier window, and the throttle test can exhaust one without starving the
// round-trip tests.
const RUN_TAG = Date.now() % 120;
const RUN_IP = `198.51.100.${RUN_TAG + 1}`;
const THROTTLE_IP = `198.51.100.${RUN_TAG + 121}`;
// A CGNAT-style address used by the poll-flow isolation test.
const POLL_IP = `203.0.113.${RUN_TAG + 1}`;
// Addresses for the two nonce limiter paths.
const INSTALL_IP = `192.0.2.${RUN_TAG + 1}`;
const BACKSTOP_IP = `192.0.2.${RUN_TAG + 121}`;

function nonceReq(ip: string, installationId?: string): Promise<Response> {
  return noncePOST(
    new Request("http://localhost/api/mobile/auth/telegram/nonce", {
      method: "POST",
      headers: {
        "x-real-ip": ip,
        ...(installationId ? { "x-installation-id": installationId } : {}),
      },
    }) as unknown as NextRequest,
  );
}

function pollReq(nonce: string, ip?: string): Promise<Response> {
  return pollGET(
    new Request(
      `http://localhost/api/mobile/auth/telegram/poll?nonce=${nonce}`,
      ip ? { headers: { "x-real-ip": ip } } : undefined,
    ) as unknown as NextRequest,
  );
}

async function cleanup(): Promise<void> {
  await prisma.telegramLinkToken.deleteMany({});
  // Drop only the handshake counters this suite can create.
  await prisma.loginAttempt.deleteMany({
    where: { email: { startsWith: "__tg_" } },
  });
  for (const tg of [TG, OTHER_TG]) {
    const user = await prisma.user.findUnique({
      where: { telegramId: BigInt(tg) },
      select: { id: true },
    });
    if (user) {
      await prisma.outbox.deleteMany({ where: { order: { userId: user.id } } });
      await prisma.order.deleteMany({ where: { userId: user.id } });
      await prisma.keyCache.deleteMany({ where: { userId: user.id } });
    }
  }
  await prisma.user.deleteMany({
    where: { telegramId: { in: [BigInt(TG), BigInt(OTHER_TG)] } },
  });
}

/** Issue a nonce through the real route so shape/TTL can never drift. */
async function issueNonce(ip: string = RUN_IP): Promise<string> {
  const res = await nonceReq(ip);
  expect(res.status).toBe(200);
  const body = (await res.json()) as { nonce: string };
  expect(NONCE_TOKEN_SHAPE.test(body.nonce)).toBe(true);
  return body.nonce;
}

beforeAll(cleanup);
afterAll(cleanup);

describe("telegram handshake throttle", () => {
  it("bounds one install's nonce creations and spares CGNAT neighbours", async () => {
    const installA = `install-a-${RUN_TAG}`;
    const installB = `install-b-${RUN_TAG}`;

    let allowed = 0;
    let denied: Response | null = null;
    for (let i = 0; i < TELEGRAM_NONCE_BUDGET.maxRequests + 1; i++) {
      const res = await nonceReq(INSTALL_IP, installA);
      if (res.status === 429) {
        denied = res;
        break;
      }
      expect(res.status).toBe(200);
      allowed++;
    }

    expect(allowed).toBe(TELEGRAM_NONCE_BUDGET.maxRequests);
    expect(denied).not.toBeNull();
    expect(Number(denied?.headers.get("retry-after"))).toBeGreaterThan(0);

    // Same shared address, different install: its own tight bucket, so one
    // user's flood never locks a CGNAT neighbour out of signing in.
    expect((await nonceReq(INSTALL_IP, installB)).status).toBe(200);
  });

  it("keeps an address backstop sized for a crowd, not for one person", async () => {
    let allowed = 0;
    let denied = 0;
    for (let i = 0; i < TELEGRAM_NONCE_IP_BUDGET.maxRequests + 1; i++) {
      const res = await nonceReq(BACKSTOP_IP);
      if (res.status === 429) {
        denied++;
        break;
      }
      expect(res.status).toBe(200);
      allowed++;
    }

    // A shared carrier address survives far more than one person's budget...
    expect(allowed).toBe(TELEGRAM_NONCE_IP_BUDGET.maxRequests);
    // ...and a scripted source is still bounded.
    expect(denied).toBe(1);
  });
});

describe("poll flow throttle", () => {
  it("bounds one (IP, nonce) flow and leaves the same IP's other flow alone", async () => {
    const nonceA = await issueNonce(POLL_IP);
    const nonceB = await issueNonce(POLL_IP);

    let allowed = 0;
    let denied: Response | null = null;
    for (let i = 0; i < TELEGRAM_POLL_BUDGET.maxRequests + 1; i++) {
      const res = await pollReq(nonceA, POLL_IP);
      if (res.status === 429) {
        denied = res;
        break;
      }
      expect(res.status).toBe(202);
      allowed++;
    }

    expect(allowed).toBe(TELEGRAM_POLL_BUDGET.maxRequests);
    expect(denied).not.toBeNull();
    expect(Number(denied?.headers.get("retry-after"))).toBeGreaterThan(0);

    // CGNAT: the same address signing in with another nonce is unaffected.
    expect((await pollReq(nonceB, POLL_IP)).status).toBe(202);
  });
});

describe("parseNonceStartPayload", () => {
  it("accepts only nonce_ payloads", () => {
    const nonce = `${NONCE_PREFIX}${"a".repeat(32)}`;
    expect(parseNonceStartPayload(nonce)).toBe(nonce);
  });

  it("rejects the other /start branches and malformed tokens", () => {
    for (const payload of [
      undefined,
      null,
      "",
      "3SET-ABC123",
      `${LOGIN_START_PREFIX}${"b".repeat(48)}`,
      `${LINK_START_PREFIX}${"c".repeat(48)}`,
      `${NONCE_PREFIX}short`,
      `${NONCE_PREFIX}${"z".repeat(32)}`, // non-hex
      `${NONCE_PREFIX}${"a".repeat(31)}`,
    ]) {
      expect(parseNonceStartPayload(payload as string | null | undefined)).toBeNull();
    }
  });
});

describe("mobile nonce round trip", () => {
  it("poll is pending until the bot binds, then returns a token pair", async () => {
    const nonce = await issueNonce();

    const pending = await pollReq(nonce);
    expect(pending.status).toBe(202);
    expect(await pending.json()).toEqual({ status: "pending" });

    const bound = await bindMobileNonce(nonce, TG);
    expect(bound).toEqual({ kind: "bound", alreadyBound: false });

    const ok = await pollReq(nonce);
    expect(ok.status).toBe(200);
    const body = (await ok.json()) as {
      tokenPair?: { accessToken?: string; refreshToken?: string };
    };
    expect(typeof body.tokenPair?.accessToken).toBe("string");
    expect(typeof body.tokenPair?.refreshToken).toBe("string");
  });

  it("creates the user row for the authorizing Telegram id", async () => {
    const nonce = await issueNonce();
    await bindMobileNonce(nonce, TG);
    const res = await pollReq(nonce);
    expect(res.status).toBe(200);
    const user = await prisma.user.findUnique({
      where: { telegramId: BigInt(TG) },
      select: { id: true },
    });
    expect(user).not.toBeNull();
  });

  it("is single-use: a second poll is 409", async () => {
    const nonce = await issueNonce();
    await bindMobileNonce(nonce, TG);
    expect((await pollReq(nonce)).status).toBe(200);
    expect((await pollReq(nonce)).status).toBe(409);
  });

  it("rebinding the same Telegram id is idempotent", async () => {
    const nonce = await issueNonce();
    expect(await bindMobileNonce(nonce, TG)).toEqual({ kind: "bound", alreadyBound: false });
    expect(await bindMobileNonce(nonce, TG)).toEqual({ kind: "bound", alreadyBound: true });
  });

  it("refuses to re-aim a bound nonce at a different Telegram id", async () => {
    const nonce = await issueNonce();
    await bindMobileNonce(nonce, TG);
    expect(await bindMobileNonce(nonce, OTHER_TG)).toEqual({ kind: "invalid" });
    // The original binding still wins.
    expect((await pollReq(nonce)).status).toBe(200);
  });

  it("rejects an expired nonce", async () => {
    const nonce = await issueNonce();
    await prisma.telegramLinkToken.update({
      where: { token: nonce },
      data: { expiresAt: new Date(Date.now() - 1000) },
    });
    expect(await bindMobileNonce(nonce, TG)).toEqual({ kind: "invalid" });
    expect((await pollReq(nonce)).status).toBe(410);
  });

  it("rejects a consumed nonce", async () => {
    const nonce = await issueNonce();
    await prisma.telegramLinkToken.update({
      where: { token: nonce },
      data: { consumedAt: new Date() },
    });
    expect(await bindMobileNonce(nonce, TG)).toEqual({ kind: "invalid" });
  });

  it("never binds a cabinet link_ token that already has a userId", async () => {
    // A `link_` row belongs to an authenticated cabinet account; a mobile nonce
    // must not be able to attach itself to it.
    const token = `${NONCE_PREFIX}${"d".repeat(32)}`;
    const owner = await prisma.user.create({
      data: { email: `nonce-owner-${Date.now().toString(36)}@example.test` },
      select: { id: true },
    });
    await prisma.telegramLinkToken.create({
      data: { token, userId: owner.id, expiresAt: new Date(Date.now() + 60_000) },
    });
    expect(await bindMobileNonce(token, TG)).toEqual({ kind: "invalid" });
    const row = await prisma.telegramLinkToken.findUnique({
      where: { token },
      select: { telegramId: true },
    });
    expect(row?.telegramId).toBeNull();
    await prisma.user.delete({ where: { id: owner.id } });
  });

  it("rejects unknown and malformed tokens", async () => {
    expect(await bindMobileNonce(`${NONCE_PREFIX}${"e".repeat(32)}`, TG)).toEqual({
      kind: "invalid",
    });
    expect(await bindMobileNonce("not-a-nonce", TG)).toEqual({ kind: "invalid" });
  });
});
