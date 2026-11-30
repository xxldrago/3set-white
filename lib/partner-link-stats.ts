// Partner per-code statistics. Clicks are grouped by `referral_clicks.code`;
// registrations and paid orders are grouped by `users.referred_by_code` (set
// atomically in pinReferrer) and `orders.promo_code` respectively. Everything
// is scopes through codes the caller actually owns, so a partner can never
// read another partner's link or promo performance.
import { prisma } from "./prisma";
import {
  listPartnerLinks,
  listSubpartnerLinks,
  type PartnerLinkRow,
  type SubpartnerLinkRow,
} from "./referrals";

const PAID = ["paid", "provisioning", "provisioned"] as const;
const DAY_MS = 86_400_000;

export const PARTNER_STAT_PERIODS = [7, 30, 90, 365] as const;
export type PartnerStatPeriod = (typeof PARTNER_STAT_PERIODS)[number];

export function normalizePartnerStatPeriod(raw: number | undefined): PartnerStatPeriod {
  const value = Number(raw);
  return (PARTNER_STAT_PERIODS as readonly number[]).includes(value) ? (value as PartnerStatPeriod) : 30;
}

export interface PartnerCodeStat {
  code: string;
  label: string;
  kind: "own" | "link" | "subpartner";
  targetUserId: number;
  clicks: number;
  registrations: number;
  purchases: number;
  revenue: number;
}

export interface PartnerPromoStat {
  id: string;
  code: string;
  clicks: number;
  orders: number;
  revenue: number;
  usedCount: number;
}

export interface PartnerStats {
  period: PartnerStatPeriod;
  links: PartnerCodeStat[];
  promos: PartnerPromoStat[];
}

type CountRow = { code: string | null; _count: { _all: number } };
type PromoClickRow = { code: string | null; _count: { _all: number } };

function countByCode(rows: { code: string | null; _count: { _all: number } }[]): Map<string, number> {
  const map = new Map<string, number>();
  for (const row of rows) {
    if (!row.code) continue;
    map.set(row.code, (map.get(row.code) ?? 0) + row._count._all);
  }
  return map;
}

function codesOf(links: PartnerLinkRow[], subs: SubpartnerLinkRow[], ownCode: string | null) {
  const entries: { code: string; label: string; kind: PartnerCodeStat["kind"]; targetUserId: number }[] = [];
  const seen = new Set<string>();
  const push = (code: string, label: string, kind: PartnerCodeStat["kind"], targetUserId: number) => {
    if (!code || seen.has(code)) return;
    seen.add(code);
    entries.push({ code, label, kind, targetUserId });
  };
  if (ownCode) push(ownCode, "Моя ссылка", "own", 0);
  for (const link of links) {
    push(link.code, link.label || `Ссылка ${link.code}`, "link", link.targetUserId);
  }
  for (const sub of subs) {
    push(sub.code, `Субпартнёр: ${sub.displayName ?? sub.email ?? `#${sub.userId}`}`, "subpartner", sub.userId);
  }
  return entries;
}

export async function loadPartnerStats(
  userId: number,
  period: PartnerStatPeriod = 30,
): Promise<PartnerStats> {
  const from = new Date(Date.now() - (period - 1) * DAY_MS);
  const now = new Date();
  const [own, links, subs, promos] = await Promise.all([
    prisma.user.findUnique({ where: { id: userId }, select: { referralCode: true } }),
    listPartnerLinks(userId),
    listSubpartnerLinks(userId),
    prisma.promoCode.findMany({
      where: { ownerUserId: userId },
      orderBy: { createdAt: "desc" },
      select: { id: true, code: true, usedCount: true },
    }),
  ]);

  const entries = codesOf(links, subs, own?.referralCode ?? null);
  const codes = entries.map((entry) => entry.code);
  const promoCodes = promos.map((row) => row.code);

  const [clickRows, regRows, orderRows, promoClickRows, promoOrderRows] = await Promise.all([
    prisma.referralClick.groupBy({
      by: ["code"],
      where: { code: { in: codes }, kind: "referral", createdAt: { gte: from, lte: now } },
      _count: { _all: true },
    }),
    prisma.user.groupBy({
      by: ["referredByCode"],
      where: { referredByCode: { in: codes }, createdAt: { gte: from, lte: now } },
      _count: { _all: true },
    }),
    prisma.order.findMany({
      where: {
        status: { in: [...PAID] },
        paidAt: { gte: from, lte: now },
        user: { referredByCode: { in: codes } },
      },
      select: { finalAmount: true, balanceUsed: true, user: { select: { referredByCode: true } } },
    }),
    promoCodes.length
      ? prisma.referralClick.groupBy({
          by: ["code"],
          where: { code: { in: promoCodes }, createdAt: { gte: from, lte: now } },
          _count: { _all: true },
        })
      : Promise.resolve([] as PromoClickRow[]),
    promoCodes.length
      ? prisma.order.findMany({
          where: {
            status: { in: [...PAID] },
            paidAt: { gte: from, lte: now },
            promoCode: { in: promoCodes },
          },
          select: { promoCode: true, finalAmount: true, balanceUsed: true },
        })
      : Promise.resolve([] as { promoCode: string | null; finalAmount: number; balanceUsed: number }[]),
  ]);

  const clicks = countByCode(clickRows as CountRow[]);
  const registrations = countByCode(
    regRows.map((row) => ({ code: row.referredByCode, _count: row._count })),
  );
  const purchases = new Map<string, number>();
  const revenue = new Map<string, number>();
  for (const order of orderRows) {
    const code = order.user?.referredByCode;
    if (!code) continue;
    purchases.set(code, (purchases.get(code) ?? 0) + 1);
    revenue.set(code, (revenue.get(code) ?? 0) + Math.max(0, order.finalAmount - order.balanceUsed));
  }

  const promoClicks = countByCode(promoClickRows as CountRow[]);
  const promoOrders = new Map<string, number>();
  const promoRevenue = new Map<string, number>();
  for (const order of promoOrderRows) {
    const code = order.promoCode;
    if (!code) continue;
    promoOrders.set(code, (promoOrders.get(code) ?? 0) + 1);
    promoRevenue.set(code, (promoRevenue.get(code) ?? 0) + Math.max(0, order.finalAmount - order.balanceUsed));
  }

  return {
    period,
    links: entries.map((entry) => ({
      ...entry,
      clicks: clicks.get(entry.code) ?? 0,
      registrations: registrations.get(entry.code) ?? 0,
      purchases: purchases.get(entry.code) ?? 0,
      revenue: revenue.get(entry.code) ?? 0,
    })),
    promos: promos.map((row) => ({
      id: row.id,
      code: row.code,
      clicks: promoClicks.get(row.code) ?? 0,
      orders: promoOrders.get(row.code) ?? 0,
      revenue: promoRevenue.get(row.code) ?? 0,
      usedCount: row.usedCount,
    })),
  };
}
