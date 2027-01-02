-- ==============================================================================
-- Migration 127: Honor Staff Granular Permissions for Inverter Data Management
-- ==============================================================================
-- Ensures any active Staff member whom Admin granted pm_inverter, pm_surya_ghar,
-- or installation edit permissions can upload/edit Inverter Data in addition to
-- standard Office Staff, Admins, and Data Collectors.
-- ==============================================================================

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
          AND jsonb_typeof(p.permissions->'pm_inverter') = 'array'
          AND EXISTS (
            SELECT 1
            FROM jsonb_array_elements_text(p.permissions->'pm_inverter') AS act(val)
            WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
          )
        )
        OR (
          lower(coalesce(p.role::text, '')) NOT IN ('sub_vendor', 'vendor', 'sales', 'sales_person', 'viewer', 'inverter_data', 'inverter_collector', 'inverter_staff')
          AND (
            (
              jsonb_typeof(p.permissions->'pm_inverter') = 'array'
              AND EXISTS (
                SELECT 1
                FROM jsonb_array_elements_text(p.permissions->'pm_inverter') AS act(val)
                WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
              )
            )
            OR (
              jsonb_typeof(p.permissions->'pm_surya_ghar') = 'array'
              AND EXISTS (
                SELECT 1
                FROM jsonb_array_elements_text(p.permissions->'pm_surya_ghar') AS act(val)
                WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
              )
            )
            OR (
              jsonb_typeof(p.permissions->'installation') = 'array'
              AND EXISTS (
                SELECT 1
                FROM jsonb_array_elements_text(p.permissions->'installation') AS act(val)
                WHERE lower(act.val) IN ('create', 'edit', 'update', '*')
              )
            )
          )
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_manage_pm_inverter() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_manage_pm_inverter() TO authenticated;

-- Also backfill village_city for the remaining 7 Excel-sheet customers
-- (`My_Applications_List_(30).xlsx`) whose address lacked a village name so
-- all 287 Excel collection sites appear in Data Collection & Village reports.
UPDATE public.consumer_records
SET village_city = CASE
      WHEN regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09402%'
        OR regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09413%' THEN 'Shirpur'
      WHEN regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09658%' THEN 'Nardana'
      WHEN regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09651%' THEN 'Shindkheda'
      WHEN regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '11001%' THEN 'Jalgaon'
      ELSE village_city
    END,
    updated_at = NOW()
WHERE inverter_collection_required = true
  AND deleted = false
  AND is_merged = false
  AND COALESCE(NULLIF(TRIM(village_city), ''), '') = ''
  AND (
    regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09402%'
    OR regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09413%'
    OR regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09658%'
    OR regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '09651%'
    OR regexp_replace(consumer_no, '[^0-9]', '', 'g') LIKE '11001%'
  );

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
    SELECT v_branch_id, x.name, true
    FROM (VALUES ('Shirpur'), ('Nardana'), ('Shindkheda'), ('Jalgaon')) AS x(name)
    WHERE NOT EXISTS (
      SELECT 1
      FROM public.villages v
      WHERE lower(trim(v.name)) = lower(trim(x.name))
    );
  END IF;
END $$;

INSERT INTO public.data_collector_village_access (user_id, village_id)
SELECT p.id, v.id
FROM public.profiles p
CROSS JOIN public.villages v
WHERE lower(coalesce(p.role::text, '')) IN ('inverter_data', 'inverter_collector', 'inverter_staff')
  AND p.is_active = true
  AND v.is_active = true
  AND lower(trim(v.name)) IN ('shirpur', 'nardana', 'shindkheda', 'jalgaon')
ON CONFLICT (user_id, village_id) DO NOTHING;

-- Set expected_total_sites for every village from active Excel-sheet customer
-- counts (`inverter_collection_required = true`) so Sites Pending / GPS Pending
-- show actual counts instead of "Not Available".
UPDATE public.villages v
SET expected_total_sites = COALESCE(counts.excel_cnt, 0),
    updated_at = NOW()
FROM (
  SELECT
    v2.id,
    COUNT(cr.id) FILTER (
      WHERE cr.deleted = false
        AND cr.is_merged = false
        AND cr.inverter_collection_required = true
    )::int AS excel_cnt
  FROM public.villages v2
  LEFT JOIN public.consumer_records cr
    ON lower(trim(cr.village_city)) = lower(trim(v2.name))
  GROUP BY v2.id
) counts
WHERE v.id = counts.id
  AND v.expected_total_sites IS DISTINCT FROM counts.excel_cnt;

NOTIFY pgrst, 'reload schema';
