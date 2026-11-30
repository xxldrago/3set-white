// /api/partner/domains — partner-only management of proxy domains ("прокладки").
// GET lists the partner's domains, POST binds a new domain to one of their
// attachable referral codes, DELETE removes a binding (an active one is torn
// down by the host worker first). The host worker has its own endpoint at
// /api/partner/domains/worker, guarded by a separate shared secret.
import { z } from "zod";
import { resolvePartnerApiUserId } from "@/lib/admin-partner";
import { logger } from "@/lib/logger";
import {
  createPartnerDomain,
  deletePartnerDomain,
  listPartnerDomains,
} from "@/lib/partner-domains";

export const dynamic = "force-dynamic";

const bodySchema = z.object({
  domain: z.string().trim().min(4).max(253),
  code: z.string().trim().length(11), // 3SET-XXXXXX
});

async function partner(): Promise<
  { ok: true; userId: number } | { ok: false; status: number; error: string }
> {
  const resolved = await resolvePartnerApiUserId();
  if (resolved.ok) return resolved;
  return {
    ok: false,
    status: resolved.error === "unauthorized" ? 401 : 404,
    error: resolved.error,
  };
}

export async function GET(): Promise<Response> {
  const caller = await partner();
  if (!caller.ok) return Response.json({ error: caller.error }, { status: caller.status });
  try {
    return Response.json({ ok: true, domains: await listPartnerDomains(caller.userId) });
  } catch {
    logger.error({ route: "partner-domains", outcome: "list_error" });
    return Response.json({ error: "internal" }, { status: 500 });
  }
}

export async function POST(req: Request): Promise<Response> {
  const caller = await partner();
  if (!caller.ok) return Response.json({ error: caller.error }, { status: caller.status });
  let raw: unknown;
  try {
    raw = await req.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const parsed = bodySchema.safeParse(raw);
  if (!parsed.success) return Response.json({ error: "bad_request" }, { status: 400 });
  try {
    const result = await createPartnerDomain(caller.userId, parsed.data);
    if (!result.ok) {
      const status = result.reason === "taken" ? 409 : 400;
      return Response.json({ error: result.reason }, { status });
    }
    return Response.json({ ok: true, domain: result.row }, { status: 201 });
  } catch {
    logger.error({ route: "partner-domains", outcome: "create_error" });
    return Response.json({ error: "internal" }, { status: 500 });
  }
}

export async function DELETE(req: Request): Promise<Response> {
  const caller = await partner();
  if (!caller.ok) return Response.json({ error: caller.error }, { status: caller.status });
  const id = new URL(req.url).searchParams.get("id")?.trim();
  if (!id) return Response.json({ error: "bad_request" }, { status: 400 });
  try {
    const removed = await deletePartnerDomain(caller.userId, id);
    if (!removed) return Response.json({ error: "not_found" }, { status: 404 });
    return Response.json({ ok: true });
  } catch {
    logger.error({ route: "partner-domains", outcome: "delete_error" });
    return Response.json({ error: "internal" }, { status: 500 });
  }
}
