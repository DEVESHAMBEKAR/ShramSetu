-- ============================================================================
-- Migration 036: Dual Primary Verified Identity (Email + Mobile Number)
-- 1. Adds email_verified & phone_verified flags to public.users.
-- 2. Indexes LOWER(email) and phone for fast, case-insensitive identity lookup.
-- 3. Updates handle_new_user() trigger so Google OAuth never creates a duplicate
--    public.users row when an account with the same verified email already exists.
-- ============================================================================

ALTER TABLE public.users
  ADD COLUMN IF NOT EXISTS email_verified BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS phone_verified BOOLEAN NOT NULL DEFAULT FALSE;

CREATE INDEX IF NOT EXISTS idx_users_lower_email
  ON public.users (LOWER(email))
  WHERE email IS NOT NULL AND TRIM(email) <> '';

CREATE INDEX IF NOT EXISTS idx_users_phone
  ON public.users (phone)
  WHERE phone IS NOT NULL AND TRIM(phone) <> '';

-- Backfill verification status from existing confirmed auth.users & phone records
UPDATE public.users u
SET email_verified = TRUE
FROM auth.users a
WHERE a.id = u.id
  AND a.email_confirmed_at IS NOT NULL
  AND LOWER(COALESCE(u.email, '')) NOT LIKE '%@shramsetu.internal'
  AND TRIM(COALESCE(u.email, '')) <> '';

UPDATE public.users
SET phone_verified = TRUE
WHERE LENGTH(REGEXP_REPLACE(COALESCE(phone, ''), '\D', '', 'g')) >= 10;

-- Prevent duplicate user rows on Google OAuth sign-in when email already exists
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
DECLARE
  v_role TEXT;
  v_name TEXT;
  v_avatar TEXT;
  v_clean_email TEXT;
  v_existing_id UUID;
BEGIN
  v_clean_email := LOWER(NULLIF(TRIM(COALESCE(NEW.email, '')), ''));
  IF v_clean_email LIKE '%@shramsetu.internal' THEN
    v_clean_email := NULL;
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
    NULLIF(TRIM(COALESCE(NEW.phone, '')), ''),
    v_role,
    v_name,
    v_avatar,
    (NEW.email_confirmed_at IS NOT NULL AND v_clean_email IS NOT NULL),
    (LENGTH(REGEXP_REPLACE(COALESCE(NEW.phone, ''), '\D', '', 'g')) >= 10),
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
