-- ============================================================================
-- Migration 037: Dedicated Email OTP Verifications Table
-- Replaces Supabase Auth's strict 2-emails/hour shared mailer cap with an
-- isolated per-email OTP store accessed strictly by Edge Functions.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.email_otp_verifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL,
  user_id TEXT,
  code_hash TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  consumed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_email_otp_lookup
  ON public.email_otp_verifications (LOWER(email), created_at DESC);

ALTER TABLE public.email_otp_verifications ENABLE ROW LEVEL SECURITY;

-- Service-role-only access (Edge Functions use SUPABASE_SERVICE_ROLE_KEY).
-- Explicitly drop any stray client policies so OTP hashes stay confidential.
DROP POLICY IF EXISTS "No direct client access to email_otp_verifications"
  ON public.email_otp_verifications;
CREATE POLICY "No direct client access to email_otp_verifications"
  ON public.email_otp_verifications
  FOR ALL
  USING (false)
  WITH CHECK (false);
