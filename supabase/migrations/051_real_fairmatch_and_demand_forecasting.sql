-- Migration 051: Real-Database FairMatch AI & Demand Forecasting (Zero Synthetic Overrides, Self-Contained Schema & Full Admin/Super Admin RLS)

-- 0. Ensure FairMatch & Demand Forecasting tables + distance helper exist
CREATE TABLE IF NOT EXISTS public.fairmatch_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  requested_service_id UUID REFERENCES public.services(id) ON DELETE CASCADE,
  customer_id UUID REFERENCES public.users(id) ON DELETE SET NULL,
  algorithm_version TEXT NOT NULL DEFAULT 'fairmatch_v1',
  weights JSONB NOT NULL DEFAULT '{}'::jsonb,
  candidate_count INTEGER NOT NULL DEFAULT 0,
  top_worker_ids JSONB DEFAULT '[]'::jsonb,
  execution_time_ms INTEGER DEFAULT 0,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_fairmatch_logs_service ON public.fairmatch_logs(requested_service_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_fairmatch_logs_algo ON public.fairmatch_logs(algorithm_version);
CREATE INDEX IF NOT EXISTS idx_fairmatch_logs_created ON public.fairmatch_logs(created_at DESC);

ALTER TABLE public.fairmatch_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated users can record FairMatch logs" ON public.fairmatch_logs;
CREATE POLICY "Authenticated users can record FairMatch logs"
  ON public.fairmatch_logs FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() IS NOT NULL);

CREATE TABLE IF NOT EXISTS public.demand_forecasts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  service_id UUID REFERENCES public.services(id) ON DELETE CASCADE,
  service_name TEXT NOT NULL,
  location_key TEXT NOT NULL DEFAULT 'All',
  forecast_date DATE NOT NULL,
  predicted_demand NUMERIC(8,2) NOT NULL,
  lower_bound NUMERIC(8,2),
  upper_bound NUMERIC(8,2),
  model_version TEXT NOT NULL DEFAULT 'demand_forecast_v1',
  horizon_days INTEGER NOT NULL DEFAULT 7,
  data_source TEXT NOT NULL DEFAULT 'live' CHECK (data_source IN ('live', 'synthetic_benchmark')),
  metadata JSONB DEFAULT '{}'::jsonb,
  generated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
  CONSTRAINT uq_demand_forecast_point UNIQUE (service_id, location_key, forecast_date, model_version, data_source)
);

CREATE INDEX IF NOT EXISTS idx_demand_forecasts_service_date ON public.demand_forecasts(service_id, forecast_date);
CREATE INDEX IF NOT EXISTS idx_demand_forecasts_location_date ON public.demand_forecasts(location_key, forecast_date);
CREATE INDEX IF NOT EXISTS idx_demand_forecasts_model_version ON public.demand_forecasts(model_version);

ALTER TABLE public.demand_forecasts ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.calculate_haversine_distance(
  lat1 NUMERIC,
  lon1 NUMERIC,
  lat2 NUMERIC,
  lon2 NUMERIC
)
RETURNS NUMERIC AS $$
DECLARE
  v_earth_radius NUMERIC := 6371.0;
  v_dlat NUMERIC;
  v_dlon NUMERIC;
  v_a NUMERIC;
  v_c NUMERIC;
BEGIN
  IF lat1 IS NULL OR lon1 IS NULL OR lat2 IS NULL OR lon2 IS NULL THEN
    RETURN NULL;
  END IF;

  v_dlat := radians(lat2 - lat1);
  v_dlon := radians(lon2 - lon1);

  v_a := sin(v_dlat / 2.0) ^ 2.0 +
         cos(radians(lat1)) * cos(radians(lat2)) *
         sin(v_dlon / 2.0) ^ 2.0;

  v_c := 2.0 * atan2(sqrt(v_a), sqrt(GREATEST(0.0, 1.0 - v_a)));

  RETURN ROUND((v_earth_radius * v_c)::numeric, 2);
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- 1. Fix RLS on fairmatch_logs & demand_forecasts so ADMIN, FEDERATION_ADMIN, and SUPER_ADMIN have full read/write access
DROP POLICY IF EXISTS "Admins can view FairMatch logs" ON public.fairmatch_logs;
CREATE POLICY "Admins can view FairMatch logs"
  ON public.fairmatch_logs FOR SELECT
  TO authenticated
  USING (
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR public.is_welfare_admin()
  );

