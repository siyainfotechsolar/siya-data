-- ==============================================================================
-- Migration 126: Lock Existing Customer Details + Backfill Villages for All Sites
-- ==============================================================================
-- Addresses:
--   1. Prevents Data Collectors from modifying existing customer details
--      (name, mobile, consumer_no, village_city, address) via upsert RPC.
--   2. Fixes 'nradana' typo -> 'Nardana' in public.villages.
--   3. Backfills consumer_records.village_city from existing verified addresses
--      so all ~360+ SIYA ONE sites appear accurately in Village-wise Reports
--      and Data Collector dashboards instead of only 18 rows.
--   4. Syncs extracted villages into public.villages and links them for data01.
-- ==============================================================================

-- 1. Fix 'nradana' typo cleanly in public.villages
DO $$
DECLARE
  v_typo_id UUID;
  v_good_id UUID;
BEGIN
  SELECT id INTO v_typo_id
  FROM public.villages
  WHERE lower(trim(name)) = 'nradana'
  LIMIT 1;

  SELECT id INTO v_good_id
  FROM public.villages
  WHERE lower(trim(name)) = 'nardana'
  LIMIT 1;

  IF v_typo_id IS NOT NULL THEN
    IF v_good_id IS NULL THEN
      UPDATE public.villages
      SET name = 'Nardana', updated_at = now()
      WHERE id = v_typo_id;
    ELSE
      INSERT INTO public.data_collector_village_access (user_id, village_id, assigned_by)
      SELECT user_id, v_good_id, assigned_by
      FROM public.data_collector_village_access
      WHERE village_id = v_typo_id
      ON CONFLICT (user_id, village_id) DO NOTHING;

      DELETE FROM public.data_collector_village_access WHERE village_id = v_typo_id;
      UPDATE public.pm_surya_ghar_registrations
      SET village_id = v_good_id, village_name = 'Nardana'
      WHERE village_id = v_typo_id;
      DELETE FROM public.villages WHERE id = v_typo_id;
    END IF;
  END IF;
END $$;

