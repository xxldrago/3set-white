// Partner-subdomain router (edge, no DB): `<name>.3set.online` → the
// server-side resolver at `/sub/<name>` (which pins `?ref=` or redirects
// home). Only the bare `<name>.3set.online` host matches — apex, the cabinet
// hosts (`panel.*` / `dash.*`), localhost, and reserved names pass through.
//
// Requires (owner ops, outside code): wildcard DNS `*.3set.online` → this
// host, nginx `server_name *.3set.online` on the same vhost, and a wildcard
// cert (DNS-01). Without those, partner hosts never reach this code.
import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";

const PARENT = "3set.online";
// Both names have served the cabinet (`dash` is the older one and is still
// used in APP_BASE_URL / partner proxy-domain redirects). Treating both as
// primary keeps `/r/<code>` and `/sub/<name>` on the same origin.
const MAIN_HOSTS = new Set([`panel.${PARENT}`, `dash.${PARENT}`]);

// Edge-safe copy of the reserved set (lib/referrals.ts pulls Prisma, which
// cannot run in the edge runtime — keep the two lists in sync).
const RESERVED = new Set([
  "www",
  "my",
  "panel",
  "api",
  "admin",
  "app",
  "status",
  "mail",
  "cdn",
  "static",
  "sub",
  "smtp",
  "ftp",
  "blog",
  "support",
  "pay",
]);

export function middleware(req: NextRequest): NextResponse {
  const host = req.nextUrl.hostname.toLowerCase();
  if (MAIN_HOSTS.has(host)) return NextResponse.next();
  const match = host.endsWith(`.${PARENT}`)
    ? host.slice(0, -(PARENT.length + 1))
    : null;
  // Single-label, assignable names only (`a.3set.online` — not apex,
  // multi-level, or reserved infrastructure names).
  if (!match || match.length === 0 || match.includes(".") || RESERVED.has(match)) {
    return NextResponse.next();
  }
  const url = req.nextUrl.clone();
  url.host = host; // stay on the host the visitor used (panel or dash)
  url.protocol = "https:";
  url.pathname = `/sub/${match}`;
  url.search = "";
  return NextResponse.redirect(url, 307);
}

export const config = {
  // Skip static assets, Next internals, and API (API rides the main host).
  matcher: ["/((?!_next/static|_next/image|favicon.ico|icons|manifest.webmanifest|api).*)"],
};
