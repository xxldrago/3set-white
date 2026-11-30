// Host-worker protocol for partner proxy domains. NOT a partner-facing API:
// the host script authenticates with PARTNER_DOMAIN_PROVISIONER_SECRET and
// claims pending teardown/issuance jobs, then reports the outcome. The secret
// is compared in constant time; with no secret configured the endpoint is
// closed (503) so a forgotten config cannot expose the queue.
import { z } from "zod";
import { logger } from "@/lib/logger";
import {
  applyPartnerDomainResults,
  claimPartnerDomainWork,
  isProvisionerConfigured,
  isProvisionerSecret,
} from "@/lib/partner-domains";

export const dynamic = "force-dynamic";

const resultsSchema = z.object({
  results: z
    .array(
      z.object({
        id: z.string().min(1),
        domain: z.string().min(4),
        ok: z.boolean(),
        error: z.string().max(2000).nullish(),
      }),
    )
    .max(50),
});

function guard(req: Request): Response | null {
  if (!isProvisionerConfigured()) return workerDisabled();
  if (!isProvisionerSecret(req.headers.get("x-provisioner-secret"))) {
    return Response.json({ error: "unauthorized" }, { status: 401 });
  }
  return null;
}

function workerDisabled(): Response {
  return Response.json({ error: "worker_disabled" }, { status: 503 });
}

/** Claim due domains. `nextAttemptAt` is bumped as a short lease. */
export async function GET(req: Request): Promise<Response> {
  const denied = guard(req);
  if (denied) return denied;
  try {
    const items = await claimPartnerDomainWork();
    return Response.json({ ok: true, items });
  } catch {
    logger.error({ route: "partner-domains-worker", outcome: "claim_error" });
    return Response.json({ error: "internal" }, { status: 500 });
  }
}

/** Report per-domain results; unknown/mismatched ids are ignored. */
export async function POST(req: Request): Promise<Response> {
  const denied = guard(req);
  if (denied) return denied;
  let raw: unknown;
  try {
    raw = await req.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const parsed = resultsSchema.safeParse(raw);
  if (!parsed.success) return Response.json({ error: "bad_request" }, { status: 400 });
  try {
    const updated = await applyPartnerDomainResults(parsed.data.results);
    return Response.json({ ok: true, updated });
  } catch {
    logger.error({ route: "partner-domains-worker", outcome: "report_error" });
    return Response.json({ error: "internal" }, { status: 500 });
  }
}
