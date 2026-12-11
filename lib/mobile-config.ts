// lib/mobile-config.ts — pure Server → complete sing-box v1.14.4 TUN config
// transform (Phase 20, D-01/D-04/D-08). No env, no next/headers, no DB, no
// network, no logging. Never throws: malformed input yields a harmless config
// with no chosen outbound, never a fabricated server or a fake IP.
//
// The chosen `Server.outbound` is copied verbatim into the correct sing-box
// section: WireGuard is an `endpoint` in 1.14 (NOT an outbound); every other
// protocol stays an `outbound`. The raw share link is never retained here and
// nothing in this module is ever logged. Secrets in the outbound are the
// payload the authenticated client needs — they are not rendered in metadata.

import type { PoolTab, Proto, Server, ServerOutbound } from "./server-pool";

export interface MobileConfigServerMeta {
  id: string;
  city: string;
  flag: string;
  proto: Proto;
  sni?: string;
  tab: PoolTab;
}

/** sing-box 1.14 UDP DNS server. The new format uses `server`/`server_port`,
 * never the legacy `address` key (the real parser rejects `address`). */
export interface MobileConfigDnsServer {
  type: string;
  tag: string;
  server?: string;
  server_port?: number;
  /** Forces DNS through the paid outbound — a new UDP server dials DIRECT by default. */
  detour?: string;
}

export interface MobileConfig {
  log: { level: string };
  dns: {
    servers: MobileConfigDnsServer[];
    strategy?: string;
    final: string;
  };
  inbounds: Array<{
    type: string;
    tag: string;
    address: string[];
    mtu: number;
    dns_mode: string;
    dns_address: string[];
    auto_route: boolean;
    strict_route: boolean;
    stack: string;
  }>;
  endpoints: ServerOutbound[];
  outbounds: ServerOutbound[];
  /** First rule hijacks DNS; the second selects the paid outbound. */
  route: {
    rules?: Array<{ action?: string; outbound?: string; port?: number }>;
    final: string;
    /** Resolver for dial fields (the server's own domain), never for user traffic. */
    default_domain_resolver?: string;
  };
}

/** Smoke-proven TUN values (20-RESEARCH.md §1/§9, CheckConfig accepted). */
function tunInbound(): MobileConfig["inbounds"][number] {
  return {
    type: "tun",
    tag: "tun-in",
    // D-01: keep the IPv6 TUN address — the always-on kill switch must still
    // cover ::/0. Only the IPv6 *resolver* is removed (no fdfe:...::2 below).
    address: ["172.18.0.1/30", "fdfe:dcba:9876::1/126"],
    mtu: 1500,
    dns_mode: "hijack",
    dns_address: ["172.18.0.2"],
    auto_route: true,
    strict_route: true,
    stack: "gvisor",
  };
}

/** Tolerant copy of a phase-19 Server.outbound. No field is invented or dropped. */
function outboundOf(server: unknown): ServerOutbound | null {
  if (!server || typeof server !== "object" || Array.isArray(server)) return null;
  const candidate = (server as { outbound?: unknown }).outbound;
  if (!candidate || typeof candidate !== "object" || Array.isArray(candidate)) return null;
  const outbound = candidate as Record<string, unknown>;
  if (typeof outbound.type !== "string" || !outbound.type) return null;
  return { ...outbound } as ServerOutbound;
}

/**
 * Build a complete, opaque sing-box TUN config for one phase-19 Server.
 * Pure and never-throwing. The caller (JWT + active-key gated route) is the
 * only place this is invoked; no raw share link or `links[]` is accepted here.
 */