-- 2. Backfill consumer_records.village_city where NULL/empty using existing address
UPDATE public.consumer_records
SET village_city = CASE
  WHEN regexp_replace(lower(coalesce(address, '')), '\s+', '', 'g') ~ '(nardana|naradana|nardane|naradhana|nradana|saibabacolony|watertank)' THEN 'Nardana'
  WHEN lower(coalesce(address, '')) ~ '(betawad|betavad|kailas\s*nagar|saipark)' THEN 'Betawad'
  WHEN lower(coalesce(address, '')) ~ '(jatod|jatoda)' THEN 'Jatode'
  WHEN lower(coalesce(address, '')) ~ '(pimpra)' THEN 'Pimprad'
  WHEN lower(coalesce(address, '')) ~ '(chimthan)' THEN 'Chimthane'
  WHEN lower(coalesce(address, '')) ~ '\mpatan\M' THEN 'Patan'
  WHEN lower(coalesce(address, '')) ~ '(sulwad|sulawad)' THEN 'Sulwade'
  WHEN lower(coalesce(address, '')) ~ '(dhandar)' THEN 'Dhandarne'
  WHEN lower(coalesce(address, '')) ~ '(kalamsar)' THEN 'Kalamsare'
  WHEN lower(coalesce(address, '')) ~ '(kalambu)' THEN 'Kalambu'
  WHEN lower(coalesce(address, '')) ~ '(ajand)' THEN 'Ajande'
  WHEN lower(coalesce(address, '')) ~ '(ghodasga)' THEN 'Ghodasgaon'
  WHEN lower(coalesce(address, '')) ~ '(mudawad|mudavad)' THEN 'Mudawad'
  WHEN lower(coalesce(address, '')) ~ '\mhol\M' THEN 'Hol'
  WHEN lower(coalesce(address, '')) ~ '(pasht)' THEN 'Pashte'
  WHEN lower(coalesce(address, '')) ~ '(bhilal)' THEN 'Bhilali'
  WHEN lower(coalesce(address, '')) ~ '(varshi)' THEN 'Varshi'
  WHEN lower(coalesce(address, '')) ~ '(khurd)' THEN 'Khurde'
  WHEN lower(coalesce(address, '')) ~ '(nyhalod|nyahalod)' THEN 'Nyhalod'
  WHEN lower(coalesce(address, '')) ~ '(mohadi)' THEN 'Mohadi'
  WHEN lower(coalesce(address, '')) ~ '(mandal)' THEN 'Mandal'
  WHEN lower(coalesce(address, '')) ~ '(piloda)' THEN 'Piloda'
  WHEN lower(coalesce(address, '')) ~ '(bramhane)' THEN 'Bramhane'
  WHEN lower(coalesce(address, '')) ~ '(melane\s*road)' AND regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09657%' THEN 'Jatode'
  WHEN lower(coalesce(address, '')) ~ '(melane\s*road|h\.?no\.?\s*1661|h\.?no\.?\s*1134)' AND regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09658%' THEN 'Nardana'
  WHEN regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09659%' THEN 'Pimprad'
  WHEN regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09703%' THEN 'Betawad'
  WHEN regexp_replace(lower(coalesce(address, '')), '\s+', '', 'g') ~ '(shirpur|shriramnagar|gajananmaharajcolony)' THEN 'Shirpur'
  WHEN lower(coalesce(address, '')) ~ '(shindkhed|shindakh|sindkhed|shindhkhed)' THEN 'Shindkheda'
  WHEN regexp_replace(lower(coalesce(address, '')), '\s+', '', 'g') ~ '(chopda)' THEN 'Chopda'
  WHEN lower(coalesce(address, '')) ~ '(amalner)' THEN 'Amalner'
  WHEN lower(coalesce(address, '')) ~ '(jalgaon)' THEN 'Jalgaon'
  WHEN lower(coalesce(address, '')) ~ '\mdhule\M' THEN 'Dhule'
  ELSE village_city
END
WHERE deleted = false
  AND is_merged = false
  AND COALESCE(NULLIF(TRIM(village_city), ''), '') = ''
  AND COALESCE(NULLIF(TRIM(address), ''), '') <> '';

-- Sync village_city = 'Nardana' where previous entry had typo 'nradana'
UPDATE public.consumer_records
SET village_city = 'Nardana'
WHERE deleted = false
  AND lower(trim(coalesce(village_city, ''))) = 'nradana';

-- 3. Insert all active customer villages into public.villages (under default branch)
DO $$
DECLARE
  v_branch_id UUID;
BEGIN
  SELECT id INTO v_branch_id
  FROM public.branches
  WHERE is_active = true
  ORDER BY CASE WHEN lower(trim(name)) = 'betawad' THEN 0 ELSE 1 END, created_at ASC
  LIMIT 1;

  IF v_branch_id IS NOT NULL THEN
    INSERT INTO public.villages (branch_id, name, is_active)
    SELECT DISTINCT
      v_branch_id,
      TRIM(cr.village_city),
      true
    FROM public.consumer_records cr
    WHERE cr.deleted = false
      AND cr.is_merged = false
      AND NULLIF(TRIM(cr.village_city), '') IS NOT NULL
      AND NOT EXISTS (
        SELECT 1
        FROM public.villages v
        WHERE lower(trim(v.name)) = lower(trim(cr.village_city))
      );
  END IF;
END $$;

-- 4. Grant data01 access to all active villages so all real sites appear cleanly
-- (Admin can still restrict any collector to specific villages at any time)
INSERT INTO public.data_collector_village_access (user_id, village_id)
SELECT p.id, v.id
FROM public.profiles p
CROSS JOIN public.villages v
WHERE p.employee_id = 'data01'
  AND p.role = 'inverter_data'
  AND v.is_active = true
