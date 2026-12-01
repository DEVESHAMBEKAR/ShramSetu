-- Migration 048: Worker Bank Account Verification Requests + Bidirectional Sync + Backfill
-- Ensures every worker bank account submission/update raises an explicit inspection request
-- visible to both Federation Admin (scoped) and Super Admin (global), and backfills
-- existing workers with bank details so nothing appears missing in Admin inspection.

CREATE TABLE IF NOT EXISTS public.worker_bank_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worker_id UUID NOT NULL REFERENCES public.workers(id) ON DELETE CASCADE,
    federation_id UUID REFERENCES public.federations(id) ON DELETE SET NULL,
    worker_name TEXT,
    worker_phone TEXT,
    bank_account_holder TEXT NOT NULL,
    bank_account_number TEXT NOT NULL,
    ifsc_code TEXT NOT NULL,
    bank_name TEXT NOT NULL,
    branch_name TEXT,
    upi_id TEXT,
    passbook_doc_path TEXT,
    passbook_doc_name TEXT,
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING'
        CHECK (status IN ('PENDING', 'APPROVED', 'RESUBMIT', 'FLAGGED', 'REJECTED')),
    admin_remarks TEXT,
    resolved_by UUID REFERENCES public.users(id) ON DELETE SET NULL,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX IF NOT EXISTS idx_worker_bank_requests_worker
    ON public.worker_bank_requests(worker_id);
CREATE INDEX IF NOT EXISTS idx_worker_bank_requests_federation
    ON public.worker_bank_requests(federation_id);
CREATE INDEX IF NOT EXISTS idx_worker_bank_requests_status
    ON public.worker_bank_requests(status);

ALTER TABLE public.worker_bank_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users and admins can view bank requests" ON public.worker_bank_requests;
CREATE POLICY "Users and admins can view bank requests"
    ON public.worker_bank_requests
    FOR SELECT
    TO authenticated
    USING (
        worker_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR EXISTS (SELECT 1 FROM public.users u WHERE u.id = auth.uid() AND u.role IN ('ADMIN', 'SUPER_ADMIN'))
    );

DROP POLICY IF EXISTS "Workers and admins can create bank requests" ON public.worker_bank_requests;
CREATE POLICY "Workers and admins can create bank requests"
    ON public.worker_bank_requests
    FOR INSERT
    TO authenticated
    WITH CHECK (
        worker_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR EXISTS (SELECT 1 FROM public.users u WHERE u.id = auth.uid() AND u.role IN ('ADMIN', 'SUPER_ADMIN'))
    );

DROP POLICY IF EXISTS "Admins and owners can update bank requests" ON public.worker_bank_requests;
CREATE POLICY "Admins and owners can update bank requests"
    ON public.worker_bank_requests
    FOR UPDATE
    TO authenticated
    USING (
        worker_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.workers w WHERE w.id = worker_id)
        OR EXISTS (SELECT 1 FROM public.users u WHERE u.id = auth.uid() AND u.role IN ('ADMIN', 'SUPER_ADMIN'))
    );

-- Backfill existing workers who already saved bank account details so Federation Admin & Super Admin
-- immediately see their pending/verified bank account inspection requests.
INSERT INTO public.worker_bank_requests (
    worker_id,
    federation_id,
    worker_name,
    worker_phone,
    bank_account_holder,
    bank_account_number,
    ifsc_code,
    bank_name,
    branch_name,
    upi_id,
    passbook_doc_path,
    passbook_doc_name,
    status,
    admin_remarks,
    resolved_at,
    created_at,
    updated_at
)
SELECT
    w.id AS worker_id,
    COALESCE(
        w.federation_ref_id,
        CASE
            WHEN w.federation_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                THEN w.federation_id::uuid
            ELSE NULL
        END
    ) AS federation_id,
    u.full_name AS worker_name,
    u.phone AS worker_phone,
    w.bank_account_holder,
    w.bank_account_number,
    w.ifsc_code,
    w.bank_name,
    w.branch_name,
    w.upi_id,
    doc.storage_path AS passbook_doc_path,
    doc.file_name AS passbook_doc_name,
    CASE
        WHEN w.bank_verified = TRUE THEN 'APPROVED'
        WHEN UPPER(COALESCE(w.bank_verification_status, '')) IN ('APPROVED', 'RESUBMIT', 'FLAGGED', 'REJECTED')
            THEN UPPER(w.bank_verification_status)
        ELSE 'PENDING'
    END AS status,
    w.bank_verification_remarks AS admin_remarks,
    CASE WHEN w.bank_verified = TRUE THEN COALESCE(w.updated_at, NOW()) ELSE NULL END AS resolved_at,
    COALESCE(w.updated_at, w.created_at, NOW()) AS created_at,
    COALESCE(w.updated_at, NOW()) AS updated_at
FROM public.workers w
LEFT JOIN public.users u ON u.id = w.id
LEFT JOIN LATERAL (
    SELECT d.storage_path, d.file_name
    FROM public.worker_verification_documents d
    WHERE d.worker_id = w.id AND UPPER(d.document_type) = 'BANK_PASSBOOK'
    ORDER BY d.created_at DESC
    LIMIT 1
) doc ON TRUE
WHERE w.bank_account_number IS NOT NULL
  AND LENGTH(TRIM(w.bank_account_number)) > 0
  AND w.bank_account_holder IS NOT NULL
  AND w.ifsc_code IS NOT NULL
  AND w.bank_name IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM public.worker_bank_requests r WHERE r.worker_id = w.id
  );

NOTIFY pgrst, 'reload schema';
