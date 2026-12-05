// GET /api/mobile/rtt/echo — the thin tunnel RTT echo (Phase 23).
//
// The client times ONE request through the live tunnel: this route answers 204
// with no body, reads no request header and touches no database, key or
// provider. The client IP is deliberately never read, logged or stored — the
// echo exists only so the round trip can be measured. `no-store` keeps any
// proxy/CDN from answering from a cache, which would measure the wrong path.
import { NextResponse } from "next/server";

export const dynamic = "force-dynamic";

export async function GET(): Promise<Response> {
  return new NextResponse(null, {
    status: 204,
    headers: {
      "Cache-Control": "no-store, no-cache, must-revalidate",
      Pragma: "no-cache",
    },
  });
}
