-- ============================================================================
-- Migration 039: Backfill Dual Verified Status for Existing Registered Users
-- Ensures accounts whose primary non-synthetic email and/or 10-digit mobile
-- were already confirmed/saved before migration 036 never get forced to
-- re-verify via Brevo OTP or Google on subsequent Worker/Customer logins.
-- ============================================================================

UPDATE public.users u
SET email_verified = TRUE
FROM auth.users a
WHERE (a.id = u.id OR LOWER(COALESCE(a.email, '')) = LOWER(COALESCE(u.email, '')))
  AND a.email_confirmed_at IS NOT NULL
  AND LOWER(COALESCE(u.email, '')) NOT LIKE '%@shramsetu.internal'
  AND TRIM(COALESCE(u.email, '')) <> '';

UPDATE public.users u
SET
  email_verified = TRUE,
  phone_verified = TRUE
WHERE LENGTH(REGEXP_REPLACE(COALESCE(u.phone, ''), '\D', '', 'g')) >= 10
  AND TRIM(COALESCE(u.email, '')) <> ''
  AND LOWER(u.email) NOT LIKE '%@shramsetu.internal'
  AND u.email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
  AND u.role IN ('WORKER', 'CUSTOMER');
