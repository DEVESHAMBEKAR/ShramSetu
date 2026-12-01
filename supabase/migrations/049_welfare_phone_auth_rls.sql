-- Migration 049: Allow Phone Auth / dual-identity registered workers to view & submit welfare benefits (e.g. Tool Upgrade Loan)
ALTER TABLE public.welfare_records ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Workers can view their own welfare records" ON public.welfare_records;
CREATE POLICY "Workers can view their own welfare records"
    ON public.welfare_records FOR SELECT
    TO authenticated
    USING (
        auth.uid() = worker_id
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR public.is_welfare_admin()
    );

DROP POLICY IF EXISTS "Workers can insert own welfare records" ON public.welfare_records;
CREATE POLICY "Workers can insert own welfare records"
    ON public.welfare_records FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = worker_id
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR public.is_welfare_admin()
    );

NOTIFY pgrst, 'reload schema';
