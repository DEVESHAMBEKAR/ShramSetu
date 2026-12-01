-- Migration 043: Fix Storage RLS for worker-documents and profile-images
-- Aligns storage.objects policies with 031_allow_phone_auth_rls so Phone Auth,
-- Dual-Identity Google+Phone workers (where auth.uid() may differ from worker_id),
-- and Federation/Super Admins can upload, replace, and create signed preview URLs cleanly.

-- 1. Ensure buckets exist
INSERT INTO storage.buckets (id, name, public)
VALUES ('profile-images', 'profile-images', true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO storage.buckets (id, name, public)
VALUES ('worker-documents', 'worker-documents', false)
ON CONFLICT (id) DO NOTHING;

-- 2. Drop restrictive legacy storage policies on worker-documents
DROP POLICY IF EXISTS "Workers can view own KYC documents" ON storage.objects;
DROP POLICY IF EXISTS "Workers can upload own KYC documents" ON storage.objects;
DROP POLICY IF EXISTS "Workers can update own KYC documents" ON storage.objects;
DROP POLICY IF EXISTS "Workers can delete own KYC documents" ON storage.objects;
DROP POLICY IF EXISTS "Admins can view all KYC documents" ON storage.objects;
DROP POLICY IF EXISTS "ShramSetu worker documents read" ON storage.objects;
DROP POLICY IF EXISTS "ShramSetu worker documents write" ON storage.objects;
DROP POLICY IF EXISTS "ShramSetu worker documents update" ON storage.objects;
DROP POLICY IF EXISTS "ShramSetu worker documents delete" ON storage.objects;

-- Allow reading/signing objects inside worker-documents when:
-- (a) caller matches folder auth.uid()
-- (b) caller is an Admin / Federation Admin / Super Admin
-- (c) folder prefix matches an existing user/worker record (supports Firebase Phone Auth & linked Google+Phone IDs)
CREATE POLICY "ShramSetu worker documents read"
ON storage.objects FOR SELECT
TO anon, authenticated
USING (
    bucket_id = 'worker-documents'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
        OR EXISTS (
            SELECT 1 FROM public.workers w
            WHERE w.id::text = (storage.foldername(name))[1]
        )
    )
);

CREATE POLICY "ShramSetu worker documents write"
ON storage.objects FOR INSERT
TO anon, authenticated
WITH CHECK (
    bucket_id = 'worker-documents'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
        OR EXISTS (
            SELECT 1 FROM public.workers w
            WHERE w.id::text = (storage.foldername(name))[1]
        )
    )
);

CREATE POLICY "ShramSetu worker documents update"
ON storage.objects FOR UPDATE
TO anon, authenticated
USING (
    bucket_id = 'worker-documents'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
        OR EXISTS (
            SELECT 1 FROM public.workers w
            WHERE w.id::text = (storage.foldername(name))[1]
        )
    )
)
WITH CHECK (
    bucket_id = 'worker-documents'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
        OR EXISTS (
            SELECT 1 FROM public.workers w
            WHERE w.id::text = (storage.foldername(name))[1]
        )
    )
);

CREATE POLICY "ShramSetu worker documents delete"
ON storage.objects FOR DELETE
TO anon, authenticated
USING (
    bucket_id = 'worker-documents'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
    )
);

-- 3. Align profile-images policies for Phone Auth & Dual-Identity users
DROP POLICY IF EXISTS "Users can upload own profile image" ON storage.objects;
DROP POLICY IF EXISTS "Users can update own profile image" ON storage.objects;
DROP POLICY IF EXISTS "Users can delete own profile image" ON storage.objects;

CREATE POLICY "Users can upload own profile image"
ON storage.objects FOR INSERT
TO anon, authenticated
WITH CHECK (
    bucket_id = 'profile-images'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
    )
);

CREATE POLICY "Users can update own profile image"
ON storage.objects FOR UPDATE
TO anon, authenticated
USING (
    bucket_id = 'profile-images'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
    )
);

CREATE POLICY "Users can delete own profile image"
ON storage.objects FOR DELETE
TO anon, authenticated
USING (
    bucket_id = 'profile-images'
    AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR EXISTS (
            SELECT 1 FROM public.users u
            WHERE u.id::text = (storage.foldername(name))[1]
        )
    )
);
