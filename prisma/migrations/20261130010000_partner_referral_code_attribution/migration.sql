-- Persist the exact referral code that pinned an inviter, so partner stats
-- can attribute registrations/orders to a specific named link or promo code.
ALTER TABLE "users" ADD COLUMN "referred_by_code" TEXT;

-- Cheap lookup for per-code grouping (the value is 3SET-XXXXXX, unique enough
-- for an index; NULL rows are pre-migration accounts).
CREATE INDEX "users_referred_by_code_idx" ON "users"("referred_by_code");
