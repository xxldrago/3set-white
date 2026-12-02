// The Telegram mobile handshake is unauthenticated: nonce creates a DB row per
// call and poll can be flooded. These are pure fixed-window assertions (no DB,
// no network): the window must admit a real sign-in flow, deny past the budget
// with a server-computed Retry-After, and reset once the window elapses.
import { describe, expect, it } from "vitest";
import {
  decideWindowedAttempt,
  installationIdFromHeader,
  TELEGRAM_NONCE_BUDGET,
  TELEGRAM_NONCE_IP_BUDGET,
  TELEGRAM_POLL_BUDGET,
  telegramNonceCounterKey,
  telegramNonceInstallCounterKey,
  telegramPollCounterKey,
} from "../../lib/telegram-mobile-rate-limit";

const NOW = 1_700_000_000_000;

describe("telegram handshake fixed window", () => {
  it("starts a fresh window for a first request", () => {
    const step = decideWindowedAttempt(null, NOW, TELEGRAM_NONCE_BUDGET);

    expect(step.decision.allowed).toBe(true);
    expect(step.nextAttempts).toBe(1);
    expect(step.windowEndsAtMs).toBe(NOW + TELEGRAM_NONCE_BUDGET.windowMs);
  });

  it("admits exactly the nonce budget and denies the next request", () => {
    const end = new Date(NOW + TELEGRAM_NONCE_BUDGET.windowMs);

    // Last allowed request (counter already at budget - 1).
    const last = decideWindowedAttempt(
      { attempts: TELEGRAM_NONCE_BUDGET.maxRequests - 1, lockedUntil: end },
      NOW,
      TELEGRAM_NONCE_BUDGET,
    );
    expect(last.decision.allowed).toBe(true);
    expect(last.nextAttempts).toBe(TELEGRAM_NONCE_BUDGET.maxRequests);

    // One past the budget is denied for the remainder of the window.
    const denied = decideWindowedAttempt(
      { attempts: TELEGRAM_NONCE_BUDGET.maxRequests, lockedUntil: end },
      NOW,
      TELEGRAM_NONCE_BUDGET,
    );
    expect(denied.decision.allowed).toBe(false);
    expect(denied.decision.retryAfterSec).toBe(
      Math.ceil(TELEGRAM_NONCE_BUDGET.windowMs / 1000),
    );
    // A denied request must not inflate the stored counter.
    expect(denied.nextAttempts).toBe(TELEGRAM_NONCE_BUDGET.maxRequests);
  });

  it("resets once the window has elapsed", () => {
    const past = new Date(NOW - 1);
    const step = decideWindowedAttempt(
      { attempts: TELEGRAM_NONCE_BUDGET.maxRequests, lockedUntil: past },
      NOW,
      TELEGRAM_NONCE_BUDGET,
    );

    expect(step.decision.allowed).toBe(true);
    expect(step.nextAttempts).toBe(1);
    expect(step.windowEndsAtMs).toBe(NOW + TELEGRAM_NONCE_BUDGET.windowMs);
  });

  it("treats a row without a window end as a fresh window", () => {
    const step = decideWindowedAttempt(
      { attempts: 7, lockedUntil: null },
      NOW,
      TELEGRAM_NONCE_BUDGET,
    );

    expect(step.decision.allowed).toBe(true);
    expect(step.nextAttempts).toBe(1);
  });

  it("keys a nonce bucket by BOTH the IP and the installation id", () => {
    const ip = "203.0.113.7";

    // The address backstop is one per IP...
    expect(telegramNonceCounterKey(ip)).toBe(telegramNonceCounterKey(ip));
    // ...while two installs behind that address get separate tight buckets, so
    // CGNAT neighbours never compete for one person's budget.
    expect(telegramNonceInstallCounterKey(ip, "install-a")).not.toBe(
      telegramNonceInstallCounterKey(ip, "install-b"),
    );
    // The tight bucket is never the address bucket.
    expect(telegramNonceInstallCounterKey(ip, "install-a")).not.toBe(
      telegramNonceCounterKey(ip),
    );
    // The address backstop is sized for a crowd, not for one person.
    expect(TELEGRAM_NONCE_IP_BUDGET.maxRequests).toBeGreaterThan(
      TELEGRAM_NONCE_BUDGET.maxRequests,
    );
  });

  it("accepts only a bounded installation id from the header", () => {
    expect(installationIdFromHeader("9f1c2d3e4a5b6c7d")).toBe(
      "9f1c2d3e4a5b6c7d",
    );
    expect(installationIdFromHeader(" abcd-1234_efgh ")).toBe(
      "abcd-1234_efgh",
    );
    for (const invalid of [null, "", "   ", "short", "x".repeat(65), "a b"]) {
      expect(installationIdFromHeader(invalid)).toBeUndefined();
    }
  });

  it("keys a poll bucket by BOTH the IP and the nonce (CGNAT-safe)", () => {
    const ip = "203.0.113.7";

    // The same nonce from the same IP is one bucket...
    expect(telegramPollCounterKey(ip, "nonce_a")).toBe(
      telegramPollCounterKey(ip, "nonce_a"),
    );
    // ...while another sign-in from the SAME address is a different bucket, so
    // a shared CGNAT address never makes users compete for one budget.
    expect(telegramPollCounterKey(ip, "nonce_a")).not.toBe(
      telegramPollCounterKey(ip, "nonce_b"),
    );
    // The same nonce polled from another address is also its own bucket.
    expect(telegramPollCounterKey(ip, "nonce_a")).not.toBe(
      telegramPollCounterKey("203.0.113.8", "nonce_a"),
    );
  });

  it("polls a full 10-minute nonce flow without tripping the budget", () => {
    const budget = TELEGRAM_POLL_BUDGET;
    // 10 min at ~2 s per poll.
    const requestsPerFlow = Math.ceil((10 * 60 * 1000) / 2000);
    expect(requestsPerFlow).toBeLessThan(budget.maxRequests);

    let row: { attempts: number; lockedUntil: Date | null } | null = null;
    const end = new Date(NOW + budget.windowMs);
    for (let i = 0; i < requestsPerFlow; i++) {
      const step = decideWindowedAttempt(row, NOW, budget);
      expect(step.decision.allowed).toBe(true);
      row = { attempts: step.nextAttempts, lockedUntil: end };
    }
    expect(row?.attempts).toBe(requestsPerFlow);
  });
});
