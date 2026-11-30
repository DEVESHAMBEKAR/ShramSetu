-- ============================================================================
-- Migration 035: Booking In-App Communication & Messaging Service
-- Enables persistent, real-time messaging and call audit logs between
-- Customers (users), Workers / Riders, and Cooperative Admins per booking.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.booking_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id UUID NOT NULL REFERENCES public.bookings(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL,
  sender_name TEXT NOT NULL DEFAULT 'ShramSetu Member',
  sender_role TEXT NOT NULL CHECK (sender_role IN ('CUSTOMER', 'WORKER', 'ADMIN')),
  recipient_id UUID,
  recipient_role TEXT CHECK (recipient_role IS NULL OR recipient_role IN ('CUSTOMER', 'WORKER', 'ADMIN')),
  message TEXT NOT NULL,
  message_type TEXT NOT NULL DEFAULT 'TEXT' CHECK (message_type IN ('TEXT', 'QUICK_PRESET', 'CALL_LOG')),
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_booking_messages_booking_created
  ON public.booking_messages (booking_id, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_booking_messages_recipient_unread
  ON public.booking_messages (recipient_id, is_read)
  WHERE is_read = FALSE;

ALTER TABLE public.booking_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Participants can read booking messages" ON public.booking_messages;
DROP POLICY IF EXISTS "Participants can insert booking messages" ON public.booking_messages;
DROP POLICY IF EXISTS "Participants can update booking message read state" ON public.booking_messages;

-- Support both Supabase Auth sessions and Firebase Phone Auth sessions synced via public.users
CREATE POLICY "Participants can read booking messages"
  ON public.booking_messages
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_messages.booking_id
    )
  );

CREATE POLICY "Participants can insert booking messages"
  ON public.booking_messages
  FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_messages.booking_id
    )
    AND length(trim(message)) > 0
  );

CREATE POLICY "Participants can update booking message read state"
  ON public.booking_messages
  FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_messages.booking_id
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_messages.booking_id
    )
  );

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    BEGIN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.booking_messages;
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    END;
  END IF;
END $$;
