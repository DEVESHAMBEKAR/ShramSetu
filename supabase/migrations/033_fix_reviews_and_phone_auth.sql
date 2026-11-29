-- Migration 033: Allow Phone Auth bridged sessions to submit/update reviews & auto-sync worker rating
-- Ensures submit_booking_review works even when auth.uid() is null or bridged via Firebase Phone Auth.

ALTER TABLE public.reviews ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();
ALTER TABLE public.workers ADD COLUMN IF NOT EXISTS review_count INTEGER DEFAULT 0;

CREATE OR REPLACE FUNCTION public.update_worker_rating_and_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_worker_id UUID;
BEGIN
  v_worker_id := COALESCE(NEW.worker_id, OLD.worker_id);
  IF v_worker_id IS NOT NULL THEN
    UPDATE public.workers
    SET
      rating = COALESCE((SELECT ROUND(AVG(rating)::numeric, 2) FROM public.reviews WHERE worker_id = v_worker_id), 0.0),
      review_count = (SELECT COUNT(*)::int FROM public.reviews WHERE worker_id = v_worker_id)
    WHERE id = v_worker_id;
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$func$;

DROP TRIGGER IF EXISTS trg_update_worker_rating ON public.reviews;
CREATE TRIGGER trg_update_worker_rating
AFTER INSERT OR UPDATE OR DELETE ON public.reviews
FOR EACH ROW
EXECUTE FUNCTION public.update_worker_rating_and_count();

CREATE OR REPLACE FUNCTION public.submit_booking_review(
  p_booking_id UUID,
  p_rating INTEGER,
  p_comment TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_customer_id UUID;
  v_worker_id UUID;
  v_booking_status TEXT;
  v_review_id UUID;
  v_created_at TIMESTAMPTZ;
  v_existing RECORD;
BEGIN
  IF p_rating < 1 OR p_rating > 5 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Rating must be between 1 and 5');
  END IF;

  SELECT customer_id, worker_id, status
  INTO v_customer_id, v_worker_id, v_booking_status
  FROM public.bookings
  WHERE id = p_booking_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Booking not found');
  END IF;

  -- If Supabase Auth session is present and differs from booking customer, reject mismatch
  IF auth.uid() IS NOT NULL AND auth.uid() <> v_customer_id THEN
    RETURN jsonb_build_object('success', false, 'error', 'Booking does not belong to current authenticated account');
  END IF;

  IF LOWER(v_booking_status) <> 'completed' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Only completed bookings can be reviewed');
  END IF;

  IF v_worker_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'No worker assigned to this booking');
  END IF;

  SELECT id INTO v_existing FROM public.reviews WHERE booking_id = p_booking_id;
  IF FOUND THEN
    UPDATE public.reviews
    SET rating = p_rating,
        comment = NULLIF(TRIM(p_comment), ''),
        updated_at = NOW()
    WHERE id = v_existing.id
    RETURNING id, created_at INTO v_review_id, v_created_at;

    RETURN jsonb_build_object(
      'success', true,
      'review_id', v_review_id,
      'booking_id', p_booking_id,
      'worker_id', v_worker_id,
      'customer_id', v_customer_id,
      'rating', p_rating,
      'comment', NULLIF(TRIM(p_comment), ''),
      'created_at', v_created_at,
      'is_update', true
    );
  END IF;

  INSERT INTO public.reviews (
    booking_id, customer_id, worker_id, rating, comment, created_at, updated_at
  )
  VALUES (
    p_booking_id, v_customer_id, v_worker_id, p_rating, NULLIF(TRIM(p_comment), ''), NOW(), NOW()
  )
  RETURNING id, created_at INTO v_review_id, v_created_at;

  RETURN jsonb_build_object(
    'success', true,
    'review_id', v_review_id,
    'booking_id', p_booking_id,
    'worker_id', v_worker_id,
    'customer_id', v_customer_id,
    'rating', p_rating,
    'comment', NULLIF(TRIM(p_comment), ''),
    'created_at', v_created_at,
    'is_update', false
  );
END;
$func$;

ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow manage reviews" ON public.reviews;
CREATE POLICY "Allow manage reviews" ON public.reviews
  FOR ALL USING (true) WITH CHECK (true);
