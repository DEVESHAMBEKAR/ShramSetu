-- Migration 045: Fix Welfare & Benefits schema and RLS for Federation Admins / Super Admins
CREATE OR REPLACE FUNCTION public.is_welfare_admin()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR EXISTS (
      SELECT 1 FROM public.admin_federation_scope s
      WHERE s.user_id = auth.uid() AND s.is_active = true
    );
$$;

-- 1. Ensure public.welfare_records schema & RLS
ALTER TABLE public.welfare_records
    ADD COLUMN IF NOT EXISTS federation_id UUID REFERENCES public.federations(id) ON UPDATE CASCADE ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS admin_remarks TEXT,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_welfare_records_worker_id ON public.welfare_records(worker_id);
CREATE INDEX IF NOT EXISTS idx_welfare_records_federation_id ON public.welfare_records(federation_id);

UPDATE public.welfare_records wr
SET federation_id = w.federation_ref_id
FROM public.workers w
WHERE wr.worker_id = w.id
  AND wr.federation_id IS NULL
  AND w.federation_ref_id IS NOT NULL;

ALTER TABLE public.welfare_records ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Workers can view their own welfare records" ON public.welfare_records;
CREATE POLICY "Workers can view their own welfare records"
    ON public.welfare_records FOR SELECT
    USING (auth.uid() = worker_id);

DROP POLICY IF EXISTS "Workers can insert own welfare records" ON public.welfare_records;
CREATE POLICY "Workers can insert own welfare records"
    ON public.welfare_records FOR INSERT
    WITH CHECK (auth.uid() = worker_id OR public.is_welfare_admin());

DROP POLICY IF EXISTS "Admins can manage welfare records" ON public.welfare_records;
CREATE POLICY "Admins can manage welfare records"
    ON public.welfare_records FOR ALL
    TO authenticated
    USING (public.is_welfare_admin())
    WITH CHECK (public.is_welfare_admin());

-- 2. Ensure public.worker_insurance exists & has admin/worker RLS
CREATE TABLE IF NOT EXISTS public.worker_insurance (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worker_id UUID NOT NULL REFERENCES public.workers(id) ON DELETE CASCADE,
    provider_name TEXT NOT NULL DEFAULT 'National Insurance Co. / Union Group Policy',
    policy_number TEXT NOT NULL,
    coverage_type TEXT NOT NULL DEFAULT 'Accidental & Medical Health Cover',
    coverage_amount NUMERIC(10,2) NOT NULL DEFAULT 500000.00,
    start_date DATE NOT NULL DEFAULT CURRENT_DATE,
    expiry_date DATE NOT NULL DEFAULT (CURRENT_DATE + INTERVAL '1 year')::date,
    status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACTIVE', 'EXPIRED', 'SUSPENDED')),
    verification_status TEXT NOT NULL DEFAULT 'PENDING' CHECK (verification_status IN ('PENDING', 'VERIFIED', 'REJECTED')),
    admin_remarks TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
    CONSTRAINT worker_insurance_worker_id_unique UNIQUE (worker_id)
);

CREATE INDEX IF NOT EXISTS idx_worker_insurance_worker_id ON public.worker_insurance(worker_id);

ALTER TABLE public.worker_insurance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Workers can view own insurance records" ON public.worker_insurance;
CREATE POLICY "Workers can view own insurance records"
    ON public.worker_insurance FOR SELECT
    USING (auth.uid() = worker_id);

DROP POLICY IF EXISTS "Workers can apply for own insurance" ON public.worker_insurance;
CREATE POLICY "Workers can apply for own insurance"
    ON public.worker_insurance FOR INSERT
    WITH CHECK (auth.uid() = worker_id OR public.is_welfare_admin());

DROP POLICY IF EXISTS "Workers can update own pending insurance" ON public.worker_insurance;
CREATE POLICY "Workers can update own pending insurance"
    ON public.worker_insurance FOR UPDATE
    USING (auth.uid() = worker_id AND status = 'PENDING');

DROP POLICY IF EXISTS "Admins can manage worker insurance records" ON public.worker_insurance;
CREATE POLICY "Admins can manage worker insurance records"
    ON public.worker_insurance FOR ALL
    TO authenticated
    USING (public.is_welfare_admin())
    WITH CHECK (public.is_welfare_admin());

NOTIFY pgrst, 'reload schema';
