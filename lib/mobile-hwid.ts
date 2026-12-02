// Deterministic per-user HWID for ARTEMIDA subscription requests.
//
// Some ARTEMIDA accounts require an HWID header to return real outbound links;
// without it subscription-links degrade to 0.0.0.0:1 placeholders. The HWID is a
// stable UUID derived from the internal user id so the same user gets the same
// provider-side device identity across requests. It is sent only server-to-server
// to the provider subscription endpoint and is NEVER logged or returned to clients.
import { createHash } from "node:crypto";

/** Stable UUID v4-shaped value derived from a user id. Not random, not secret. */
export function deriveUserHwid(userId: number): string {
  const hex = createHash("sha256")
    .update(`3set-mobile-hwid:${userId}`)
    .digest("hex")
    .slice(0, 32)
    .split("");
  // Set version (4) and variant (10xx) bits so the value is UUID-shaped.
  hex[12] = "4";
  const variant = parseInt(hex[16]!, 16);
  hex[16] = ((variant & 0x3) | 0x8).toString(16);
  const h = hex.join("");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20, 32)}`.toUpperCase();
}

export const MOBILE_HWID_HEADERS = {
  "x-device-os": "Android",
  "User-Agent": "Shadowrocket/1.0",
} as const;

export function isPlaceholderLink(link: string): boolean {
  try {
    const u = new URL(link.trim());
    return u.hostname === "0.0.0.0" || u.hostname === "127.0.0.1" || u.hostname === "localhost";
  } catch {
    return false;
  }
}

export function allPlaceholderLinks(links: string[]): boolean {
  return links.length > 0 && links.every(isPlaceholderLink);
}

export async function fetchSubscriptionLinksWithHwid(
  subscriptionUrl: string,
  hwid: string,
): Promise<string[]> {
  let text: string;
  try {
    const res = await fetch(subscriptionUrl, {
      headers: { "x-hwid": hwid, ...MOBILE_HWID_HEADERS },
      signal: AbortSignal.timeout(15_000),
    });
    if (!res.ok) return [];
    text = (await res.text()).trim();
  } catch {
    // Network/DNS/timeout: the caller keeps the provider response instead.
    return [];
  }
  let body = text;
  if (!/^[a-z0-9]+:\/\//im.test(body)) {
    try {
      const normalized = body.replace(/-/g, "+").replace(/_/g, "/");
      const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4);
      body = Buffer.from(padded, "base64").toString("utf8");
    } catch {
      return [];
    }
  }
  return body
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => /^[a-z0-9]+:\/\//i.test(l));
}
