-- ==============================================================================
-- Migration 122: SIYA ONE – Data Collector & Village-wise Site Management
-- ==============================================================================
-- Reuses existing public.villages, public.profiles, public.consumer_records,
-- public.pm_surya_ghar_registrations, and public.audit_logs tables.
-- Adds:
--   1. public.villages.expected_total_sites (nullable; NULL => "Not Available")
--   2. public.data_collector_village_access (collector <-> village assignments)
--   3. public.consumer_records.data_collected_at / data_collector_id / data_collector_name
--   4. RLS policies for Data Collectors to view assigned villages & active collectors
--   5. public.admin_set_data_collector_villages(...) RPC
--   6. public.upsert_data_collector_site(...) RPC with Consumer No duplicate check
--   7. Updated public.save_customer_site_gps(...) enforcing village assignment
--      and stamping data_collected_at / data_collector_id / data_collector_name
-- ==============================================================================

-- 1. Optional known Total Sites per village (NULL => Not Available in reports)
ALTER TABLE public.villages
  ADD COLUMN IF NOT EXISTS expected_total_sites INTEGER
    CHECK (expected_total_sites IS NULL OR expected_total_sites >= 0);

-- 2. Collector <-> Village Assignment Table
CREATE TABLE IF NOT EXISTS public.data_collector_village_access (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  village_id UUID NOT NULL REFERENCES public.villages(id) ON DELETE CASCADE,
  assigned_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
  UNIQUE (user_id, village_id)
);

CREATE INDEX IF NOT EXISTS idx_dcva_user_id
  ON public.data_collector_village_access (user_id);
CREATE INDEX IF NOT EXISTS idx_dcva_village_id
  ON public.data_collector_village_access (village_id);

ALTER TABLE public.data_collector_village_access ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage data_collector_village_access" ON public.data_collector_village_access;
CREATE POLICY "Admins manage data_collector_village_access"
ON public.data_collector_village_access
FOR ALL
TO authenticated
USING ((SELECT public.is_admin()))
WITH CHECK ((SELECT public.is_admin()));

DROP POLICY IF EXISTS "Collectors view own data_collector_village_access" ON public.data_collector_village_access;
CREATE POLICY "Collectors view own data_collector_village_access"
ON public.data_collector_village_access
FOR SELECT
TO authenticated
USING (user_id = (SELECT auth.uid()));

-- Ensure Data Collectors & Staff can read villages & branches for dropdowns/reports
DROP POLICY IF EXISTS "Data collectors read villages" ON public.villages;
CREATE POLICY "Data collectors read villages"
ON public.villages
FOR SELECT
TO authenticated
USING ((SELECT public.is_active_user()));

DROP POLICY IF EXISTS "Data collectors read branches" ON public.branches;
CREATE POLICY "Data collectors read branches"
ON public.branches
FOR SELECT
TO authenticated
USING ((SELECT public.is_active_user()));

-- 3. Collection attribution columns on consumer_records
ALTER TABLE public.consumer_records
  ADD COLUMN IF NOT EXISTS data_collected_at TIMESTAMPTZ NULL,
  ADD COLUMN IF NOT EXISTS data_collector_id UUID NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS data_collector_name TEXT NULL;

CREATE INDEX IF NOT EXISTS idx_consumer_records_data_collector_id
  ON public.consumer_records (data_collector_id)
  WHERE deleted = false;

CREATE INDEX IF NOT EXISTS idx_consumer_records_data_collected_at
  ON public.consumer_records (data_collected_at)
  WHERE deleted = false AND data_collected_at IS NOT NULL;

