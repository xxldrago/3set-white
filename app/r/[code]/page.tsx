// /r/[code] — partner proxy-domain landing. The host nginx vhost for a
// partner domain 301s here; this route does what /sub/[name] does for
// `<name>.3set.online`: counts the click, pins the referrer for an already
// signed-in visitor, then forwards to /signup?ref=CODE so registration can
// pin attribution for anonymous visitors (first-wins).
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { clientIp } from "@/lib/client-ip";
import { REFERRAL_CODE_RE, pinReferrer, resolveReferralCode } from "@/lib/referrals";
import { recordClick } from "@/lib/referral-stats";
import { requireSession, SessionError } from "@/lib/session";

export const dynamic = "force-dynamic";

export default async function PartnerDomainRedirect({
  params,
}: {
  params: Promise<{ code: string }>;
}) {
  const { code } = await params;
  const upper = code.trim().toUpperCase();
  if (!REFERRAL_CODE_RE.test(upper)) redirect("/");
  const resolved = await resolveReferralCode(upper).catch(() => null);
  if (!resolved) redirect("/");

  const headerList = await headers();
  const probe = new Request("http://localhost/", { headers: headerList });
  void recordClick(resolved.targetUserId, upper, clientIp(probe), "partner_domain").catch(
    () => undefined,
  );

  try {
    const { userId } = await requireSession();
    if (userId !== resolved.targetUserId) {
      await pinReferrer(userId, upper).catch(() => null);
    }
  } catch (err) {
    if (!(err instanceof SessionError)) throw err;
  }
  redirect(`/signup?ref=${upper}`);
}
