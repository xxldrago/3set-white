// The Telegram mobile handshake is unauthenticated: nonce creates a DB row per
// call and poll can be flooded. These are pure fixed-window assertions (no DB,
// no network): the window must admit a real sign-in flow, deny past the budget
// with a server-computed Retry-After, and reset once the window elapses.
import { describe, expect, it } from "vitest";
import {
  decideWindowedAttempt,
  TELEGRAM_NONCE_BUDGET,
  TELEGRAM_POLL_BUDGET,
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