-- 4. Village access helper for Data Collectors
CREATE OR REPLACE FUNCTION public.data_collector_can_access_village(
  p_village_id UUID DEFAULT NULL,
  p_village_name TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID;
  v_role TEXT := '';
  v_active BOOLEAN := false;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  SELECT
    coalesce(is_active, false),
    lower(coalesce(role::text, ''))
  INTO v_active, v_role
  FROM public.profiles
  WHERE id = v_uid
  LIMIT 1;

  IF NOT v_active THEN
    RETURN false;
  END IF;

  IF v_role IN (
    'admin', 'super_admin', 'owner', 'staff', 'office_staff',
    'manager', 'operator', 'installation_staff', 'loan_staff', 'accounts'
  ) THEN
    RETURN true;
  END IF;

  IF v_role NOT IN ('inverter_data', 'inverter_collector', 'inverter_staff') THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.data_collector_village_access dca
    JOIN public.villages v ON v.id = dca.village_id
    WHERE dca.user_id = v_uid
      AND v.is_active = true
      AND (
        (p_village_id IS NOT NULL AND v.id = p_village_id)
        OR (
          NULLIF(TRIM(coalesce(p_village_name, '')), '') IS NOT NULL
          AND lower(trim(v.name)) = lower(trim(p_village_name))
        )
      )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.data_collector_can_access_village(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.data_collector_can_access_village(UUID, TEXT) TO authenticated;

-- 5. Admin RPC: Replace Data Collector's assigned villages atomically
CREATE OR REPLACE FUNCTION public.admin_set_data_collector_villages(
  p_user_id UUID,
  p_village_ids UUID[]
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_caller_uid UUID;
  v_vid UUID;
BEGIN
  v_caller_uid := auth.uid();
  IF v_caller_uid IS NULL OR NOT (SELECT public.is_admin()) THEN
    RAISE EXCEPTION 'Unauthorized: Only active administrators can assign villages.';
  END IF;

  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'User ID is required.';
  END IF;

  DELETE FROM public.data_collector_village_access
  WHERE user_id = p_user_id;

  IF p_village_ids IS NOT NULL THEN
    FOREACH v_vid IN ARRAY p_village_ids
    LOOP
      IF v_vid IS NOT NULL THEN
        INSERT INTO public.data_collector_village_access (user_id, village_id, assigned_by)
        VALUES (p_user_id, v_vid, v_caller_uid)
        ON CONFLICT (user_id, village_id) DO NOTHING;
      END IF;
    END LOOP;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_data_collector_villages(UUID, UUID[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_data_collector_villages(UUID, UUID[]) TO authenticated;

-- 6. Admin RPC: Set/Update expected total sites for a village (NULL => Not Available)
CREATE OR REPLACE FUNCTION public.admin_set_village_expected_sites(
  p_village_id UUID,
  p_expected_total_sites INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_row public.villages%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT (SELECT public.is_admin()) THEN
    RAISE EXCEPTION 'Unauthorized: Only active administrators can update village total sites.';
  END IF;

  IF p_expected_total_sites IS NOT NULL AND p_expected_total_sites < 0 THEN
    RAISE EXCEPTION 'Total sites cannot be negative.';
  END IF;

  UPDATE public.villages
  SET
    expected_total_sites = p_expected_total_sites,
    updated_at = now()
  WHERE id = p_village_id
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Village not found.';
  END IF;

  RETURN to_jsonb(v_row);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_village_expected_sites(UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_village_expected_sites(UUID, INTEGER) TO authenticated;

-- 7. Data Collector / Admin RPC: Create or Update Collected Customer Site
CREATE OR REPLACE FUNCTION public.upsert_data_collector_site(
  p_name TEXT,
  p_mobile TEXT,
  p_consumer_no TEXT,
  p_village_id UUID,
  p_address TEXT DEFAULT NULL,
  p_latitude DOUBLE PRECISION DEFAULT NULL,
  p_longitude DOUBLE PRECISION DEFAULT NULL,
  p_accuracy_meters DOUBLE PRECISION DEFAULT NULL,
  p_gps_source TEXT DEFAULT 'gps',
  p_existing_customer_id UUID DEFAULT NULL,
  p_system_capacity TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID;
  v_is_active BOOLEAN := false;
  v_role TEXT := '';
  v_perms JSONB := '{}'::jsonb;
  v_actor_name TEXT := 'Collector';
  v_allowed BOOLEAN := false;
  v_village_name TEXT;
  v_clean_name TEXT;
  v_clean_mobile TEXT;
  v_clean_cno TEXT;
  v_norm_cno TEXT;
  v_dup_name TEXT;
  v_has_gps BOOLEAN := false;
  v_clean_gps_source TEXT := 'gps';
  v_row public.consumer_records%ROWTYPE;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT
    coalesce(is_active, false),
    lower(coalesce(role::text, '')),
    coalesce(permissions, '{}'::jsonb),
    COALESCE(NULLIF(TRIM(full_name), ''), NULLIF(TRIM(email), ''), 'Collector')
  INTO v_is_active, v_role, v_perms, v_actor_name
  FROM public.profiles
  WHERE id = v_uid
  LIMIT 1;

  IF NOT v_is_active THEN
    RAISE EXCEPTION 'Permission denied: account is inactive.';
  END IF;

  IF v_role IN ('admin', 'super_admin', 'owner', 'staff', 'office_staff', 'manager', 'operator') THEN
    v_allowed := true;
  ELSIF v_role IN ('inverter_data', 'inverter_collector', 'inverter_staff') THEN
    v_allowed := (
      jsonb_typeof(v_perms->'site_gps') = 'array'
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(v_perms->'site_gps') AS act(val)
        WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
      )
    );
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Permission denied: site collection edit access is disabled.';
  END IF;

  SELECT name INTO v_village_name
  FROM public.villages
  WHERE id = p_village_id AND is_active = true
  LIMIT 1;

  IF v_village_name IS NULL THEN
    RAISE EXCEPTION 'Selected village was not found or is inactive.';
  END IF;

  IF NOT public.data_collector_can_access_village(p_village_id, v_village_name) THEN
    RAISE EXCEPTION 'Permission denied: village % is not assigned to your account.', v_village_name;
  END IF;

  v_clean_name := TRIM(coalesce(p_name, ''));
  v_clean_mobile := TRIM(coalesce(p_mobile, ''));
  v_clean_cno := TRIM(coalesce(p_consumer_no, ''));
  v_norm_cno := regexp_replace(upper(v_clean_cno), '[^A-Z0-9]', '', 'g');

  IF v_clean_name = '' THEN
    RAISE EXCEPTION 'Customer Name is required.';
  END IF;
  IF length(regexp_replace(v_clean_mobile, '[^0-9]', '', 'g')) < 10 THEN
    RAISE EXCEPTION 'Valid 10-digit Mobile Number is required.';
  END IF;
  IF v_norm_cno = '' THEN
    RAISE EXCEPTION 'Consumer Number is required.';
  END IF;

  -- Prevent duplicate customer entries by Consumer Number
  SELECT name INTO v_dup_name
  FROM public.consumer_records
  WHERE deleted = false
    AND is_merged = false
    AND id IS DISTINCT FROM p_existing_customer_id
    AND regexp_replace(upper(trim(consumer_no)), '[^A-Z0-9]', '', 'g') = v_norm_cno
  LIMIT 1;

  IF v_dup_name IS NOT NULL THEN
    RAISE EXCEPTION 'Duplicate customer blocked: Consumer Number % already exists (%). Open the existing site record to update it.', v_clean_cno, v_dup_name;
  END IF;

  v_has_gps := (p_latitude IS NOT NULL AND p_longitude IS NOT NULL);
  IF (p_latitude IS NOT NULL AND p_longitude IS NULL) OR (p_latitude IS NULL AND p_longitude IS NOT NULL) THEN
    RAISE EXCEPTION 'Both Latitude and Longitude are required when saving GPS coordinates.';
  END IF;

  IF v_has_gps THEN
    IF p_latitude < -90 OR p_latitude > 90 OR p_longitude < -180 OR p_longitude > 180 OR (p_latitude = 0 AND p_longitude = 0) THEN
      RAISE EXCEPTION 'Invalid GPS coordinates.';
    END IF;
    v_clean_gps_source := CASE WHEN lower(trim(coalesce(p_gps_source, 'gps'))) = 'manual' THEN 'manual' ELSE 'gps' END;
    IF v_clean_gps_source = 'gps' AND p_accuracy_meters IS NOT NULL AND (p_accuracy_meters <= 0 OR p_accuracy_meters > 150) THEN
      RAISE EXCEPTION 'GPS accuracy (±% m) is too low. Capture again outside or enter manual coordinates.', round(p_accuracy_meters);
    END IF;
  END IF;

  IF p_existing_customer_id IS NOT NULL THEN
    UPDATE public.consumer_records
    SET
      name = v_clean_name,
      mobile = v_clean_mobile,
      consumer_no = v_clean_cno,
      village_city = v_village_name,
      address = NULLIF(TRIM(coalesce(p_address, '')), ''),
      system_capacity = COALESCE(NULLIF(TRIM(coalesce(p_system_capacity, '')), ''), system_capacity),
      data_collected_at = COALESCE(data_collected_at, now()),
      data_collector_id = COALESCE(data_collector_id, v_uid),
      data_collector_name = COALESCE(NULLIF(TRIM(data_collector_name), ''), v_actor_name),
      site_latitude = CASE WHEN v_has_gps THEN p_latitude ELSE site_latitude END,
      site_longitude = CASE WHEN v_has_gps THEN p_longitude ELSE site_longitude END,
      site_gps_accuracy_meters = CASE WHEN v_has_gps THEN p_accuracy_meters ELSE site_gps_accuracy_meters END,
      site_gps_source = CASE WHEN v_has_gps THEN v_clean_gps_source ELSE site_gps_source END,
      site_gps_captured_at = CASE WHEN v_has_gps THEN now() ELSE site_gps_captured_at END,
      site_gps_captured_by = CASE WHEN v_has_gps THEN v_uid ELSE site_gps_captured_by END,
      site_gps_captured_by_name = CASE WHEN v_has_gps THEN v_actor_name ELSE site_gps_captured_by_name END,
      updated_at = now(),
      updated_by = v_uid
    WHERE id = p_existing_customer_id
      AND deleted = false
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Existing customer record not found.';
    END IF;

    INSERT INTO public.audit_logs (
      record_id, consumer_no, action, field_name, old_value, new_value, changed_by, source, created_at
    ) VALUES (
      v_row.id, v_row.consumer_no, 'UPDATE', 'Data Collector Site', NULL,
      v_clean_name || ' (' || v_village_name || ')', v_uid, 'Data Collector', now()
    );
  ELSE
    INSERT INTO public.consumer_records (
      consumer_no,
      name,
      mobile,
      address,
      village_city,
      system_capacity,
      status,
      site_type,
      installation_status,
      data_collected_at,
      data_collector_id,
      data_collector_name,
      site_latitude,
      site_longitude,
      site_gps_accuracy_meters,
      site_gps_source,
      site_gps_captured_at,
      site_gps_captured_by,
      site_gps_captured_by_name,
      created_by,
      updated_by
    ) VALUES (
      v_clean_cno,
      v_clean_name,
      v_clean_mobile,
      NULLIF(TRIM(coalesce(p_address, '')), ''),
      v_village_name,
      NULLIF(TRIM(coalesce(p_system_capacity, '')), ''),
      'Pending',
      'Subsidy',
      'Not Started',
      now(),
      v_uid,
      v_actor_name,
      CASE WHEN v_has_gps THEN p_latitude ELSE NULL END,
      CASE WHEN v_has_gps THEN p_longitude ELSE NULL END,
      CASE WHEN v_has_gps THEN p_accuracy_meters ELSE NULL END,
      CASE WHEN v_has_gps THEN v_clean_gps_source ELSE NULL END,
      CASE WHEN v_has_gps THEN now() ELSE NULL END,
      CASE WHEN v_has_gps THEN v_uid ELSE NULL END,
      CASE WHEN v_has_gps THEN v_actor_name ELSE NULL END,
      v_uid,
      v_uid
    )
    RETURNING * INTO v_row;

    INSERT INTO public.audit_logs (
      record_id, consumer_no, action, field_name, old_value, new_value, changed_by, source, created_at
    ) VALUES (
      v_row.id, v_row.consumer_no, 'INSERT', 'Data Collector Site', NULL,
      v_clean_name || ' (' || v_village_name || ')', v_uid, 'Data Collector', now()
    );
  END IF;

  RETURN to_jsonb(v_row);
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_data_collector_site(TEXT, TEXT, TEXT, UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.upsert_data_collector_site(TEXT, TEXT, TEXT, UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, UUID, TEXT) TO authenticated;

-- 8. Enhance save_customer_site_gps() to stamp collection attribution & verify village scope
CREATE OR REPLACE FUNCTION public.save_customer_site_gps(
  p_customer_id uuid,
  p_latitude double precision,
  p_longitude double precision,
  p_accuracy_meters double precision DEFAULT NULL,
  p_source text DEFAULT 'gps'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid;
  v_role text := '';
  v_is_active boolean := false;
  v_perms jsonb := '{}'::jsonb;
  v_allowed boolean := false;
  v_actor_name text := 'Staff';
  v_clean_source text;
  v_old_coords text;
  v_new_coords text;
  v_rec_village text;
  v_row public.consumer_records%ROWTYPE;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT
    coalesce(is_active, false),
    lower(coalesce(role::text, '')),
    coalesce(permissions, '{}'::jsonb),
    COALESCE(NULLIF(TRIM(full_name), ''), NULLIF(TRIM(email), ''), 'Staff')
  INTO v_is_active, v_role, v_perms, v_actor_name
  FROM public.profiles
  WHERE id = v_uid
  LIMIT 1;

  IF NOT v_is_active THEN
    RAISE EXCEPTION 'Permission denied: account is inactive.';
  END IF;

  IF v_role IN (
    'admin', 'super_admin', 'owner', 'staff', 'office_staff',
    'manager', 'operator', 'installation_staff', 'loan_staff', 'accounts'
  ) THEN
    v_allowed := true;
  ELSIF v_role IN ('inverter_data', 'inverter_collector', 'inverter_staff') THEN
    v_allowed := (
      jsonb_typeof(v_perms->'site_gps') = 'array'
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(v_perms->'site_gps') AS act(val)
        WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
      )
    );
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Permission denied: Site GPS edit access is disabled for your account.';
  END IF;

  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude < -90 OR p_latitude > 90
     OR p_longitude < -180 OR p_longitude > 180
     OR (p_latitude = 0 AND p_longitude = 0) THEN
    RAISE EXCEPTION 'Invalid GPS coordinates.';
  END IF;

  v_clean_source := CASE WHEN lower(trim(coalesce(p_source, 'gps'))) = 'manual' THEN 'manual' ELSE 'gps' END;
  IF v_clean_source = 'gps' AND p_accuracy_meters IS NOT NULL AND (p_accuracy_meters <= 0 OR p_accuracy_meters > 150) THEN
    RAISE EXCEPTION 'GPS accuracy (±% m) is too low. Please move to an open area and capture again or use manual selection.', round(p_accuracy_meters);
  END IF;

  SELECT
    CASE
      WHEN site_latitude IS NOT NULL AND site_longitude IS NOT NULL
      THEN to_char(site_latitude, 'FM990.000000') || ', ' || to_char(site_longitude, 'FM990.000000')
      ELSE NULL
    END,
    COALESCE(
      NULLIF(TRIM(village_city), ''),
      (SELECT NULLIF(TRIM(r.village_name), '')
       FROM public.pm_surya_ghar_registrations r
       WHERE r.customer_id = consumer_records.id AND r.is_active = true
       LIMIT 1),
      ''
    )
  INTO v_old_coords, v_rec_village
  FROM public.consumer_records
  WHERE id = p_customer_id AND deleted = false;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Customer record not found.';
  END IF;

  IF v_role IN ('inverter_data', 'inverter_collector', 'inverter_staff')
     AND NULLIF(TRIM(coalesce(v_rec_village, '')), '') IS NOT NULL
     AND NOT public.data_collector_can_access_village(NULL, v_rec_village) THEN
    RAISE EXCEPTION 'Permission denied: village % is not assigned to your Data Collector account.', v_rec_village;
  END IF;

  UPDATE public.consumer_records
  SET
    site_latitude = p_latitude,
    site_longitude = p_longitude,
    site_gps_accuracy_meters = p_accuracy_meters,
    site_gps_source = v_clean_source,
    site_gps_captured_at = now(),
    site_gps_captured_by = v_uid,
    site_gps_captured_by_name = v_actor_name,
    data_collected_at = COALESCE(data_collected_at, now()),
    data_collector_id = COALESCE(data_collector_id, v_uid),
    data_collector_name = COALESCE(NULLIF(TRIM(data_collector_name), ''), v_actor_name),
    updated_at = now(),
    updated_by = v_uid
  WHERE id = p_customer_id
    AND deleted = false
  RETURNING * INTO v_row;

  v_new_coords := to_char(p_latitude, 'FM990.000000') || ', ' || to_char(p_longitude, 'FM990.000000') || ' (' || v_clean_source || ')';

  INSERT INTO public.audit_logs (
    record_id,
    consumer_no,
    action,
    field_name,
    old_value,
    new_value,
    changed_by,
    source,
    created_at
  ) VALUES (
    v_row.id,
    v_row.consumer_no,
    'UPDATE',
    'Site GPS Location',
    v_old_coords,
    v_new_coords,
    v_uid,
    'SIYA ONE App',
    now()
  );

  RETURN to_jsonb(v_row);
END;
$$;

REVOKE ALL ON FUNCTION public.save_customer_site_gps(uuid, double precision, double precision, double precision, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_customer_site_gps(uuid, double precision, double precision, double precision, text) TO authenticated;

NOTIFY pgrst, 'reload schema';
