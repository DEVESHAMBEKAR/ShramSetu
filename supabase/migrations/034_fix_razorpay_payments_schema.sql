-- Migration 034: Clean idempotent repair for Razorpay + Escrow columns on public.payments
-- Fixes syntax issues from earlier 010 migration so amount_paise, escrow_status, razorpay_* columns,
-- constraints, and payment RPCs exist safely on remote Postgres.

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS amount_paise INTEGER,
  ADD COLUMN IF NOT EXISTS razorpay_order_id TEXT,
  ADD COLUMN IF NOT EXISTS razorpay_payment_id TEXT,
  ADD COLUMN IF NOT EXISTS razorpay_signature TEXT,
  ADD COLUMN IF NOT EXISTS escrow_status TEXT NOT NULL DEFAULT 'not_funded';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'payments_escrow_status_check'
  ) THEN
    ALTER TABLE public.payments
      ADD CONSTRAINT payments_escrow_status_check
      CHECK (escrow_status IN ('not_funded', 'held', 'release_pending', 'released', 'refund_pending', 'refunded'));
  END IF;
END $$;

ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS payments_status_check;
ALTER TABLE public.payments
  ADD CONSTRAINT payments_status_check
  CHECK (status IN ('PENDING', 'PAID', 'FAILED', 'REFUNDED', 'CANCELLED'));

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'payments_booking_id_unique'
  ) THEN
    ALTER TABLE public.payments
      ADD CONSTRAINT payments_booking_id_unique UNIQUE (booking_id);
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS payments_razorpay_order_id_unique
  ON public.payments (razorpay_order_id)
  WHERE razorpay_order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS payments_razorpay_payment_id_unique
  ON public.payments (razorpay_payment_id)
  WHERE razorpay_payment_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_payments_escrow_status ON public.payments (escrow_status);
CREATE INDEX IF NOT EXISTS idx_payments_customer_id ON public.payments (customer_id);
CREATE INDEX IF NOT EXISTS idx_payments_worker_id ON public.payments (worker_id);
CREATE INDEX IF NOT EXISTS idx_payments_status ON public.payments (status);

CREATE OR REPLACE FUNCTION public.create_payment_record(
  p_booking_id UUID, p_customer_id UUID, p_worker_id UUID,
  p_amount NUMERIC, p_amount_paise INTEGER, p_razorpay_order_id TEXT,
  p_payment_method TEXT DEFAULT 'razorpay'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_payment_id UUID;
BEGIN
  INSERT INTO public.payments (
    booking_id, customer_id, worker_id, amount, amount_paise,
    status, escrow_status, razorpay_order_id, transaction_reference, payment_method
  )
  VALUES (
    p_booking_id, p_customer_id, p_worker_id, p_amount, p_amount_paise,
    'PENDING', 'not_funded', p_razorpay_order_id, p_razorpay_order_id, p_payment_method
  )
  ON CONFLICT (booking_id) DO UPDATE
    SET razorpay_order_id = EXCLUDED.razorpay_order_id,
        transaction_reference = EXCLUDED.transaction_reference,
        updated_at = NOW()
  RETURNING id INTO v_payment_id;
  RETURN v_payment_id;
END;
$func$;

CREATE OR REPLACE FUNCTION public.record_payment_verification(
  p_booking_id UUID, p_razorpay_order_id TEXT,
  p_razorpay_payment_id TEXT, p_razorpay_signature TEXT, p_verified BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_payment RECORD;
BEGIN
  SELECT * INTO v_payment FROM public.payments
    WHERE booking_id = p_booking_id AND razorpay_order_id = p_razorpay_order_id
    FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Payment record not found');
  END IF;

  IF v_payment.status = 'PAID' AND v_payment.razorpay_payment_id = p_razorpay_payment_id THEN
    RETURN jsonb_build_object('success', true, 'idempotent', true);
  END IF;

  IF p_verified THEN
    UPDATE public.payments SET
      status = 'PAID', escrow_status = 'held',
      razorpay_payment_id = p_razorpay_payment_id,
      transaction_reference = p_razorpay_payment_id,
      razorpay_signature = p_razorpay_signature,
      updated_at = NOW()
    WHERE booking_id = p_booking_id;
  ELSE
    UPDATE public.payments SET status = 'FAILED', updated_at = NOW()
    WHERE booking_id = p_booking_id;
  END IF;

  RETURN jsonb_build_object('success', true, 'verified', p_verified);
END;
$func$;

CREATE OR REPLACE FUNCTION public.release_escrow_for_booking(p_booking_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_payment RECORD;
  v_booking RECORD;
BEGIN
  SELECT * INTO v_payment FROM public.payments
    WHERE booking_id = p_booking_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Payment not found');
  END IF;

  SELECT * INTO v_booking FROM public.bookings WHERE id = p_booking_id;
  IF LOWER(COALESCE(v_booking.status, '')) <> 'completed' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Booking not completed');
  END IF;

  IF v_payment.escrow_status <> 'held' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Escrow not in held state: ' || v_payment.escrow_status);
  END IF;

  UPDATE public.payments SET escrow_status = 'released', updated_at = NOW()
    WHERE booking_id = p_booking_id;

  UPDATE public.workers SET completed_jobs = COALESCE(completed_jobs, 0) + 1
    WHERE id = v_payment.worker_id;

  RETURN jsonb_build_object('success', true, 'released_amount', v_payment.amount);
END;
$func$;
