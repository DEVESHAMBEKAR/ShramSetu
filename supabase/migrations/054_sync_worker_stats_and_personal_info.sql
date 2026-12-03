-- Migration 054: Real Worker Completed Jobs & Rating Sync + Residential Address Column
-- Replaces stale/default ratings (e.g. 5.0 with 0 reviews) and 0 completed_jobs
-- with authoritative counts from bookings and reviews, and persists worker
-- residential address directly alongside public.addresses.

-- 1. Store residential_address directly on workers for reliable Admin/Worker reads,
--    and ensure new worker ratings default to 0.0 (unrated) rather than a synthetic 5.0.
ALTER TABLE public.workers
    ADD COLUMN IF NOT EXISTS residential_address TEXT;

ALTER TABLE public.workers
    ALTER COLUMN rating SET DEFAULT 0.0;

ALTER TABLE public.workers
    ALTER COLUMN completed_jobs SET DEFAULT 0;

ALTER TABLE public.workers
    ALTER COLUMN review_count SET DEFAULT 0;

-- 2. Trigger function: Keep workers.completed_jobs synced whenever bookings change
CREATE OR REPLACE FUNCTION public.sync_worker_completed_jobs()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
    v_worker_id UUID;
    v_completed_count INTEGER;
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.worker_id IS NOT NULL AND OLD.worker_id IS DISTINCT FROM NEW.worker_id THEN
        SELECT COUNT(*)::int
        INTO v_completed_count
        FROM public.bookings
        WHERE worker_id = OLD.worker_id
          AND UPPER(COALESCE(status, '')) = 'COMPLETED';

        UPDATE public.workers
        SET completed_jobs = COALESCE(v_completed_count, 0),
            updated_at = NOW()
        WHERE id = OLD.worker_id;
    END IF;

    IF TG_OP = 'DELETE' THEN
        v_worker_id := OLD.worker_id;
    ELSE
        v_worker_id := NEW.worker_id;
    END IF;

    IF v_worker_id IS NOT NULL THEN
        SELECT COUNT(*)::int
        INTO v_completed_count
        FROM public.bookings
        WHERE worker_id = v_worker_id
          AND UPPER(COALESCE(status, '')) = 'COMPLETED';

        UPDATE public.workers
        SET completed_jobs = COALESCE(v_completed_count, 0),
            updated_at = NOW()
        WHERE id = v_worker_id;
    END IF;

    RETURN NULL;
END;
$func$;

DROP TRIGGER IF EXISTS trg_sync_worker_completed_jobs ON public.bookings;
CREATE TRIGGER trg_sync_worker_completed_jobs
AFTER INSERT OR UPDATE OR DELETE ON public.bookings
FOR EACH ROW
EXECUTE FUNCTION public.sync_worker_completed_jobs();

-- 3. Backfill real completed_jobs, review_count, rating, and residential_address/pincode
UPDATE public.workers w
SET
    completed_jobs = COALESCE((
        SELECT COUNT(*)::int
        FROM public.bookings b
        WHERE b.worker_id = w.id
          AND UPPER(COALESCE(b.status, '')) = 'COMPLETED'
    ), 0),
    review_count = COALESCE((
        SELECT COUNT(*)::int
        FROM public.reviews r
        WHERE r.worker_id = w.id
    ), 0),
    rating = COALESCE((
        SELECT ROUND(AVG(r.rating)::numeric, 2)
        FROM public.reviews r
        WHERE r.worker_id = w.id
    ), 0.0),
    residential_address = COALESCE(
        NULLIF(TRIM(w.residential_address), ''),
        (
            SELECT NULLIF(TRIM(a.address_line), '')
            FROM public.addresses a
            WHERE a.user_id = w.id
            ORDER BY a.is_default DESC, a.updated_at DESC NULLS LAST, a.created_at DESC
            LIMIT 1
        )
    ),
    pincode = COALESCE(
        NULLIF(TRIM(w.pincode), ''),
        (
            SELECT NULLIF(NULLIF(TRIM(a.postal_code), ''), '000000')
            FROM public.addresses a
            WHERE a.user_id = w.id
            ORDER BY a.is_default DESC, a.updated_at DESC NULLS LAST, a.created_at DESC
            LIMIT 1
        )
    );
