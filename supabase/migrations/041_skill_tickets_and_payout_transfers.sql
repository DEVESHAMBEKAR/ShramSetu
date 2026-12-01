-- Migration 041: Trade Skill Change Tickets + Federation Payout Transfer ID & UTR Tracking
-- 1. Trade Skill Change Tickets table (requires supporting Skill Certificate + Admin verification)
CREATE TABLE IF NOT EXISTS public.worker_skill_tickets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worker_id UUID NOT NULL REFERENCES public.workers(id) ON DELETE CASCADE,
    federation_id UUID REFERENCES public.federations(id) ON DELETE SET NULL,
    current_trade TEXT,
    requested_trade TEXT NOT NULL,
    requested_skill TEXT NOT NULL,
    supporting_doc_path TEXT NOT NULL,
    supporting_doc_name TEXT NOT NULL,
    supporting_doc_mime TEXT,
    supporting_doc_size INTEGER,
    reason TEXT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
    admin_remarks TEXT,
    resolved_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX IF NOT EXISTS idx_worker_skill_tickets_worker ON public.worker_skill_tickets(worker_id);
CREATE INDEX IF NOT EXISTS idx_worker_skill_tickets_federation ON public.worker_skill_tickets(federation_id);
CREATE INDEX IF NOT EXISTS idx_worker_skill_tickets_status ON public.worker_skill_tickets(status);

ALTER TABLE public.worker_skill_tickets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view relevant skill tickets" ON public.worker_skill_tickets;
CREATE POLICY "Users can view relevant skill tickets"
    ON public.worker_skill_tickets
    FOR SELECT
    TO authenticated
    USING (
        worker_id = auth.uid()
        OR EXISTS (
            SELECT 1 FROM public.users WHERE id = auth.uid() AND role IN ('ADMIN', 'SUPER_ADMIN')
        )
    );

DROP POLICY IF EXISTS "Workers can create own skill tickets" ON public.worker_skill_tickets;
CREATE POLICY "Workers can create own skill tickets"
    ON public.worker_skill_tickets
    FOR INSERT
    TO authenticated
    WITH CHECK (
        worker_id = auth.uid()
    );

DROP POLICY IF EXISTS "Admins can update skill tickets" ON public.worker_skill_tickets;
CREATE POLICY "Admins can update skill tickets"
    ON public.worker_skill_tickets
    FOR UPDATE
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.users WHERE id = auth.uid() AND role IN ('ADMIN', 'SUPER_ADMIN')
        )
    );

-- 2. Federation Payout Transfer ID & UTR Number tracking on public.payments
ALTER TABLE public.payments
    ADD COLUMN IF NOT EXISTS transfer_id TEXT,
    ADD COLUMN IF NOT EXISTS utr_number TEXT,
    ADD COLUMN IF NOT EXISTS payout_status TEXT NOT NULL DEFAULT 'PENDING',
    ADD COLUMN IF NOT EXISTS payout_released_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS payout_released_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS federation_id UUID REFERENCES public.federations(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS payout_bank_snapshot JSONB;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'payments_payout_status_check'
    ) THEN
        ALTER TABLE public.payments
            ADD CONSTRAINT payments_payout_status_check
            CHECK (payout_status IN ('PENDING', 'RELEASED'));
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_transfer_id_unique
    ON public.payments (transfer_id)
    WHERE transfer_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_payments_federation_id ON public.payments (federation_id);
CREATE INDEX IF NOT EXISTS idx_payments_payout_status ON public.payments (payout_status);

-- Allow Admins / Super Admins to read and release payouts for allocated federations
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE tablename = 'payments' AND policyname = 'Admins can inspect and release federation payouts'
    ) THEN
        CREATE POLICY "Admins can inspect and release federation payouts"
            ON public.payments
            FOR ALL
            TO authenticated
            USING (
                EXISTS (
                    SELECT 1 FROM public.users WHERE id = auth.uid() AND role IN ('ADMIN', 'SUPER_ADMIN')
                )
            )
            WITH CHECK (
                EXISTS (
                    SELECT 1 FROM public.users WHERE id = auth.uid() AND role IN ('ADMIN', 'SUPER_ADMIN')
                )
            );
    END IF;
END $$;

-- 3. Secure RPC for releasing worker payout with Transfer ID & UTR number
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
    v_has_fed_access BOOLEAN := FALSE;
    v_clean_transfer TEXT;
    v_clean_utr TEXT;
BEGIN
    SELECT role INTO v_role FROM public.users WHERE id = v_admin_id;
    IF v_role NOT IN ('ADMIN', 'SUPER_ADMIN') THEN
        RETURN jsonb_build_object('success', false, 'error', 'Unauthorized: Only admins can release payouts');
    END IF;

    SELECT * INTO v_payment FROM public.payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Payment record not found');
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

    IF v_role = 'ADMIN' THEN
        SELECT EXISTS (
            SELECT 1 FROM public.federation_admins
             WHERE user_id = v_admin_id
               AND (federation_id = v_worker.eff_fed_id OR v_worker.eff_fed_id IS NULL)
        ) INTO v_has_fed_access;
        IF NOT v_has_fed_access AND EXISTS (SELECT 1 FROM public.federation_admins WHERE user_id = v_admin_id) THEN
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
