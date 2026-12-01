-- Migration 047: Structured Federation-Country-Serial Worker IDs & Public QR Verification RPC
CREATE SEQUENCE IF NOT EXISTS public.worker_card_serial_seq START WITH 1 INCREMENT BY 1;

ALTER TABLE public.workers
    ADD COLUMN IF NOT EXISTS worker_serial INTEGER DEFAULT nextval('public.worker_card_serial_seq'),
    ADD COLUMN IF NOT EXISTS country_code TEXT NOT NULL DEFAULT 'IN',
    ADD COLUMN IF NOT EXISTS worker_code TEXT,
    ADD COLUMN IF NOT EXISTS verification_token TEXT;

CREATE OR REPLACE FUNCTION public.derive_federation_short_code(
    p_fed_id UUID DEFAULT NULL,
    p_fed_name TEXT DEFAULT NULL,
    p_district TEXT DEFAULT NULL,
    p_city TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
    v_combined TEXT;
    v_fed_code TEXT;
BEGIN
    v_combined := UPPER(
        COALESCE(p_fed_id::TEXT, '') || ' ' ||
        COALESCE(p_fed_name, '') || ' ' ||
        COALESCE(p_district, '') || ' ' ||
        COALESCE(p_city, '')
    );

    IF v_combined LIKE '%11111111-0000-0000-0000-000000000001%' OR v_combined LIKE '%PUNE%' THEN
        RETURN 'PUN';
    ELSIF v_combined LIKE '%22222222-0000-0000-0000-000000000002%' OR v_combined LIKE '%NASHIK%' OR v_combined LIKE '%NSK%' THEN
        RETURN 'NSK';
    ELSIF v_combined LIKE '%33333333-0000-0000-0000-000000000003%' OR v_combined LIKE '%MUMBAI%' OR v_combined LIKE '%THANE%' THEN
        RETURN 'MUM';
    ELSIF v_combined LIKE '%44444444-0000-0000-0000-000000000004%' OR v_combined LIKE '%SAMBHAJINAGAR%' OR v_combined LIKE '%AURANGABAD%' OR v_combined LIKE '%CSN%' THEN
        RETURN 'CSN';
    ELSIF v_combined LIKE '%55555555-0000-0000-0000-000000000005%' OR v_combined LIKE '%NAGPUR%' OR v_combined LIKE '%NGP%' THEN
        RETURN 'NGP';
    ELSIF v_combined LIKE '%66666666-0000-0000-0000-000000000006%' OR v_combined LIKE '%HYDERABAD%' OR v_combined LIKE '%HYD%' THEN
        RETURN 'HYD';
    END IF;

    IF p_fed_id IS NOT NULL THEN
        SELECT UPPER(REGEXP_REPLACE(COALESCE(federation_code, district, city, name, 'GEN'), '[^A-Za-z]', '', 'g'))
        INTO v_fed_code
        FROM public.federations
        WHERE id = p_fed_id
        LIMIT 1;
        IF v_fed_code IS NOT NULL AND LENGTH(v_fed_code) >= 3 THEN
            RETURN SUBSTRING(v_fed_code, 1, 3);
        END IF;
    END IF;

    v_fed_code := REGEXP_REPLACE(COALESCE(p_district, p_city, p_fed_name, 'FED'), '[^A-Za-z]', '', 'g');
    IF LENGTH(v_fed_code) >= 3 THEN
        RETURN UPPER(SUBSTRING(v_fed_code, 1, 3));
    END IF;

    RETURN 'IND';
END;
$$;

CREATE OR REPLACE FUNCTION public.assign_worker_identity_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_country TEXT;
    v_fed_short TEXT;
    v_serial_pad TEXT;
    v_candidate TEXT;
BEGIN
    IF NEW.worker_serial IS NULL OR NEW.worker_serial <= 0 THEN
        NEW.worker_serial := nextval('public.worker_card_serial_seq');
    END IF;

    v_country := COALESCE(NULLIF(UPPER(REGEXP_REPLACE(COALESCE(NEW.country_code, 'IN'), '[^A-Za-z]', '', 'g')), ''), 'IN');
    NEW.country_code := v_country;

    v_fed_short := public.derive_federation_short_code(
        NEW.federation_ref_id,
        NEW.federation_name,
        NEW.district,
        NEW.city
    );
    v_serial_pad := LPAD(GREATEST(NEW.worker_serial, 1)::TEXT, 6, '0');
    v_candidate := 'SS-' || v_country || '-' || v_fed_short || '-' || v_serial_pad;

    IF NEW.worker_code IS NULL OR TRIM(NEW.worker_code) = '' OR NEW.worker_code NOT LIKE 'SS-%' THEN
        NEW.worker_code := v_candidate;
    ELSIF TG_OP = 'UPDATE' AND (
        OLD.federation_ref_id IS DISTINCT FROM NEW.federation_ref_id OR
        OLD.country_code IS DISTINCT FROM NEW.country_code
    ) THEN
        NEW.worker_code := v_candidate;
    END IF;

    IF NEW.membership_id IS NULL OR TRIM(NEW.membership_id) = '' OR NEW.membership_id = 'Pending Assignment' OR NEW.membership_id LIKE '#%' THEN
        NEW.membership_id := NEW.worker_code;
    END IF;

    IF NEW.verification_token IS NULL OR TRIM(NEW.verification_token) = '' THEN
        NEW.verification_token := 'SSV-' || UPPER(SUBSTRING(md5(gen_random_uuid()::TEXT || clock_timestamp()::TEXT || COALESCE(NEW.id::TEXT, '')), 1, 16));
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_assign_worker_identity_fields ON public.workers;
CREATE TRIGGER trg_assign_worker_identity_fields
    BEFORE INSERT OR UPDATE ON public.workers
    FOR EACH ROW
    EXECUTE FUNCTION public.assign_worker_identity_fields();

-- Backfill existing workers chronologically with serials, formatted worker_code, and QR tokens
DO $$
DECLARE
    rec RECORD;
    v_seq INTEGER := 0;
    v_fed_short TEXT;
    v_code TEXT;
BEGIN
    FOR rec IN
        SELECT id, federation_ref_id, federation_name, district, city, country_code, worker_serial, worker_code, membership_id, verification_token
        FROM public.workers
        ORDER BY created_at ASC NULLS LAST, id ASC
    LOOP
        v_seq := v_seq + 1;
        v_fed_short := public.derive_federation_short_code(rec.federation_ref_id, rec.federation_name, rec.district, rec.city);
        v_code := 'SS-' || COALESCE(NULLIF(UPPER(TRIM(rec.country_code)), ''), 'IN') || '-' || v_fed_short || '-' || LPAD(v_seq::TEXT, 6, '0');

        UPDATE public.workers
        SET worker_serial = v_seq,
            country_code = COALESCE(NULLIF(UPPER(TRIM(rec.country_code)), ''), 'IN'),
            worker_code = v_code,
            membership_id = v_code,
            verification_token = COALESCE(
                NULLIF(TRIM(rec.verification_token), ''),
                'SSV-' || UPPER(SUBSTRING(md5(gen_random_uuid()::TEXT || rec.id::TEXT), 1, 16))
            )
        WHERE id = rec.id;
    END LOOP;

    IF v_seq > 0 THEN
        PERFORM setval('public.worker_card_serial_seq', v_seq, true);
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS idx_workers_worker_code_unique ON public.workers(worker_code);
CREATE UNIQUE INDEX IF NOT EXISTS idx_workers_verification_token_unique ON public.workers(verification_token);

-- Public verification RPC invoked when scanning worker ID QR codes
CREATE OR REPLACE FUNCTION public.verify_worker_by_token(p_identifier TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_clean TEXT;
    v_row RECORD;
BEGIN
    v_clean := TRIM(COALESCE(p_identifier, ''));
    IF v_clean = '' THEN
        RETURN jsonb_build_object('found', false);
    END IF;

    SELECT
        w.id,
        w.worker_code,
        w.worker_serial,
        w.country_code,
        w.verification_token,
        w.membership_id,
        w.trade,
        w.primary_skill,
        w.experience_years,
        w.federation_name,
        w.location_tag,
        w.district,
        w.city,
        w.state,
        w.service_areas,
        w.worker_status,
        w.is_available,
        w.verified_at,
        w.created_at,
        u.full_name,
        u.avatar_url
    INTO v_row
    FROM public.workers w
    LEFT JOIN public.users u ON u.id = w.id
    WHERE w.verification_token = v_clean
       OR w.worker_code = UPPER(v_clean)
       OR w.membership_id = UPPER(v_clean)
       OR w.id::TEXT = v_clean
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', false);
    END IF;

    RETURN jsonb_build_object(
        'found', true,
        'worker_id', v_row.id,
        'worker_code', COALESCE(v_row.worker_code, v_row.membership_id),
        'worker_serial', v_row.worker_serial,
        'country_code', COALESCE(v_row.country_code, 'IN'),
        'verification_token', v_row.verification_token,
        'full_name', COALESCE(v_row.full_name, 'ShramSetu Artisan'),
        'avatar_url', COALESCE(v_row.avatar_url, ''),
        'trade', COALESCE(v_row.trade, v_row.primary_skill, 'Skilled Service'),
        'primary_skill', COALESCE(v_row.primary_skill, v_row.trade, 'Skilled Service'),
        'experience_years', COALESCE(v_row.experience_years, 0),
        'federation_name', COALESCE(v_row.federation_name, 'Cooperative Labour Federation'),
        'service_area', COALESCE(NULLIF(ARRAY_TO_STRING(v_row.service_areas, ', '), ''), v_row.location_tag, v_row.city, v_row.district, 'Authorized Service Area'),
        'worker_status', COALESCE(v_row.worker_status, 'PENDING_VERIFICATION'),
        'is_verified', (UPPER(COALESCE(v_row.worker_status, '')) IN ('ACTIVE', 'APPROVED')),
        'is_available', COALESCE(v_row.is_available, false),
        'issued_at', COALESCE(v_row.verified_at, v_row.created_at, NOW())
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.verify_worker_by_token(TEXT) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
