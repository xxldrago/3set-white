// Partner proxy domains ("прокладки"). A partner points a domain they own at
// this server (A record); this module stores the desired state and exposes a
// small, secret-authenticated work queue. The actual TLS + nginx work is done
// on the host by scripts/provision_partner_domains.py, which reuses the
// existing certbot sidecar (HTTP-01 webroot) and nginx include directory.
//
// Nothing here shells out or touches the filesystem: the app only owns rows,
// validation and the redirect target. That keeps the worker protocol testable
// and prevents a request from ever issuing certs inside the web container.
import { createHash, timingSafeEqual } from "node:crypto";
import { env } from "./env";
import { logger } from "./logger";
import { prisma } from "./prisma";
import { REFERRAL_CODE_RE } from "./referrals";

export const PARTNER_DOMAIN_STATUSES = ["pending", "active", "failed", "deleting"] as const;
export type PartnerDomainStatus = (typeof PARTNER_DOMAIN_STATUSES)[number];

/** Domain labels only — no scheme, port, path, IP literal or wildcard. */
const DOMAIN_RE = /^(?=.{4,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/;
const MAX_DOMAINS_PER_PARTNER = 10;
/** Hard global cap — Let's Encrypt rate limits are shared by the whole host. */
const MAX_DOMAINS_TOTAL = 200;
const RETRY_DELAY_MS = 15 * 60 * 1000;
const CLAIM_LEASE_MS = 5 * 60 * 1000;
const MAX_ERROR_CHARS = 400;

/** Our own host space is served by the existing subdomain flow, not here. */
const FIXED_OWN_PARENTS = ["3set.online"];

function ownHostname(): string | null {
  try {
    return new URL(env.APP_BASE_URL).hostname.toLowerCase().replace(/\.$/, "");
  } catch {
    return null;
  }
}

/**
 * Accept pasted forms like `HTTPS://VPN.Example.COM/foo` but store only the
 * canonical lowercase hostname. Reject IP literals, wildcards, punycode
 * surprises and `*.3set.online` (those use the admin subdomain flow).
 */
export function normalizePartnerDomain(raw: string): string | null {
  let value = raw.trim().toLowerCase();
  value = value.replace(/^[a-z][a-z0-9+.-]*:\/\//, "");
  value = value.split(/[/?#@:]/)[0] ?? "";
  value = value.replace(/\.+$/, "");
  if (!DOMAIN_RE.test(value)) return null;
  const parents = new Set(FIXED_OWN_PARENTS);
  const own = ownHostname();
  if (own) parents.add(own.split(".").slice(-2).join("."));
  for (const parent of parents) {
    if (value === parent || value.endsWith(`.${parent}`)) return null;
  }
  return value;
}

/** Redirect target installed in nginx. Only validated codes reach this. */
export function partnerDomainRedirectUrl(code: string): string {
  const base = env.APP_BASE_URL.replace(/\/+$/, "");
  return `${base}/r/${code}`;
}

export interface AttachableCode {
  code: string;
  label: string;
}

function displayName(row: {
  firstName: string | null;
  lastName: string | null;
  username: string | null;
  email: string | null;
}): string | null {
  const full = [row.firstName, row.lastName]
    .map((part) => part?.trim() ?? "")
    .filter((part) => part.length > 0)
    .join(" ")
    .trim();
  return full.length > 0 ? full : (row.username ?? row.email ?? null);
}

/**
 * Codes a partner may attach a domain to: their own code, every link they
 * minted (including links targeting a subpartner), and direct subpartners'
 * own codes. All of these already resolve through `resolveReferralCode`, so
 * an installed redirect pins attribution exactly like a normal `?ref=` link.
 */
export async function listAttachableCodes(ownerId: number): Promise<AttachableCode[]> {
  const [me, links, subs] = await Promise.all([
    prisma.user.findUnique({
      where: { id: ownerId },
      select: { referralCode: true },
    }),
    prisma.referralLink.findMany({
      where: { ownerId },
      orderBy: { createdAt: "desc" },
      select: { code: true, label: true, target: { select: { firstName: true, lastName: true, username: true, email: true } } },
    }),
    prisma.user.findMany({
      where: { referredById: ownerId },
      orderBy: { createdAt: "desc" },
      take: 50,
      select: {
        id: true,
        referralCode: true,
        firstName: true,
        lastName: true,
        username: true,
        email: true,
      },
    }),
  ]);
  const codes: AttachableCode[] = [];
  const seen = new Set<string>();
  const push = (code: string | null | undefined, label: string): void => {
    if (!code || !REFERRAL_CODE_RE.test(code) || seen.has(code)) return;
    seen.add(code);
    codes.push({ code, label });
  };
  push(me?.referralCode, "Моя ссылка");
  for (const link of links) {
    push(link.code, link.label || `Ссылка ${link.code} · ${displayName(link.target) ?? "субпартнёр"}`);
  }
  for (const sub of subs) {
    push(sub.referralCode, `Субпартнёр: ${displayName(sub) ?? `#${sub.id}`}`);
  }
  return codes;
}

export interface PartnerDomainRow {
  id: string;
  domain: string;
  code: string;
  status: PartnerDomainStatus;
  lastError: string | null;
  createdAt: Date;
  activeAt: Date | null;
}

function toRow(row: {
  id: string;
  domain: string;
  code: string;
  status: string;
  lastError: string | null;
  createdAt: Date;
  activeAt: Date | null;
}): PartnerDomainRow {
  return {
    id: row.id,
    domain: row.domain,
    code: row.code,
    status: PARTNER_DOMAIN_STATUSES.includes(row.status as PartnerDomainStatus)
      ? (row.status as PartnerDomainStatus)
      : "pending",
    lastError: row.lastError,
    createdAt: row.createdAt,
    activeAt: row.activeAt,
  };
}

export async function listPartnerDomains(userId: number): Promise<PartnerDomainRow[]> {
  const rows = await prisma.partnerDomain.findMany({
    where: { ownerId: userId },
    orderBy: { createdAt: "desc" },
    take: MAX_DOMAINS_PER_PARTNER,
    select: {
      id: true,
      domain: true,
      code: true,
      status: true,
      lastError: true,
      createdAt: true,
      activeAt: true,
    },
  });
  return rows.map(toRow);
}

/** Serialized view for the cabinet island (shared by /domains and /links). */
export interface PartnerDomainsView {
  domains: {
    id: string;
    domain: string;
    code: string;
    status: PartnerDomainStatus;
    lastError: string | null;
    createdAt: string;
    activeAt: string | null;
  }[];
  codes: AttachableCode[];
}

/** One server loader so both partner pages render identical domain state. */
export async function loadPartnerDomainsView(userId: number): Promise<PartnerDomainsView> {
  // Own code must exist before the picker is built (lazy code issuance).
  const { ensureReferralCode } = await import("./referrals");
  await ensureReferralCode(userId);
  const [domains, codes] = await Promise.all([
    listPartnerDomains(userId),
    listAttachableCodes(userId),
  ]);
  return {
    domains: domains.map((row) => ({
      id: row.id,
      domain: row.domain,
      code: row.code,
      status: row.status,
      lastError: row.lastError,
      createdAt: row.createdAt.toISOString(),
      activeAt: row.activeAt?.toISOString() ?? null,
    })),
    codes,
  };
}

export type CreatePartnerDomainOutcome =
  | { ok: true; row: PartnerDomainRow }
  | { ok: false; reason: "invalid_domain" | "invalid_code" | "taken" | "limit" };

/** Create (or resurrect) a domain binding for an attachable referral code. */
export async function createPartnerDomain(
  userId: number,
  input: { domain: string; code: string },
): Promise<CreatePartnerDomainOutcome> {
  const domain = normalizePartnerDomain(input.domain);
  const code = input.code.trim().toUpperCase();
  if (!domain) return { ok: false, reason: "invalid_domain" };
  if (!REFERRAL_CODE_RE.test(code)) return { ok: false, reason: "invalid_code" };
  const [allowed, count, total] = await Promise.all([
    listAttachableCodes(userId),
    prisma.partnerDomain.count({ where: { ownerId: userId } }),
    prisma.partnerDomain.count({}),
  ]);
  if (!allowed.some((row) => row.code === code)) return { ok: false, reason: "invalid_code" };
  if (count >= MAX_DOMAINS_PER_PARTNER || total >= MAX_DOMAINS_TOTAL) {
    return { ok: false, reason: "limit" };
  }

  try {
    const row = await prisma.partnerDomain.create({
      data: { ownerId: userId, domain, code, status: "pending", nextAttemptAt: new Date() },
      select: {
        id: true,
        domain: true,
        code: true,
        status: true,
        lastError: true,
        createdAt: true,
        activeAt: true,
      },
    });
    logger.info({ route: "partner-domains", outcome: "created", ownerId: userId, domain });
    return { ok: true, row: toRow(row) };
  } catch (err: unknown) {
    if (typeof err === "object" && err !== null && "code" in err && (err as { code: unknown }).code === "P2002") {
      return { ok: false, reason: "taken" };
    }
    throw err;
  }
}

/**
 * Remove a binding. An active vhost must be torn down by the worker first
 * (status `deleting`), otherwise the cert + nginx include would be orphaned.
 */
export async function deletePartnerDomain(userId: number, id: string): Promise<boolean> {
  const row = await prisma.partnerDomain.findFirst({
    where: { id, ownerId: userId },
    select: { status: true },
  });
  if (!row) return false;
  // With no host worker configured there is no vhost/cert to tear down —
  // deleting immediately avoids a row stuck in `deleting` forever.
  if (!isProvisionerConfigured()) {
    await prisma.partnerDomain.delete({ where: { id } });
    return true;
  }
  if (row.status === "active") {
    await prisma.partnerDomain.update({
      where: { id },
      data: { status: "deleting", nextAttemptAt: new Date(), lastError: null },
    });
  } else {
    await prisma.partnerDomain.delete({ where: { id } });
  }
  return true;
}

export interface WorkItem {
  id: string;
  domain: string;
  code: string;
  status: "pending" | "failed" | "deleting";
  redirectUrl: string;
}

/**
 * Claim due work for the host worker. Claiming bumps `nextAttemptAt` as a
 * short lease: a worker that dies mid-provision retries in 5 minutes, while
 * concurrent workers cannot both act on the same row.
 */
export async function claimPartnerDomainWork(): Promise<WorkItem[]> {
  const rows = await prisma.partnerDomain.findMany({
    where: {
      status: { in: ["pending", "failed", "deleting"] },
      nextAttemptAt: { lte: new Date() },
    },
    orderBy: { nextAttemptAt: "asc" },
    take: 20,
    select: { id: true, domain: true, code: true, status: true },
  });
  if (rows.length === 0) return [];
  const claimed = await prisma.partnerDomain.updateMany({
    where: { id: { in: rows.map((row) => row.id) }, nextAttemptAt: { lte: new Date() } },
    data: { nextAttemptAt: new Date(Date.now() + CLAIM_LEASE_MS) },
  });
  if (claimed.count === 0) return [];
  return rows.map((row) => ({
    id: row.id,
    domain: row.domain,
    code: row.code,
    status: row.status as WorkItem["status"],
    redirectUrl: partnerDomainRedirectUrl(row.code),
  }));
}

export interface WorkResult {
  id: string;
  domain: string;
  ok: boolean;
  error?: string | null;
}

/** Apply worker results, matching both id and domain to avoid cross-row writes. */
export async function applyPartnerDomainResults(results: WorkResult[]): Promise<number> {
  let updated = 0;
  for (const result of results.slice(0, 50)) {
    if (typeof result.id !== "string" || typeof result.domain !== "string") continue;
    const row = await prisma.partnerDomain.findFirst({
      where: { id: result.id, domain: result.domain },
      select: { status: true },
    });
    if (!row) continue;
    if (row.status === "deleting") {
      // Only a successful teardown removes the row; on failure it retries.
      if (result.ok) {
        await prisma.partnerDomain.delete({ where: { id: result.id } });
        updated += 1;
      } else if (await markFailed(result)) {
        updated += 1;
      }
      continue;
    }
    if (result.ok) {
      await prisma.partnerDomain.update({
        where: { id: result.id },
        data: { status: "active", lastError: null, activeAt: new Date(), nextAttemptAt: new Date() },
      });
      updated += 1;
      continue;
    }
    if (await markFailed(result)) updated += 1;
  }
  return updated;
}

async function markFailed(result: WorkResult): Promise<boolean> {
  const error = typeof result.error === "string" ? result.error.slice(0, MAX_ERROR_CHARS) : "provision_failed";
  const claimed = await prisma.partnerDomain.updateMany({
    where: { id: result.id, status: { not: "deleting" } },
    data: {
      status: "failed",
      lastError: error,
      nextAttemptAt: new Date(Date.now() + RETRY_DELAY_MS),
    },
  });
  if (claimed.count > 0) return true;
  // A deletion that could not be torn down retries on its own lease.
  const deleting = await prisma.partnerDomain.updateMany({
    where: { id: result.id, status: "deleting" },
    data: { lastError: error },
  });
  return deleting.count > 0;
}

/** True when the operator enabled the worker API (used for 503 vs 401). */
export function isProvisionerConfigured(): boolean {
  return Boolean(env.PARTNER_DOMAIN_PROVISIONER_SECRET);
}

/** Constant-time shared-secret check for the host worker API. */
export function isProvisionerSecret(provided: string | null | undefined): boolean {
  const expected = env.PARTNER_DOMAIN_PROVISIONER_SECRET;
  if (!expected || !provided) return false;
  const a = createHash("sha256").update(expected).digest();
  const b = createHash("sha256").update(provided).digest();
  return timingSafeEqual(a, b);
}
