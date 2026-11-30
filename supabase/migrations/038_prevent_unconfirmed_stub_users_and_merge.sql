-- ============================================================================
-- Migration 038: Prevent Unconfirmed Email Stub Accounts & Clean Orphan Merging
-- 1. Updates handle_new_user() so unconfirmed email OTP calls (email_confirmed_at
--    IS NULL and phone IS NULL) never create orphan blank rows in public.users.
-- 2. Adds SECURITY DEFINER RPC merge_unclaimed_email_stub() to safely release or
--    delete an un-phoned duplicate row once ownership is proven via OTP or Google.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
DECLARE
  v_role TEXT;
  v_name TEXT;
  v_avatar TEXT;
  v_clean_email TEXT;
  v_clean_phone TEXT;
  v_existing_id UUID;
BEGIN
  v_clean_email := LOWER(NULLIF(TRIM(COALESCE(NEW.email, '')), ''));
  IF v_clean_email LIKE '%@shramsetu.internal' THEN
    v_clean_email := NULL;
  END IF;
  v_clean_phone := NULLIF(TRIM(COALESCE(NEW.phone, '')), '');

  -- Never materialize an unconfirmed email-only stub created during OTP dispatch
  -- before ownership is proven or before a login-screen Google OAuth completes.
  IF NEW.email_confirmed_at IS NULL AND v_clean_phone IS NULL THEN
    RETURN NEW;
  END IF;

  v_avatar := COALESCE(
    NEW.raw_user_meta_data->>'avatar_url',
    NEW.raw_user_meta_data->>'picture'
  );

  -- If a primary account already exists for this verified email, sync & preserve it
  IF v_clean_email IS NOT NULL THEN
    SELECT id INTO v_existing_id
    FROM public.users
    WHERE LOWER(email) = v_clean_email
    ORDER BY
      (CASE WHEN LENGTH(REGEXP_REPLACE(COALESCE(phone, ''), '\D', '', 'g')) >= 10 THEN 0 ELSE 1 END),
      created_at ASC
    LIMIT 1;

    IF v_existing_id IS NOT NULL THEN
      UPDATE public.users
      SET
        email_verified = CASE
          WHEN NEW.email_confirmed_at IS NOT NULL THEN TRUE
          ELSE email_verified
        END,
        avatar_url = COALESCE(avatar_url, v_avatar),
        updated_at = NOW()
      WHERE id = v_existing_id;
      RETURN NEW;
    END IF;
  END IF;

  v_role := UPPER(TRIM(COALESCE(
    NEW.raw_user_meta_data->>'role',
    NEW.raw_app_meta_data->>'role',
    'CUSTOMER'
  )));

  IF v_role = 'ADMIN' AND NOT (
    LOWER(COALESCE(NEW.email, '')) = 'admin@shramsetu.in' OR
    LOWER(COALESCE(NEW.email, '')) LIKE '%admin@%'
  ) THEN
    v_role := 'CUSTOMER';
  END IF;

  v_name := COALESCE(
    NULLIF(TRIM(NEW.raw_user_meta_data->>'full_name'), ''),
    NULLIF(TRIM(NEW.raw_user_meta_data->>'name'), ''),
    CASE WHEN v_clean_email IS NOT NULL THEN split_part(v_clean_email, '@', 1) ELSE NULL END,
    'User'
  );

  INSERT INTO public.users (
    id,
    email,
    phone,
    role,
    full_name,
    avatar_url,
    email_verified,
    phone_verified,
    is_active,
    created_at,
    updated_at
  )
  VALUES (
    NEW.id,
    v_clean_email,
    v_clean_phone,
    v_role,
    v_name,
    v_avatar,
    (NEW.email_confirmed_at IS NOT NULL AND v_clean_email IS NOT NULL),
    (LENGTH(REGEXP_REPLACE(COALESCE(v_clean_phone, ''), '\D', '', 'g')) >= 10),
    true,
    COALESCE(NEW.created_at, NOW()),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    email = COALESCE(EXCLUDED.email, public.users.email),
    phone = COALESCE(EXCLUDED.phone, public.users.phone),
    email_verified = public.users.email_verified OR EXCLUDED.email_verified,
    phone_verified = public.users.phone_verified OR EXCLUDED.phone_verified,
    avatar_url = COALESCE(EXCLUDED.avatar_url, public.users.avatar_url),
    full_name = CASE
      WHEN public.users.full_name IS NULL OR public.users.full_name = '' OR public.users.full_name LIKE 'User%'
      THEN EXCLUDED.full_name
      ELSE public.users.full_name
    END,
    updated_at = NOW();

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.merge_unclaimed_email_stub(
  p_stub_user_id UUID,
  p_target_user_id UUID,
  p_email TEXT
)
RETURNS VOID AS $$
DECLARE
  v_stub_phone TEXT;
  v_clean_email TEXT;
  v_has_refs BOOLEAN;
BEGIN
  IF p_stub_user_id IS NULL OR p_target_user_id IS NULL OR p_stub_user_id = p_target_user_id THEN
    RETURN;
  END IF;

  v_clean_email := LOWER(NULLIF(TRIM(COALESCE(p_email, '')), ''));
  IF v_clean_email IS NULL THEN
    RETURN;
  END IF;

  SELECT REGEXP_REPLACE(COALESCE(phone, ''), '\D', '', 'g')
  INTO v_stub_phone
  FROM public.users
  WHERE id = p_stub_user_id;

  -- Never touch an account that owns a verified 10-digit mobile number
  IF v_stub_phone IS NOT NULL AND LENGTH(v_stub_phone) >= 10 THEN
    RAISE EXCEPTION 'Email % is already bound to another mobile account.', v_clean_email;
  END IF;

  UPDATE public.users
  SET
    email = NULL,
    email_verified = FALSE,
    is_active = FALSE,
    updated_at = NOW()
  WHERE id = p_stub_user_id
    AND LOWER(COALESCE(email, '')) = v_clean_email;

  -- Remove empty stub row only if no worker/booking/address records depend on it
  SELECT (
    EXISTS (SELECT 1 FROM public.bookings WHERE customer_id = p_stub_user_id)
    OR EXISTS (SELECT 1 FROM public.workers WHERE user_id = p_stub_user_id)
    OR EXISTS (SELECT 1 FROM public.addresses WHERE user_id = p_stub_user_id)
  ) INTO v_has_refs;

  IF NOT COALESCE(v_has_refs, FALSE) THEN
    DELETE FROM public.users WHERE id = p_stub_user_id;
  END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