ON CONFLICT (user_id, village_id) DO NOTHING;

-- 5. Lock existing customer profile fields inside public.upsert_data_collector_site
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
  v_is_collector BOOLEAN := false;
  v_village_name TEXT;
  v_existing_row public.consumer_records%ROWTYPE;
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

  v_is_collector := v_role IN ('inverter_data', 'inverter_collector', 'inverter_staff');

  IF v_role IN ('admin', 'super_admin', 'owner', 'staff', 'office_staff', 'manager', 'operator') THEN
    v_allowed := true;
  ELSIF v_is_collector THEN
    v_allowed := (
      (
        jsonb_typeof(v_perms->'site_gps') = 'array'
        AND EXISTS (
          SELECT 1
          FROM jsonb_array_elements_text(v_perms->'site_gps') AS act(val)
          WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
        )
      )
      OR (
        jsonb_typeof(v_perms->'pm_inverter') = 'array'
        AND EXISTS (
          SELECT 1
          FROM jsonb_array_elements_text(v_perms->'pm_inverter') AS act(val)
          WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
        )
      )
    );
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Permission denied: site collection edit access is disabled.';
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

  -- EXISTING CUSTOMER: Lock Name, Mobile, Consumer No, Village & Address!
  -- Only GPS coordinates, system capacity, and collection metadata can be saved.
  IF p_existing_customer_id IS NOT NULL THEN
    SELECT * INTO v_existing_row
    FROM public.consumer_records
    WHERE id = p_existing_customer_id
      AND deleted = false
    LIMIT 1;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Existing customer record not found.';
    END IF;

    IF v_is_collector AND NULLIF(TRIM(coalesce(v_existing_row.village_city, '')), '') IS NOT NULL THEN
      IF NOT public.data_collector_can_access_village(NULL, v_existing_row.village_city) THEN
        RAISE EXCEPTION 'Permission denied: village % is not assigned to your account.', v_existing_row.village_city;
      END IF;
    END IF;

    IF v_has_gps AND v_is_collector AND NOT (
      jsonb_typeof(v_perms->'site_gps') = 'array'
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(v_perms->'site_gps') AS act(val)
        WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
      )
    ) THEN
      RAISE EXCEPTION 'Permission denied: Site GPS edit access is disabled for your account.';
    END IF;

    UPDATE public.consumer_records
    SET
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

    INSERT INTO public.audit_logs (
      record_id, consumer_no, action, field_name, old_value, new_value, changed_by, source, created_at
    ) VALUES (
      v_row.id, v_row.consumer_no, 'UPDATE', 'Data Collector Site (GPS/Capacity)', NULL,
      CASE WHEN v_has_gps THEN to_char(p_latitude, 'FM990.000000') || ', ' || to_char(p_longitude, 'FM990.000000') ELSE 'Collection Saved' END,
      v_uid, 'Data Collector', now()
    );

    RETURN to_jsonb(v_row);
  END IF;

  -- NEW CUSTOMER ENTRY: Validate Village + Customer Details + Duplicate Consumer No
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

  SELECT name INTO v_dup_name
  FROM public.consumer_records
  WHERE deleted = false
    AND is_merged = false
    AND regexp_replace(upper(trim(consumer_no)), '[^A-Z0-9]', '', 'g') = v_norm_cno
  LIMIT 1;

  IF v_dup_name IS NOT NULL THEN
    RAISE EXCEPTION 'Duplicate customer blocked: Consumer Number % already exists (%). Open the existing site record to capture GPS/Inverter.', v_clean_cno, v_dup_name;
  END IF;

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

  RETURN to_jsonb(v_row);
END;
$$;

REVOKE ALL ON FUNCTION public.upsert_data_collector_site(TEXT, TEXT, TEXT, UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.upsert_data_collector_site(TEXT, TEXT, TEXT, UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TEXT, UUID, TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
