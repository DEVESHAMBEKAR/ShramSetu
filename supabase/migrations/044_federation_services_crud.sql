-- Migration 044: Add federation scoping columns and CRUD admin RLS to public.services
ALTER TABLE public.services
    ADD COLUMN IF NOT EXISTS federation_id UUID REFERENCES public.federations(id) ON UPDATE CASCADE ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS federation_name TEXT;

CREATE INDEX IF NOT EXISTS idx_services_federation_id ON public.services(federation_id);

CREATE OR REPLACE FUNCTION public.is_service_manager()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    public.auth_user_role() IN ('ADMIN', 'SUPER_ADMIN', 'FEDERATION_ADMIN')
    OR EXISTS (
      SELECT 1 FROM public.admin_federation_scope s
      WHERE s.user_id = auth.uid() AND s.is_active = true
    );
$$;

DROP POLICY IF EXISTS "Authenticated users can view services" ON public.services;
CREATE POLICY "Authenticated users can view services"
    ON public.services FOR SELECT
    TO authenticated
    USING (
        is_active = true
        OR public.is_service_manager()
    );

DROP POLICY IF EXISTS "Admins can manage services" ON public.services;
CREATE POLICY "Admins can manage services"
    ON public.services FOR ALL
    TO authenticated
    USING (public.is_service_manager())
    WITH CHECK (public.is_service_manager());

NOTIFY pgrst, 'reload schema';
