-- Migration 050: Fix super_admin_reset_password schema cache (PGRST202) & Enable Super Admin Realtime Publication

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- Ensure required columns exist on public.users
ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS requires_password_change BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;

-- 1. Re-create super_admin_reset_password cleanly in public schema with explicit extensions.* calls
CREATE OR REPLACE FUNCTION public.super_admin_reset_password(
    p_target_user_id UUID,
    p_new_password TEXT,
    p_require_change BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions, pg_temp
AS $$
DECLARE
    v_caller_id UUID;
    v_actor_role TEXT;
    v_encrypted_pw TEXT;
    v_target_email TEXT;
BEGIN
    v_caller_id := auth.uid();
    IF v_caller_id IS NOT NULL THEN
        SELECT role INTO v_actor_role FROM public.users WHERE id = v_caller_id;
        IF v_actor_role IS NOT NULL AND v_actor_role NOT IN ('SUPER_ADMIN', 'ADMIN') THEN
            RAISE EXCEPTION 'Unauthorized: Super Admin role required to reset passwords (caller role: %)', v_actor_role;
        END IF;
    END IF;

    IF p_target_user_id IS NULL THEN
        RAISE EXCEPTION 'Target user ID is required';
    END IF;

    IF p_new_password IS NULL OR length(trim(p_new_password)) < 6 THEN
        RAISE EXCEPTION 'Password must be at least 6 characters long';
    END IF;

    SELECT email INTO v_target_email FROM auth.users WHERE id = p_target_user_id;
    IF v_target_email IS NULL THEN
        SELECT email INTO v_target_email FROM public.users WHERE id = p_target_user_id;
    END IF;
    IF v_target_email IS NULL THEN
        RAISE EXCEPTION 'User not found with ID: %', p_target_user_id;
    END IF;

    v_encrypted_pw := extensions.crypt(trim(p_new_password), extensions.gen_salt('bf'));

    UPDATE auth.users
    SET encrypted_password = v_encrypted_pw,
        email_confirmed_at = COALESCE(email_confirmed_at, NOW()),
        confirmation_token = COALESCE(confirmation_token, ''),
        recovery_token = COALESCE(recovery_token, ''),
        raw_user_meta_data = COALESCE(raw_user_meta_data, '{}'::jsonb) || jsonb_build_object(
            'requires_password_change', p_require_change
        ),
        updated_at = NOW()
    WHERE id = p_target_user_id;

    UPDATE public.users
    SET requires_password_change = p_require_change,
        updated_at = NOW()
    WHERE id = p_target_user_id;

    BEGIN
        INSERT INTO public.audit_logs (
            actor_id,
            actor_role,
            action,
            entity_type,
            entity_id,
            reason
        ) VALUES (
            COALESCE(v_caller_id, p_target_user_id),
            COALESCE(v_actor_role, 'SUPER_ADMIN'),
            'RESET_ADMIN_PASSWORD',
            'USER',
            p_target_user_id::text,
            'Super Admin reset federation admin password'
        );
    EXCEPTION WHEN OTHERS THEN
        -- Do not fail password reset if audit log schema differs
        NULL;
    END;

    RETURN jsonb_build_object(
        'success', true,
        'user_id', p_target_user_id,
        'email', v_target_email,
        'message', 'Password reset successfully'
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.super_admin_reset_password(UUID, TEXT, BOOLEAN) TO authenticated, service_role;

-- Also ensure reassign & remove functions have valid execute grants
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'super_admin_reassign_federation_admin'
    ) THEN
        GRANT EXECUTE ON FUNCTION public.super_admin_reassign_federation_admin(UUID, UUID, UUID) TO authenticated, service_role;
    END IF;
    IF EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'super_admin_remove_federation_admin'
    ) THEN
        GRANT EXECUTE ON FUNCTION public.super_admin_remove_federation_admin(UUID, UUID) TO authenticated, service_role;
    END IF;
END $$;

-- 2. Enable Realtime publication cleanly for all Super Admin dashboard monitored tables
DO $$
DECLARE
    tbl TEXT;
    tables_to_publish TEXT[] := ARRAY[
        'workers',
        'bookings',
        'payments',
        'users',
        'federations',
        'admin_federation_scope',
        'complaints',
        'worker_area_tickets',
        'worker_skill_tickets',
        'worker_bank_requests',
        'welfare_records',
        'worker_insurance'
    ];
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH tbl IN ARRAY tables_to_publish LOOP
            IF EXISTS (
                SELECT 1 FROM information_schema.tables
                WHERE table_schema = 'public' AND table_name = tbl
            ) AND NOT EXISTS (
                SELECT 1 FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'public'
                  AND tablename = tbl
            ) THEN
                EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
            END IF;
        END LOOP;
    END IF;
END $$;

NOTIFY pgrst, 'reload schema';
