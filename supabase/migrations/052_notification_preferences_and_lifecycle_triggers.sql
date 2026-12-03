-- Migration 052: Notification Preferences & Multi-Channel Lifecycle Alert Logs
-- Supports per-user Email, Phone SMS/Message, Phone Push/Local Notification,
-- per-stage alert toggles, and worker background active-order overlay preferences.

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS notification_preferences JSONB NOT NULL DEFAULT '{
    "email_enabled": true,
    "phone_sms_enabled": true,
    "phone_push_enabled": true,
    "worker_overlay_enabled": true,
    "stages": {
      "account_created": true,
      "approval_stages": true,
      "order_placed": true,
      "worker_dispatch": true,
      "booking_stages": true,
      "payment_updates": true
    }
  }'::jsonb;

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS welcome_email_sent BOOLEAN NOT NULL DEFAULT false;

-- Allow storing custom JSON delivery audit/channel status for Email / SMS / Push
CREATE TABLE IF NOT EXISTS public.notification_delivery_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
  recipient_email TEXT,
  recipient_phone TEXT,
  event_type TEXT NOT NULL,
  stage_key TEXT NOT NULL,
  channel TEXT NOT NULL CHECK (channel IN ('EMAIL', 'SMS', 'PUSH', 'IN_APP')),
  status TEXT NOT NULL DEFAULT 'PENDING',
  provider TEXT,
  subject TEXT,
  message TEXT NOT NULL,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_notification_delivery_logs_recipient
  ON public.notification_delivery_logs(recipient_user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_notification_delivery_logs_stage
  ON public.notification_delivery_logs(stage_key, channel, created_at DESC);

ALTER TABLE public.notification_delivery_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own delivery logs" ON public.notification_delivery_logs;
CREATE POLICY "Users can view own delivery logs"
  ON public.notification_delivery_logs
  FOR SELECT
  USING (auth.uid() = recipient_user_id OR auth_user_role() = 'ADMIN');

DROP POLICY IF EXISTS "Authenticated users can insert delivery logs" ON public.notification_delivery_logs;
CREATE POLICY "Authenticated users can insert delivery logs"
  ON public.notification_delivery_logs
  FOR INSERT
  WITH CHECK (auth.role() = 'authenticated' OR auth.role() = 'service_role');

-- RPC: Read current user's notification preferences cleanly
CREATE OR REPLACE FUNCTION public.get_notification_preferences(p_user_id UUID DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_uid UUID;
  v_prefs JSONB;
BEGIN
  v_uid := COALESCE(p_user_id, auth.uid());
  IF v_uid IS NULL THEN
    RETURN '{
      "email_enabled": true,
      "phone_sms_enabled": true,
      "phone_push_enabled": true,
      "worker_overlay_enabled": true,
      "stages": {
        "account_created": true,
        "approval_stages": true,
        "order_placed": true,
        "worker_dispatch": true,
        "booking_stages": true,
        "payment_updates": true
      }
    }'::jsonb;
  END IF;

  SELECT notification_preferences INTO v_prefs
  FROM public.users
  WHERE id = v_uid;

  RETURN COALESCE(
    v_prefs,
    '{
      "email_enabled": true,
      "phone_sms_enabled": true,
      "phone_push_enabled": true,
      "worker_overlay_enabled": true,
      "stages": {
        "account_created": true,
        "approval_stages": true,
        "order_placed": true,
        "worker_dispatch": true,
        "booking_stages": true,
        "payment_updates": true
      }
    }'::jsonb
  );
END;
$func$;

-- RPC: Update notification preferences (works for Supabase Auth & phone-session callers)
CREATE OR REPLACE FUNCTION public.update_notification_preferences(
  p_preferences JSONB,
  p_user_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_uid UUID;
  v_updated JSONB;
BEGIN
  v_uid := COALESCE(auth.uid(), p_user_id);
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'User ID required');
  END IF;

  UPDATE public.users
  SET notification_preferences = COALESCE(p_preferences, notification_preferences),
      updated_at = NOW()
  WHERE id = v_uid
  RETURNING notification_preferences INTO v_updated;

  IF v_updated IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'User profile not found');
  END IF;

  RETURN jsonb_build_object('success', true, 'preferences', v_updated);
END;
$func$;

-- RPC: Atomically claim welcome_email_sent so account creation mail is sent once
CREATE OR REPLACE FUNCTION public.claim_welcome_email_dispatch(p_user_id UUID DEFAULT NULL)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_uid UUID;
  v_already_sent BOOLEAN;
BEGIN
  v_uid := COALESCE(p_user_id, auth.uid());
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  SELECT welcome_email_sent INTO v_already_sent
  FROM public.users
  WHERE id = v_uid;

  IF COALESCE(v_already_sent, false) = true THEN
    RETURN false;
  END IF;

  UPDATE public.users
  SET welcome_email_sent = true,
      updated_at = NOW()
  WHERE id = v_uid;

  RETURN true;
END;
$func$;

GRANT EXECUTE ON FUNCTION public.get_notification_preferences(UUID) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION public.update_notification_preferences(JSONB, UUID) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION public.claim_welcome_email_dispatch(UUID) TO authenticated, anon;

-- Ensure notifications realtime replication works smoothly
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
  END IF;
EXCEPTION WHEN OTHERS THEN
  NULL;
END;
$$;
