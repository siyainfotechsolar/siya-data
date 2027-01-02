-- =============================================================================
-- Migration 120: Enforce Data Collector Module Permissions (Site GPS & Inverter)
-- =============================================================================
-- Ensures Data Collector accounts (inverter_data / inverter_collector /
-- inverter_staff) created or managed in Admin Login Manager respect granular
-- profiles.permissions JSONB for both 'site_gps' and 'pm_inverter' writes.
-- =============================================================================

CREATE OR REPLACE FUNCTION public.can_manage_pm_inverter()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = (SELECT auth.uid())
      AND p.is_active = true
      AND (
        lower(coalesce(p.role::text, '')) IN (
          'admin',
          'super_admin',
          'owner',
          'staff',
          'office_staff',
          'manager',
          'operator'
        )
        OR (
          lower(coalesce(p.role::text, '')) IN (
            'inverter_data',
            'inverter_collector',
            'inverter_staff'
          )
          AND (
            jsonb_typeof(p.permissions->'pm_inverter') = 'array'
            AND EXISTS (
              SELECT 1
              FROM jsonb_array_elements_text(p.permissions->'pm_inverter') AS act(val)
              WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
            )
          )
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_manage_pm_inverter() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_manage_pm_inverter() TO authenticated;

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
    'admin',
    'super_admin',
    'owner',
    'staff',
    'office_staff',
    'manager',
    'operator',
    'installation_staff',
    'loan_staff',
    'accounts'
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

NOTIFY pgrst, 'reload schema';