export function buildMobileConfig(server: unknown): MobileConfig {
  const outbound = outboundOf(server);
  // sing-box 1.14: WireGuard is an endpoint, never an outbound (D-08).
  const isWireGuard = outbound?.type === "wireguard";
  const endpoints: ServerOutbound[] = isWireGuard && outbound ? [outbound] : [];
  const outbounds: ServerOutbound[] = [{ type: "direct", tag: "direct" }];
  if (outbound && !isWireGuard) outbounds.push(outbound);
  // sing-box 1.14: `route.final` is the DEFAULT outbound. With no rule and
  // `final: "direct"` every packet would leave the tunnel directly, making the
  // selected VLESS/Reality outbound (or WireGuard endpoint) dead data. The
  // chosen tag is therefore both the default and the single route target;
  // `direct` stays declared only as a fallback for a malformed server.
  const chosenTag =
    outbound && typeof outbound.tag === "string" && outbound.tag
      ? outbound.tag
      : null;
  // WR-05 / research A2 RESOLVED: sing-box 1.14 resolves a DNS `detour` tag
  // through the endpoint manager when it is not declared in `outbounds`
  // (OutboundManager.Outbound falls back to EndpointManager.Get). Verified with
  // the real libbox.CheckConfig and a runtime resolution probe in
  // 23-SECURITY-FIX.md: the WireGuard endpoint tag is accepted and resolves as
  // a wireguard outbound. So every selected server — including the WireGuard
  // «Обход белых списков» pool — detours DNS through the paid tunnel; `direct`
  // is used only when no server could be selected at all.
  const dnsDetour = chosenTag ?? "direct";

  return {
    log: { level: "error" },
    // D-01: IPv4-only Cloudflare resolvers. DNS uses TCP (port 53), not UDP:
    // the whitelist pool's VLESS/Reality links use the gRPC transport, which
    // carries TCP only — a UDP DNS server detoured through them never gets a
    // reply, so every lookup inside the tunnel fails. TCP DNS travels the same
    // paid detour and works for both regular outbounds and the WireGuard
    // endpoint. The server holds the whole DNS shape; the client assembles
    // nothing (phase 20 D-01).
    dns: {
      servers: [
        {
          // sing-box 1.14 rejects a config whose dial fields (for example the
          // VPN server's own domain) have no resolver. That lookup must stay
          // outside the tunnel: with the detoured resolver the client waits on
          // a server it cannot reach yet. User lookups still use `final`
          // (cf-v4-1, detoured) — measured with the real sing-box 1.14.4.
          type: "tcp",
          tag: "cf-v4-direct",
          server: "1.1.1.1",
          server_port: 53,
        },
        {
          type: "tcp",
          tag: "cf-v4-1",
          server: "1.1.1.1",
          server_port: 53,
          detour: dnsDetour,
        },
        {
          type: "tcp",
          tag: "cf-v4-2",
          server: "1.0.0.1",
          server_port: 53,
          detour: dnsDetour,
        },
      ],
      strategy: "ipv4_only",
      final: "cf-v4-1",
    },
    inbounds: [tunInbound()],
    endpoints,
    outbounds,
    // hijack-dns must be the FIRST rule so the explicit 172.18.0.2 hijack
    // address is not swallowed by the ordinary paid-outbound rule.
    // `port: 53` must guard the hijack: a condition-less hijack-dns rule also
    // matches TCP, and sing-box then treats every HTTPS stream as DNS-over-TCP
    // and the connection hangs (seen on the Windows tunnel).
    route: chosenTag
      ? {
          rules: [{ action: "hijack-dns", port: 53 }, { outbound: chosenTag }],
          final: chosenTag,
          default_domain_resolver: "cf-v4-direct",
        }
      : { final: "direct" },
  };
}

/**
 * Minimal panel metadata only. SNI is whitelist-only (phase-19 D-03); the
 * simple pool never carries it. No share link, outbound, or secret field.
 */
export function serverMeta(server: Server): MobileConfigServerMeta {
  const meta: MobileConfigServerMeta = {
    id: server.id,
    city: server.city,
    flag: server.flag,
    proto: server.proto,
    tab: server.tab,
  };
  if (server.tab === "whitelist" && typeof server.sni === "string" && server.sni) {
    meta.sni = server.sni;
  }
  return meta;
}
