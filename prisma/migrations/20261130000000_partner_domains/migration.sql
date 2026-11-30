-- Partner proxy domains: partner-owned hosts pointed at this server, with an
-- HTTP-01 cert issued by the host worker and a vhost 301 → /r/<referral code>.
CREATE TABLE "partner_domains" (
    "id" TEXT NOT NULL,
    "owner_id" INTEGER NOT NULL,
    "domain" TEXT NOT NULL,
    "code" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'pending',
    "last_error" TEXT,
    "next_attempt_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "active_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "partner_domains_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "partner_domains_domain_key" ON "partner_domains"("domain");
CREATE INDEX "partner_domains_owner_id_created_at_idx" ON "partner_domains"("owner_id", "created_at");
CREATE INDEX "partner_domains_status_next_attempt_at_idx" ON "partner_domains"("status", "next_attempt_at");

ALTER TABLE "partner_domains" ADD CONSTRAINT "partner_domains_owner_id_fkey"
    FOREIGN KEY ("owner_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