DROP POLICY IF EXISTS "Admins can view demand forecasts" ON public.demand_forecasts;
CREATE POLICY "Admins can view demand forecasts"
  ON public.demand_forecasts FOR SELECT
  TO authenticated
  USING (
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR public.is_welfare_admin()
  );

DROP POLICY IF EXISTS "Admins can insert and update demand forecasts" ON public.demand_forecasts;
CREATE POLICY "Admins can insert and update demand forecasts"
  ON public.demand_forecasts FOR ALL
  TO authenticated
  USING (
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR public.is_welfare_admin()
  )
  WITH CHECK (
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR public.is_welfare_admin()
  );

-- 2. Real-Database Historical Booking Demand Aggregation RPC
-- Supports ADMIN, SUPER_ADMIN, FEDERATION_ADMIN, optional p_service_name / flexible p_location_key,
-- and aggregates strictly from real public.bookings rows (never fabricates demand).
DROP FUNCTION IF EXISTS public.get_historical_booking_demand(UUID, TEXT, DATE, DATE);
CREATE OR REPLACE FUNCTION public.get_historical_booking_demand(
  p_service_id UUID DEFAULT NULL,
  p_location_key TEXT DEFAULT NULL,
  p_start_date DATE DEFAULT NULL,
  p_end_date DATE DEFAULT NULL,
  p_service_name TEXT DEFAULT NULL
)
RETURNS TABLE (
  demand_date DATE,
  service_id UUID,
  service_name TEXT,
  location_key TEXT,
  booking_count BIGINT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_clean_service TEXT;
  v_service_stem TEXT;
  v_clean_loc TEXT;
BEGIN
  IF NOT (
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR public.is_welfare_admin()
  ) THEN
    RAISE EXCEPTION 'Unauthorized: Only administrators can access historical demand aggregations.';
  END IF;

  v_clean_service := NULLIF(TRIM(COALESCE(p_service_name, '')), '');
  IF v_clean_service IS NOT NULL AND LOWER(v_clean_service) IN ('all', 'all services', 'all trades') THEN
    v_clean_service := NULL;
  END IF;
  v_service_stem := CASE
    WHEN v_clean_service IS NOT NULL THEN LEFT(SPLIT_PART(LOWER(v_clean_service), ' ', 1), 5)
    ELSE NULL
  END;

  v_clean_loc := NULLIF(TRIM(COALESCE(p_location_key, '')), '');
  IF v_clean_loc IS NOT NULL AND LOWER(v_clean_loc) IN ('all', 'all areas', 'all locations', 'all federations') THEN
    v_clean_loc := NULL;
  END IF;

  RETURN QUERY
  SELECT
    COALESCE(b.scheduled_date, b.created_at::date) AS demand_date,
    b.service_id,
    COALESCE(s.name, 'General Service') AS service_name,
    COALESCE(
      NULLIF(TRIM(a.area), ''),
      NULLIF(TRIM(a.city), ''),
      NULLIF(TRIM(w.location_tag), ''),
      NULLIF(TRIM(w.city), ''),
      'All'
    ) AS location_key,
    COUNT(b.id) AS booking_count
  FROM public.bookings b
  LEFT JOIN public.services s ON s.id = b.service_id
  LEFT JOIN public.addresses a ON a.id = b.address_id
  LEFT JOIN public.workers w ON w.id = b.worker_id
  WHERE LOWER(COALESCE(b.status, 'pending')) NOT IN ('cancelled', 'rejected')
    AND (p_service_id IS NULL OR b.service_id = p_service_id)
    AND (
      v_clean_service IS NULL
      OR LOWER(COALESCE(s.name, '')) ILIKE '%' || LOWER(v_clean_service) || '%'
      OR (LENGTH(v_service_stem) >= 4 AND LOWER(COALESCE(s.name, '')) ILIKE '%' || v_service_stem || '%')
    )
    AND (
      v_clean_loc IS NULL
      OR COALESCE(a.area, a.city, w.location_tag, w.city, w.district, '') ILIKE '%' || v_clean_loc || '%'
    )
    AND (p_start_date IS NULL OR COALESCE(b.scheduled_date, b.created_at::date) >= p_start_date)
    AND (p_end_date IS NULL OR COALESCE(b.scheduled_date, b.created_at::date) <= p_end_date)
  GROUP BY
    COALESCE(b.scheduled_date, b.created_at::date),
    b.service_id,
    COALESCE(s.name, 'General Service'),
    COALESCE(
      NULLIF(TRIM(a.area), ''),
      NULLIF(TRIM(a.city), ''),
      NULLIF(TRIM(w.location_tag), ''),
      NULLIF(TRIM(w.city), ''),
      'All'
    )
  ORDER BY demand_date ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_historical_booking_demand(UUID, TEXT, DATE, DATE, TEXT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.save_demand_forecasts(
  p_forecasts JSONB
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_item JSONB;
  v_count INTEGER := 0;
BEGIN
  IF NOT (
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR public.is_welfare_admin()
  ) THEN
    RAISE EXCEPTION 'Unauthorized: Only administrators can persist forecast models.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_forecasts)
  LOOP
    INSERT INTO public.demand_forecasts (
      service_id,
      service_name,
      location_key,
      forecast_date,
      predicted_demand,
      lower_bound,
      upper_bound,
      model_version,
      horizon_days,
      data_source,
      metadata,
      generated_at
    ) VALUES (
      NULLIF(v_item->>'service_id', '')::uuid,
      v_item->>'service_name',
      COALESCE(v_item->>'location_key', 'All'),
      (v_item->>'forecast_date')::date,
      (v_item->>'predicted_demand')::numeric,
      (v_item->>'lower_bound')::numeric,
      (v_item->>'upper_bound')::numeric,
      COALESCE(v_item->>'model_version', 'demand_forecast_v1'),
      COALESCE((v_item->>'horizon_days')::integer, 7),
      'live',
      COALESCE(v_item->'metadata', '{}'::jsonb),
      COALESCE((v_item->>'generated_at')::timestamptz, NOW())
    )
    ON CONFLICT (service_id, location_key, forecast_date, model_version, data_source)
    DO UPDATE SET
      predicted_demand = EXCLUDED.predicted_demand,
      lower_bound = EXCLUDED.lower_bound,
      upper_bound = EXCLUDED.upper_bound,
      horizon_days = EXCLUDED.horizon_days,
      metadata = EXCLUDED.metadata,
      generated_at = EXCLUDED.generated_at,
      created_at = NOW();

    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$$;

GRANT EXECUTE ON FUNCTION public.save_demand_forecasts(JSONB) TO authenticated, service_role;

-- 3. Upgraded Real-Data FairMatch RPC (Strict Verified + Available Workers, Federation Service Trade Stem Matching, Audit Logging)
CREATE OR REPLACE FUNCTION public.fairmatch_recommend_workers(
  p_service_id UUID,
  p_customer_lat NUMERIC DEFAULT NULL,
  p_customer_lng NUMERIC DEFAULT NULL,
  p_weights JSONB DEFAULT NULL,
  p_limit INTEGER DEFAULT 10,
  p_algorithm TEXT DEFAULT 'fairmatch_v1'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $func$
DECLARE
  v_start_time TIMESTAMPTZ := clock_timestamp();
  v_w_skill NUMERIC := 0.35;
  v_w_dist NUMERIC := 0.20;
  v_w_avail NUMERIC := 0.15;
  v_w_rating NUMERIC := 0.10;
  v_w_exp NUMERIC := 0.10;
  v_w_fairness NUMERIC := 0.10;
  v_effective_weights JSONB;
  v_worker_list JSONB := '[]'::jsonb;
  v_top_worker_ids JSONB := '[]'::jsonb;
  v_candidate_count INTEGER := 0;
  v_service_name TEXT;
  v_service_stem TEXT;
  v_exec_ms INTEGER := 0;
BEGIN
  SELECT name INTO v_service_name FROM public.services WHERE id = p_service_id;
  v_service_name := TRIM(COALESCE(v_service_name, ''));
  v_service_stem := CASE
    WHEN v_service_name <> '' THEN LEFT(SPLIT_PART(LOWER(v_service_name), ' ', 1), 5)
    ELSE ''
  END;

  IF p_algorithm = 'nearest' THEN
    v_w_skill := 0.0; v_w_dist := 1.0; v_w_avail := 0.0;
    v_w_rating := 0.0; v_w_exp := 0.0; v_w_fairness := 0.0;
  ELSIF p_algorithm = 'highest_rated' THEN
    v_w_skill := 0.0; v_w_dist := 0.0; v_w_avail := 0.0;
    v_w_rating := 1.0; v_w_exp := 0.0; v_w_fairness := 0.0;
  ELSIF p_algorithm = 'rating_distance' THEN
    v_w_skill := 0.0; v_w_dist := 0.5; v_w_avail := 0.0;
    v_w_rating := 0.5; v_w_exp := 0.0; v_w_fairness := 0.0;
  ELSIF p_weights IS NOT NULL THEN
    v_w_skill := COALESCE((p_weights->>'skill')::numeric, v_w_skill);
    v_w_dist := COALESCE((p_weights->>'distance')::numeric, v_w_dist);
    v_w_avail := COALESCE((p_weights->>'availability')::numeric, v_w_avail);
    v_w_rating := COALESCE((p_weights->>'rating')::numeric, v_w_rating);
    v_w_exp := COALESCE((p_weights->>'experience')::numeric, v_w_exp);
    v_w_fairness := COALESCE((p_weights->>'fairness')::numeric, v_w_fairness);
  END IF;

  v_effective_weights := jsonb_build_object(
    'skill', v_w_skill,
    'distance', v_w_dist,
    'availability', v_w_avail,
    'rating', v_w_rating,
    'experience', v_w_exp,
    'fairness', v_w_fairness
  );

  WITH eligible_candidates AS (
    SELECT DISTINCT ON (w.id)
      w.id AS worker_id,
      u.full_name,
      u.avatar_url,
      COALESCE(w.rating, 0.0) AS rating,
      COALESCE(w.review_count, 0) AS review_count,
      COALESCE(w.completed_jobs, 0) AS completed_jobs,
      COALESCE(w.experience_years, 0) AS experience_years,
      COALESCE(NULLIF(TRIM(w.location_tag), ''), NULLIF(TRIM(w.city), ''), NULLIF(TRIM(w.district), ''), 'Cooperative Ward') AS location_tag,
      w.bio,
      w.federation_ref_id AS federation_id,
      w.service_areas,
      COALESCE(w.latitude, a.latitude) AS latitude,
      COALESCE(w.longitude, a.longitude) AS longitude,
      COALESCE(w.is_union_gold, false) AS is_union_gold,
      COALESCE(w.is_coop_master, false) AS is_coop_master,
      CASE
        WHEN p_customer_lat IS NOT NULL
         AND p_customer_lng IS NOT NULL
         AND COALESCE(w.latitude, a.latitude) IS NOT NULL
         AND COALESCE(w.longitude, a.longitude) IS NOT NULL
          THEN public.calculate_haversine_distance(
            p_customer_lat,
            p_customer_lng,
            COALESCE(w.latitude, a.latitude),
            COALESCE(w.longitude, a.longitude)
          )
        ELSE NULL
      END AS raw_distance_km,
      (
        p_customer_lat IS NOT NULL
        AND p_customer_lng IS NOT NULL
        AND COALESCE(w.latitude, a.latitude) IS NOT NULL
        AND COALESCE(w.longitude, a.longitude) IS NOT NULL
      ) AS has_coordinates,
      COALESCE((
        SELECT COUNT(*)::int
        FROM public.bookings b
        WHERE b.worker_id = w.id
          AND LOWER(COALESCE(b.status, '')) IN ('pending', 'accepted', 'confirmed', 'ontheway', 'on_the_way', 'arrived', 'inprogress', 'in_progress')
      ), 0) AS active_bookings_count,
      COALESCE((
        SELECT COUNT(*)::int
        FROM public.bookings b
        WHERE b.worker_id = w.id
          AND LOWER(COALESCE(b.status, '')) = 'completed'
          AND b.created_at >= (NOW() - INTERVAL '7 days')
      ), 0) AS recent_7d_bookings_count
    FROM public.workers w
    INNER JOIN public.users u ON u.id = w.id
    LEFT JOIN LATERAL (
      SELECT addr.latitude, addr.longitude
      FROM public.addresses addr
      WHERE addr.user_id = w.id
      ORDER BY addr.is_default DESC NULLS LAST, addr.created_at DESC
      LIMIT 1
    ) a ON TRUE
    LEFT JOIN public.worker_skills ws ON ws.worker_id = w.id AND ws.skill_id = p_service_id
    WHERE UPPER(COALESCE(w.worker_status, '')) IN ('ACTIVE', 'APPROVED')
      AND COALESCE(w.is_available, true) = true
      AND (
        ws.skill_id IS NOT NULL
        OR (v_service_name <> '' AND (
          LOWER(COALESCE(w.trade, '')) = LOWER(v_service_name)
          OR LOWER(COALESCE(w.primary_skill, '')) ILIKE '%' || LOWER(v_service_name) || '%'
          OR (LENGTH(v_service_stem) >= 4 AND (
            LOWER(COALESCE(w.trade, '')) ILIKE '%' || v_service_stem || '%'
            OR LOWER(COALESCE(w.primary_skill, '')) ILIKE '%' || v_service_stem || '%'
          ))
        ))
      )
  ),
  radius_filtered AS (
    SELECT * FROM eligible_candidates
    WHERE (NOT has_coordinates OR raw_distance_km <= 3.5)
  ),
  scored_candidates AS (
    SELECT
      c.*,
      ROUND(COALESCE(c.raw_distance_km, 0.0)::numeric, 2) AS distance_km,
      1.0::numeric AS skill_score,
      CASE
        WHEN c.has_coordinates THEN GREATEST(0.0, ROUND((1.0 - (c.raw_distance_km / 3.5))::numeric, 4))
        ELSE 0.5::numeric
      END AS distance_score,
      1.0::numeric AS availability_score,
      CASE
        WHEN c.review_count > 0 THEN GREATEST(0.0, LEAST(1.0, ROUND(((c.rating - 1.0) / 4.0)::numeric, 4)))
        ELSE 0.5::numeric
      END AS rating_score,
      GREATEST(0.0, LEAST(1.0, ROUND((c.experience_years::numeric / 10.0), 4))) AS experience_score,
      GREATEST(0.0, ROUND((1.0 - (LEAST(10.0, (c.active_bookings_count * 2.0 + c.recent_7d_bookings_count)::numeric) / 10.0))::numeric, 4)) AS fairness_score
    FROM radius_filtered c
  ),
  ranked_candidates AS (
    SELECT
      s.*,
      ROUND(
        (v_w_skill * s.skill_score +
         v_w_dist * s.distance_score +
         v_w_avail * s.availability_score +
         v_w_rating * s.rating_score +
         v_w_exp * s.experience_score +
         v_w_fairness * s.fairness_score)::numeric,
        4
      ) AS total_score,
      ARRAY_REMOVE(ARRAY[
        'Verified Guild Artisan',
        'Available Now',
        CASE WHEN s.has_coordinates AND s.raw_distance_km <= 3.5 THEN 'Within 3.5 km Ward' ELSE NULL END,
        CASE WHEN s.rating >= 4.5 AND s.review_count >= 1 THEN 'Top Rated'
             WHEN s.rating_score >= 0.6 THEN 'Good Rating' ELSE NULL END,
        CASE WHEN s.experience_years >= 6 THEN 'Experienced' ELSE NULL END,
        CASE WHEN s.fairness_score >= 0.7 THEN 'Cooperative Partner' ELSE NULL END
      ], NULL) AS explanation_tags
    FROM scored_candidates s
  )
  SELECT
    COUNT(*)::int,
    jsonb_agg(
      jsonb_build_object(
        'id', r.worker_id,
        'name', r.full_name,
        'avatar_url', r.avatar_url,
        'rating', r.rating,
        'review_count', r.review_count,
        'completed_jobs', r.completed_jobs,
        'experience_years', r.experience_years,
        'distance_km', r.distance_km,
        'has_coordinates', r.has_coordinates,
        'location_tag', r.location_tag,
        'bio', r.bio,
        'federation_id', r.federation_id,
        'service_areas', r.service_areas,
        'is_union_gold', r.is_union_gold,
        'is_coop_master', r.is_coop_master,
        'skill_score', r.skill_score,
        'distance_score', r.distance_score,
        'availability_score', r.availability_score,
        'rating_score', r.rating_score,
        'experience_score', r.experience_score,
        'fairness_score', r.fairness_score,
        'workload_score', r.fairness_score,
        'active_bookings', r.active_bookings_count,
        'recent_7d_bookings', r.recent_7d_bookings_count,
        'total_score', r.total_score,
        'explanation_tags', r.explanation_tags
      )
      ORDER BY
        r.total_score DESC,
        r.completed_jobs ASC,
        r.experience_years DESC,
        r.worker_id ASC
    )
  INTO v_candidate_count, v_worker_list
  FROM (
    SELECT * FROM ranked_candidates
    ORDER BY total_score DESC, completed_jobs ASC, experience_years DESC, worker_id ASC
    LIMIT p_limit
  ) r;

  v_worker_list := COALESCE(v_worker_list, '[]'::jsonb);
  v_candidate_count := COALESCE(v_candidate_count, 0);

  SELECT COALESCE(jsonb_agg(w->>'id'), '[]'::jsonb)
  INTO v_top_worker_ids
  FROM jsonb_array_elements(v_worker_list) w;

  v_exec_ms := (EXTRACT(EPOCH FROM (clock_timestamp() - v_start_time)) * 1000)::int;

  BEGIN
    INSERT INTO public.fairmatch_logs (
      requested_service_id,
      customer_id,
      algorithm_version,
      weights,
      candidate_count,
      top_worker_ids,
      execution_time_ms,
      created_at
    ) VALUES (
      p_service_id,
      auth.uid(),
      COALESCE(p_algorithm, 'fairmatch_v1'),
      v_effective_weights,
      v_candidate_count,
      v_top_worker_ids,
      v_exec_ms,
      NOW()
    );
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'success', true,
    'service_id', p_service_id,
    'service_name', v_service_name,
    'candidate_count', v_candidate_count,
    'execution_time_ms', v_exec_ms,
    'algorithm', COALESCE(p_algorithm, 'fairmatch_v1'),
    'weights', v_effective_weights,
    'workers', v_worker_list
  );
END;
$func$;

GRANT EXECUTE ON FUNCTION public.fairmatch_recommend_workers(UUID, NUMERIC, NUMERIC, JSONB, INTEGER, TEXT) TO authenticated, service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'fairmatch_logs'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.fairmatch_logs;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'demand_forecasts'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.demand_forecasts;
    END IF;
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';
