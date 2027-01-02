-- =============================================================================
-- Migration 119: Data Collector Safe GPS Save RPC & Module Permissions Update
-- =============================================================================
-- Adds public.save_customer_site_gps() SECURITY DEFINER RPC so authorized staff
-- and Data Collectors (inverter_data) can save verified site GPS coordinates
-- without opening raw UPDATE permissions on consumer_records financial/stage columns.
-- =============================================================================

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
  v_allowed boolean := false;
  v_actor_name text := 'Staff';
  v_clean_source text;
  v_old_coords text;
  v_new_coords text;
  v_row public.consumer_records%ROWTYPE;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT
    (
      is_active = true
      AND lower(coalesce(role::text, '')) IN (
        'admin',
        'super_admin',
        'owner',
        'staff',
        'office_staff',
        'manager',
        'operator',
        'installation_staff',
        'loan_staff',
        'accounts',
        'inverter_data',
        'inverter_collector',
        'inverter_staff'
      )
    ),
    COALESCE(NULLIF(TRIM(full_name), ''), NULLIF(TRIM(email), ''), 'Staff')
  INTO v_allowed, v_actor_name
  FROM public.profiles
  WHERE id = v_uid
  LIMIT 1;

  IF NOT COALESCE(v_allowed, false) THEN
    RAISE EXCEPTION 'Permission denied: your account cannot update site GPS location.';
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
    END
  INTO v_old_coords
  FROM public.consumer_records
  WHERE id = p_customer_id AND deleted = false;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Customer record not found.';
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

-- Include site_gps in data01 profile permissions cleanly
UPDATE public.profiles
SET
  full_name = 'Data Collector',
  permissions = '{"pm_inverter": ["view", "create", "edit"], "site_gps": ["view", "create", "edit"]}'::jsonb,
  updated_at = now()
WHERE employee_id = 'data01'
  AND role = 'inverter_data';

NOTIFY pgrst, 'reload schema';
