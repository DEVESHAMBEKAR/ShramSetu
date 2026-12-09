-- ============================================================================
-- Migration 055: WhatsApp-Style In-App Internet Voice Calls (Connected Worker Only)
-- 1. Stores WebRTC call signaling state (offer, answer, ICE candidates, duration)
-- 2. Enforces STRICT "connected worker only" database guard before call creation:
--    booking must have an assigned worker AND be in an active connected state
--    (accepted, onTheWay, arrived, inProgress).
-- 3. Enables Supabase Realtime replication for instant incoming call ringing.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.booking_voice_calls (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id UUID NOT NULL REFERENCES public.bookings(id) ON DELETE CASCADE,
  caller_id UUID NOT NULL,
  caller_role TEXT NOT NULL CHECK (caller_role IN ('CUSTOMER', 'WORKER')),
  caller_name TEXT NOT NULL DEFAULT 'ShramSetu Member',
  callee_id UUID NOT NULL,
  callee_role TEXT NOT NULL CHECK (callee_role IN ('CUSTOMER', 'WORKER')),
  callee_name TEXT NOT NULL DEFAULT 'ShramSetu Member',
  status TEXT NOT NULL DEFAULT 'ringing'
    CHECK (status IN ('ringing', 'connected', 'ended', 'declined', 'missed', 'busy', 'failed')),
  sdp_offer JSONB,
  sdp_answer JSONB,
  caller_ice_candidates JSONB NOT NULL DEFAULT '[]'::jsonb,
  callee_ice_candidates JSONB NOT NULL DEFAULT '[]'::jsonb,
  end_reason TEXT,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  connected_at TIMESTAMPTZ,
  ended_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_booking_voice_calls_booking_started
  ON public.booking_voice_calls (booking_id, started_at DESC);

CREATE INDEX IF NOT EXISTS idx_booking_voice_calls_callee_active
  ON public.booking_voice_calls (callee_id, status)
  WHERE status IN ('ringing', 'connected');

CREATE INDEX IF NOT EXISTS idx_booking_voice_calls_caller_active
  ON public.booking_voice_calls (caller_id, status)
  WHERE status IN ('ringing', 'connected');

CREATE OR REPLACE FUNCTION public.enforce_connected_booking_voice_call()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_booking RECORD;
  v_worker_user_id UUID;
BEGIN
  IF NEW.caller_role = NEW.callee_role THEN
    RAISE EXCEPTION 'Voice calls are only permitted between a Customer and their connected Worker';
  END IF;

  SELECT id, customer_id, worker_id, status
    INTO v_booking
    FROM public.bookings
   WHERE id = NEW.booking_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Booking not found for in-app voice call';
  END IF;

  IF v_booking.worker_id IS NULL THEN
    RAISE EXCEPTION 'Cannot initiate voice call: no worker is assigned to this booking yet';
  END IF;

  IF LOWER(COALESCE(v_booking.status, '')) NOT IN (
    'accepted', 'ontheway', 'on_the_way', 'arrived', 'inprogress', 'in_progress'
  ) THEN
    RAISE EXCEPTION 'In-app internet calls are only allowed on active connected bookings (current status: %)', COALESCE(v_booking.status, 'unknown');
  END IF;

  SELECT user_id INTO v_worker_user_id FROM public.workers WHERE id = v_booking.worker_id;

  IF NEW.caller_role = 'CUSTOMER' THEN
    IF v_booking.customer_id IS NOT NULL AND NEW.caller_id <> v_booking.customer_id THEN
      RAISE EXCEPTION 'Caller does not match the customer for this booking';
    END IF;
    IF NEW.callee_id <> v_booking.worker_id AND (v_worker_user_id IS NULL OR NEW.callee_id <> v_worker_user_id) THEN
      RAISE EXCEPTION 'Callee does not match the assigned worker for this booking';
    END IF;
  ELSE
    IF NEW.caller_id <> v_booking.worker_id AND (v_worker_user_id IS NULL OR NEW.caller_id <> v_worker_user_id) THEN
      RAISE EXCEPTION 'Caller does not match the assigned worker for this booking';
    END IF;
    IF v_booking.customer_id IS NOT NULL AND NEW.callee_id <> v_booking.customer_id THEN
      RAISE EXCEPTION 'Callee does not match the customer for this booking';
    END IF;
  END IF;

  NEW.updated_at := NOW();
  RETURN NEW;
END;
$func$;

DROP TRIGGER IF EXISTS trg_enforce_connected_booking_voice_call ON public.booking_voice_calls;
CREATE TRIGGER trg_enforce_connected_booking_voice_call
  BEFORE INSERT ON public.booking_voice_calls
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_connected_booking_voice_call();

CREATE OR REPLACE FUNCTION public.append_voice_call_ice_candidate(
  p_call_id UUID,
  p_side TEXT,
  p_candidate JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
BEGIN
  IF LOWER(COALESCE(p_side, '')) = 'caller' THEN
    UPDATE public.booking_voice_calls
       SET caller_ice_candidates = COALESCE(caller_ice_candidates, '[]'::jsonb) || jsonb_build_array(p_candidate),
           updated_at = NOW()
     WHERE id = p_call_id;
  ELSE
    UPDATE public.booking_voice_calls
       SET callee_ice_candidates = COALESCE(callee_ice_candidates, '[]'::jsonb) || jsonb_build_array(p_candidate),
           updated_at = NOW()
     WHERE id = p_call_id;
  END IF;
END;
$func$;

GRANT EXECUTE ON FUNCTION public.append_voice_call_ice_candidate(UUID, TEXT, JSONB) TO authenticated, anon;

ALTER TABLE public.booking_voice_calls ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Connected booking participants can read voice calls" ON public.booking_voice_calls;
DROP POLICY IF EXISTS "Connected booking participants can create voice calls" ON public.booking_voice_calls;
DROP POLICY IF EXISTS "Connected booking participants can update voice calls" ON public.booking_voice_calls;

CREATE POLICY "Connected booking participants can read voice calls"
  ON public.booking_voice_calls
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_voice_calls.booking_id
        AND b.worker_id IS NOT NULL
    )
  );

CREATE POLICY "Connected booking participants can create voice calls"
  ON public.booking_voice_calls
  FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_voice_calls.booking_id
        AND b.worker_id IS NOT NULL
        AND LOWER(COALESCE(b.status, '')) IN ('accepted', 'ontheway', 'on_the_way', 'arrived', 'inprogress', 'in_progress')
    )
  );

CREATE POLICY "Connected booking participants can update voice calls"
  ON public.booking_voice_calls
  FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_voice_calls.booking_id
        AND b.worker_id IS NOT NULL
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_voice_calls.booking_id
        AND b.worker_id IS NOT NULL
    )
  );

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    BEGIN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.booking_voice_calls;
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    END;
  END IF;
END $$;
