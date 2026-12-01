-- Migration 042: Fix Services RLS + Customer Federation Functions, Columns & Backfill
CREATE OR REPLACE FUNCTION public.auth_user_role()
RETURNS TEXT
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role FROM public.users WHERE id = auth.uid() LIMIT 1;
$$;

-- 1. Ensure public.services allows ADMIN and SUPER_ADMIN to view & manage all (active + inactive) services
DROP POLICY IF EXISTS "Authenticated users can view services" ON public.services;
CREATE POLICY "Authenticated users can view services"
    ON public.services FOR SELECT
    TO authenticated
    USING (
        is_active = true
        OR public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    );

DROP POLICY IF EXISTS "Admins can manage services" ON public.services;
CREATE POLICY "Admins can manage services"
    ON public.services FOR ALL
    TO authenticated
    USING (public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN'))
    WITH CHECK (public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN'));

-- Ensure baseline services exist
INSERT INTO public.services (id, name, description, category, icon_data, is_active) VALUES
  ('11111111-1111-1111-1111-111111111111', 'Electrician', 'Electrical repairs and installations', 'Home Maintenance', 'electrical_services', true),
  ('22222222-2222-2222-2222-222222222222', 'Plumber', 'Plumbing fixes and pipe installations', 'Home Maintenance', 'plumbing', true),
  ('33333333-3333-3333-3333-333333333333', 'Carpenter', 'Woodwork, furniture repair and creation', 'Home Maintenance', 'carpenter', true),
  ('44444444-4444-4444-4444-444444444444', 'Painter', 'House painting and touch-ups', 'Home Maintenance', 'format_paint', true),
  ('55555555-5555-5555-5555-555555555555', 'Cleaner', 'Deep cleaning and daily sweeping', 'Cleaning', 'cleaning_services', true),
  ('66666666-6666-6666-6666-666666666666', 'Caregiver', 'Elderly care and nursing assistance', 'Care', 'elderly', true),
  ('77777777-7777-7777-7777-777777777777', 'Driver', 'Temporary and permanent drivers', 'Transport', 'drive_eta', true),
  ('88888888-8888-8888-8888-888888888888', 'Gardener', 'Plant care and landscaping', 'Home Maintenance', 'yard', true),
  ('99999999-9999-9999-9999-999999999999', 'Technician', 'Appliance repair (AC, Fridge, etc)', 'Home Maintenance', 'build', true)
ON CONFLICT (id) DO NOTHING;

-- 2. Add customer federation assignment columns cleanly if missing
ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS federation_id UUID REFERENCES public.federations(id) ON UPDATE CASCADE ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS federation_ref_id UUID REFERENCES public.federations(id) ON UPDATE CASCADE ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_users_federation_id ON public.users(federation_id);
CREATE INDEX IF NOT EXISTS idx_users_federation_ref_id ON public.users(federation_ref_id);

ALTER TABLE public.addresses
    ADD COLUMN IF NOT EXISTS district TEXT,
    ADD COLUMN IF NOT EXISTS federation_id UUID REFERENCES public.federations(id) ON UPDATE CASCADE ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_addresses_district ON public.addresses(district);
CREATE INDEX IF NOT EXISTS idx_addresses_federation_id ON public.addresses(federation_id);

-- 3. Resolve Federation ID from location helper
CREATE OR REPLACE FUNCTION public.resolve_federation_from_location(
    p_district TEXT DEFAULT NULL,
    p_city TEXT DEFAULT NULL,
    p_state TEXT DEFAULT NULL,
    p_location TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_fed_id UUID;
    v_combined TEXT;
BEGIN
    v_combined := LOWER(COALESCE(p_location, '') || ' ' || COALESCE(p_district, '') || ' ' || COALESCE(p_city, '') || ' ' || COALESCE(p_state, ''));

    IF p_district IS NOT NULL AND TRIM(p_district) <> '' THEN
        SELECT id INTO v_fed_id
        FROM public.federations
        WHERE LOWER(district) = LOWER(TRIM(p_district)) OR LOWER(city) = LOWER(TRIM(p_district))
        LIMIT 1;
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    END IF;

    IF p_city IS NOT NULL AND TRIM(p_city) <> '' THEN
        SELECT id INTO v_fed_id
        FROM public.federations
        WHERE LOWER(city) = LOWER(TRIM(p_city)) OR LOWER(district) = LOWER(TRIM(p_city))
        LIMIT 1;
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    END IF;

    IF v_combined ~* 'nashik|nsk|satpur|panchavati|college road' THEN
        SELECT id INTO v_fed_id FROM public.federations WHERE id = '22222222-0000-0000-0000-000000000002';
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    ELSIF v_combined ~* 'nagpur|ngp|sitabuldi|dharampeth|sadar' THEN
        SELECT id INTO v_fed_id FROM public.federations WHERE id = '55555555-0000-0000-0000-000000000005';
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    ELSIF v_combined ~* 'mumbai|thane|navi mumbai|andheri|bandra|dadar|mmr|vashi' THEN
        SELECT id INTO v_fed_id FROM public.federations WHERE id = '33333333-0000-0000-0000-000000000003';
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    ELSIF v_combined ~* 'sambhajinagar|aurangabad|csn|waluj|cidco' THEN
        SELECT id INTO v_fed_id FROM public.federations WHERE id = '44444444-0000-0000-0000-000000000004';
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    ELSIF v_combined ~* 'hyderabad|secunderabad|gandhi bhawan|telangana' THEN
        SELECT id INTO v_fed_id FROM public.federations WHERE id = '66666666-0000-0000-0000-000000000006' OR LOWER(name) LIKE '%hyderabad%' LIMIT 1;
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    ELSIF v_combined ~* 'pune|kothrud|hadapsar|hinjewadi|baner|wakad|pimpri|deccan|swargate|narhe|vadgaon' THEN
        SELECT id INTO v_fed_id FROM public.federations WHERE id = '11111111-0000-0000-0000-000000000001';
        IF v_fed_id IS NOT NULL THEN RETURN v_fed_id; END IF;
    END IF;

    SELECT id INTO v_fed_id FROM public.federations WHERE id = '11111111-0000-0000-0000-000000000001';
    IF v_fed_id IS NULL THEN
        SELECT id INTO v_fed_id FROM public.federations ORDER BY created_at ASC LIMIT 1;
    END IF;
    RETURN v_fed_id;
END;
$$;

-- 4. Address insert/update trigger to keep customer federation synchronized
CREATE OR REPLACE FUNCTION public.handle_address_federation_assignment()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_user_role TEXT;
BEGIN
    IF NEW.federation_id IS NULL THEN
        NEW.federation_id := public.resolve_federation_from_location(
            NEW.district,
            NEW.city,
            NEW.state,
            COALESCE(NEW.area, NEW.address_line)
        );
    END IF;

    SELECT role INTO v_user_role FROM public.users WHERE id = NEW.user_id;
    IF v_user_role = 'CUSTOMER' AND NEW.federation_id IS NOT NULL THEN
        UPDATE public.users
        SET federation_id = NEW.federation_id,
            federation_ref_id = NEW.federation_id,
            updated_at = NOW()
        WHERE id = NEW.user_id;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_assign_address_federation ON public.addresses;
CREATE TRIGGER trg_assign_address_federation
    BEFORE INSERT OR UPDATE ON public.addresses
    FOR EACH ROW
    EXECUTE FUNCTION public.handle_address_federation_assignment();

-- 5. Backfill existing addresses and customer federation assignments
UPDATE public.addresses a
SET federation_id = public.resolve_federation_from_location(a.district, a.city, a.state, COALESCE(a.area, a.address_line))
WHERE a.federation_id IS NULL;

DO $$
DECLARE
    rec RECORD;
    v_fed UUID;
BEGIN
    FOR rec IN SELECT id FROM public.users WHERE role = 'CUSTOMER' LOOP
        SELECT a.federation_id INTO v_fed
        FROM public.addresses a
        WHERE a.user_id = rec.id AND a.federation_id IS NOT NULL
        ORDER BY a.is_default DESC, a.created_at DESC
        LIMIT 1;

        IF v_fed IS NULL THEN
            SELECT w.federation_ref_id INTO v_fed
            FROM public.bookings b
            JOIN public.workers w ON w.id = b.worker_id
            WHERE b.customer_id = rec.id AND w.federation_ref_id IS NOT NULL
            ORDER BY b.created_at DESC
            LIMIT 1;
        END IF;

        IF v_fed IS NULL THEN
            v_fed := '11111111-0000-0000-0000-000000000001'::uuid;
        END IF;

        UPDATE public.users
        SET federation_id = COALESCE(federation_id, v_fed),
            federation_ref_id = COALESCE(federation_ref_id, federation_id, v_fed)
        WHERE id = rec.id AND (federation_id IS NULL OR federation_ref_id IS NULL);
    END LOOP;
END $$;

-- 6. RLS for Admins / Super Admins on users & addresses
DROP POLICY IF EXISTS "Admins can view all users" ON public.users;
CREATE POLICY "Admins can view all users"
    ON public.users FOR SELECT
    TO authenticated
    USING (public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN'));

DROP POLICY IF EXISTS "Admins can view all addresses" ON public.addresses;
CREATE POLICY "Admins can view all addresses"
    ON public.addresses FOR SELECT
    TO authenticated
    USING (public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN'));
