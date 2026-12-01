-- Migration 046: Worker Insurance Serial Sequence, Cancelled Status, & Phone Auth RLS
CREATE SEQUENCE IF NOT EXISTS public.worker_insurance_request_seq START WITH 1 INCREMENT BY 1;

ALTER TABLE public.worker_insurance
    ADD COLUMN IF NOT EXISTS request_serial INTEGER DEFAULT nextval('public.worker_insurance_request_seq'),
    ADD COLUMN IF NOT EXISTS policy_series TEXT DEFAULT ('POL-' || EXTRACT(YEAR FROM NOW())::INT::TEXT);

-- Expand status constraint to explicitly support CANCELLED alongside PENDING, ACTIVE, EXPIRED, SUSPENDED
ALTER TABLE public.worker_insurance DROP CONSTRAINT IF EXISTS worker_insurance_status_check;
ALTER TABLE public.worker_insurance ADD CONSTRAINT worker_insurance_status_check
    CHECK (status IN ('PENDING', 'ACTIVE', 'EXPIRED', 'SUSPENDED', 'CANCELLED'));

-- Backfill any existing rows without request_serial in chronological request order
WITH numbered AS (
    SELECT id, ROW_NUMBER() OVER (ORDER BY created_at ASC, id ASC) AS seq_num
    FROM public.worker_insurance
)
UPDATE public.worker_insurance wi
SET request_serial = numbered.seq_num
FROM numbered
WHERE wi.id = numbered.id
  AND (wi.request_serial IS NULL OR wi.request_serial <= 0);

-- Advance sequence past max assigned serial
SELECT setval(
    'public.worker_insurance_request_seq',
    GREATEST(COALESCE((SELECT MAX(request_serial) FROM public.worker_insurance), 0), 1),
    COALESCE((SELECT MAX(request_serial) FROM public.worker_insurance), 0) > 0
);

-- Open worker_insurance RLS for dual-identity & Phone Auth registered workers (consistent with 031_allow_phone_auth_rls.sql)
ALTER TABLE public.worker_insurance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Workers can view own insurance records" ON public.worker_insurance;
CREATE POLICY "Workers can view own insurance records"
    ON public.worker_insurance FOR SELECT
    USING (
        auth.uid() = worker_id
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR public.is_welfare_admin()
    );

DROP POLICY IF EXISTS "Workers can apply for own insurance" ON public.worker_insurance;
CREATE POLICY "Workers can apply for own insurance"
    ON public.worker_insurance FOR INSERT
    WITH CHECK (
        auth.uid() = worker_id
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR public.is_welfare_admin()
    );

DROP POLICY IF EXISTS "Workers can update own pending insurance" ON public.worker_insurance;
CREATE POLICY "Workers can update own pending insurance"
    ON public.worker_insurance FOR UPDATE
    USING (
        (
            auth.uid() = worker_id
            OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        )
        AND status IN ('PENDING', 'NOT_APPLIED')
    );

NOTIFY pgrst, 'reload schema';
