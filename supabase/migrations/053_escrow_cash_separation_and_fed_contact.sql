-- 053_escrow_cash_separation_and_fed_contact.sql
-- 1. Prevent automatic or Cash escrow releases (Gateway payments only, manually released by Admin)
-- 2. Expose privacy-safe RPC returning ONLY assigned federation admin contact phone (no personal names)

CREATE OR REPLACE FUNCTION public.release_escrow_for_booking(p_booking_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_payment RECORD;
  v_booking RECORD;
BEGIN
  SELECT role INTO v_role FROM public.users WHERE id = v_caller_id;
  IF COALESCE(v_role, '') NOT IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Escrow can only be released manually by Federation Admin on weekly settlement.');
  END IF;

  SELECT * INTO v_payment FROM public.payments
    WHERE booking_id = p_booking_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Payment not found');
  END IF;

  SELECT * INTO v_booking FROM public.bookings WHERE id = p_booking_id;
  IF UPPER(COALESCE(v_payment.payment_method, v_booking.payment_method, '')) LIKE '%CASH%' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Cash orders settle on site and never release escrow payout.');
  END IF;

  IF LOWER(COALESCE(v_booking.status, '')) <> 'completed' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Booking not completed');
  END IF;

  IF v_payment.escrow_status <> 'held' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Escrow not in held state: ' || v_payment.escrow_status);
  END IF;

  UPDATE public.payments
     SET escrow_status = 'released',
         payout_status = 'RELEASED',
         payout_released_at = COALESCE(payout_released_at, NOW()),
         payout_released_by = v_caller_id,
         updated_at = NOW()
   WHERE booking_id = p_booking_id;

  RETURN jsonb_build_object('success', true, 'released_amount', v_payment.amount);
END;
$func$;

CREATE OR REPLACE FUNCTION public.release_worker_payout_with_utr(
    p_payment_id UUID,
    p_transfer_id TEXT,
    p_utr_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
    v_admin_id UUID := auth.uid();
    v_role TEXT;
    v_payment RECORD;
    v_worker RECORD;
    v_booking_method TEXT;
    v_has_fed_access BOOLEAN := FALSE;
    v_clean_transfer TEXT;
    v_clean_utr TEXT;
BEGIN
    SELECT role INTO v_role FROM public.users WHERE id = v_admin_id;
    IF v_role NOT IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN') THEN
        RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Only admins can release payouts');
    END IF;

    SELECT * INTO v_payment FROM public.payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Payment record not found');
    END IF;

    SELECT payment_method INTO v_booking_method FROM public.bookings WHERE id = v_payment.booking_id;
    IF UPPER(COALESCE(v_payment.payment_method, v_booking_method, '')) LIKE '%CASH%' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Cash-on-Service orders do not trigger gateway escrow payouts');
    END IF;

    SELECT id, bank_verified, bank_account_holder, bank_account_number, ifsc_code, bank_name, upi_id,
           COALESCE(federation_ref_id, federation_id) AS eff_fed_id
      INTO v_worker
      FROM public.workers
     WHERE id = v_payment.worker_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Worker record not found for payment');
    END IF;

    IF v_worker.bank_verified IS DISTINCT FROM TRUE THEN
        RETURN jsonb_build_object('success', false, 'error', 'Worker bank account & passbook must be verified before releasing payout');
    END IF;

    IF v_role IN ('ADMIN', 'FEDERATION_ADMIN') THEN
        SELECT EXISTS (
            SELECT 1 FROM public.admin_federation_scope
             WHERE user_id = v_admin_id
               AND is_active = TRUE
               AND (federation_id = v_worker.eff_fed_id OR v_worker.eff_fed_id IS NULL)
        ) INTO v_has_fed_access;
        IF NOT v_has_fed_access THEN
            SELECT EXISTS (
                SELECT 1 FROM public.federation_admins
                 WHERE user_id = v_admin_id
                   AND (federation_id = v_worker.eff_fed_id OR v_worker.eff_fed_id IS NULL)
            ) INTO v_has_fed_access;
        END IF;
        IF NOT v_has_fed_access AND (
            EXISTS (SELECT 1 FROM public.admin_federation_scope WHERE user_id = v_admin_id AND is_active = TRUE)
            OR EXISTS (SELECT 1 FROM public.federation_admins WHERE user_id = v_admin_id)
        ) THEN
            RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Payment worker belongs to a different federation');
        END IF;
    END IF;

    v_clean_transfer := NULLIF(TRIM(COALESCE(p_transfer_id, '')), '');
    IF v_clean_transfer IS NULL THEN
        v_clean_transfer := 'TRF-' || TO_CHAR(NOW(), 'YYYY') || '-' || UPPER(SUBSTRING(REPLACE(p_payment_id::TEXT, '-', ''), 1, 8));
    END IF;

    v_clean_utr := UPPER(TRIM(COALESCE(p_utr_number, '')));
    IF LENGTH(v_clean_utr) < 6 THEN
        RETURN jsonb_build_object('success', false, 'error', 'Valid UTR / transaction reference is required');
    END IF;

    UPDATE public.payments
       SET transfer_id = COALESCE(transfer_id, v_clean_transfer),
           utr_number = v_clean_utr,
           payout_status = 'RELEASED',
           escrow_status = 'released',
           payout_released_at = COALESCE(payout_released_at, NOW()),
           payout_released_by = v_admin_id,
           federation_id = COALESCE(federation_id, v_worker.eff_fed_id),
           payout_bank_snapshot = jsonb_build_object(
               'account_holder', v_worker.bank_account_holder,
               'bank_name', v_worker.bank_name,
               'ifsc_code', v_worker.ifsc_code,
               'upi_id', v_worker.upi_id
           ),
           updated_at = NOW()
     WHERE id = p_payment_id;

    RETURN jsonb_build_object(
        'success', true,
        'payment_id', p_payment_id,
        'transfer_id', v_clean_transfer,
        'utr_number', v_clean_utr
    );
END;
$func$;

-- Returns ONLY the phone number (never admin/person name) for the worker's assigned federation
CREATE OR REPLACE FUNCTION public.get_assigned_federation_contact_phone(
    p_worker_id UUID DEFAULT NULL,
    p_federation_id UUID DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
    v_fed_id UUID := p_federation_id;
    v_phone TEXT;
BEGIN
    IF v_fed_id IS NULL AND p_worker_id IS NOT NULL THEN
        SELECT COALESCE(federation_ref_id, federation_id)
          INTO v_fed_id
          FROM public.workers
         WHERE id = p_worker_id;
    END IF;

    IF v_fed_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT NULLIF(TRIM(u.phone), '')
      INTO v_phone
      FROM public.admin_federation_scope s
      JOIN public.users u ON u.id = s.user_id
     WHERE s.federation_id = v_fed_id
       AND s.is_active = TRUE
       AND NULLIF(TRIM(u.phone), '') IS NOT NULL
     ORDER BY s.created_at ASC
     LIMIT 1;

    IF v_phone IS NULL THEN
        SELECT NULLIF(TRIM(u.phone), '')
          INTO v_phone
          FROM public.federation_admins fa
          JOIN public.users u ON u.id = fa.user_id
         WHERE fa.federation_id = v_fed_id
           AND NULLIF(TRIM(u.phone), '') IS NOT NULL
         LIMIT 1;
    END IF;

    IF v_phone IS NULL THEN
        SELECT NULLIF(TRIM(contact_phone), '')
          INTO v_phone
          FROM public.federations
         WHERE id = v_fed_id;
    END IF;

    RETURN v_phone;
END;
$func$;

GRANT EXECUTE ON FUNCTION public.get_assigned_federation_contact_phone(UUID, UUID) TO authenticated;
