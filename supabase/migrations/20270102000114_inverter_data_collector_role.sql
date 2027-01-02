-- =============================================================================
-- Migration 114: Dedicated Inverter Data Collector Role (inverter_data)
-- =============================================================================
-- Adds:
--   1. public.is_inverter_collector() helper
--   2. Grants inverter_data / inverter_collector / inverter_staff full manage rights
--      in public.can_manage_pm_inverter() (add/edit pm_inverter_records & Add Company)
--   3. Read-only access on public.pm_surya_ghar_registrations so Village & Capacity resolve
--   4. Excludes inverter_data from editing consumer_records or accessing invoices/followups/issues
-- =============================================================================

-- 1. Role helper
CREATE OR REPLACE FUNCTION public.is_inverter_collector()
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
      AND lower(coalesce(p.role::text, '')) IN ('inverter_data', 'inverter_collector', 'inverter_staff')
  );
$$;

REVOKE ALL ON FUNCTION public.is_inverter_collector() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_inverter_collector() TO authenticated;

-- 2. Include inverter_data in can_manage_pm_inverter()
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
      AND lower(coalesce(p.role::text, '')) IN (
        'admin',
        'super_admin',
        'owner',
        'staff',
        'office_staff',
        'manager',
        'operator',
        'inverter_data',
        'inverter_collector',
        'inverter_staff'
      )
  );
$$;

REVOKE ALL ON FUNCTION public.can_manage_pm_inverter() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_manage_pm_inverter() TO authenticated;

-- 3. Read-only village/capacity lookup in pm_surya_ghar_registrations
DROP POLICY IF EXISTS "Inverter collectors view pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Inverter collectors view pm_surya_ghar_registrations"
  ON public.pm_surya_ghar_registrations FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_inverter_collector())
    AND is_active = true
  );

-- 4. Keep consumer_records read-only for inverter_data (cannot insert/update consumer_records)
DROP POLICY IF EXISTS "Staff can insert consumer_records" ON public.consumer_records;
CREATE POLICY "Staff can insert consumer_records"
  ON public.consumer_records FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
    )
  );

DROP POLICY IF EXISTS "Staff can update consumer_records" ON public.consumer_records;
CREATE POLICY "Staff can update consumer_records"
  ON public.consumer_records FOR UPDATE
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.can_delete_records())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
      AND deleted = false
    )
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
      AND deleted = false
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.can_delete_records())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
      AND deleted = true
    )
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
      AND deleted = false
    )
  );

-- 5. Restrict non-inverter workflow tables from inverter_data at DB level
DROP POLICY IF EXISTS "Staff manage customer_invoices" ON public.customer_invoices;
CREATE POLICY "Staff manage customer_invoices"
  ON public.customer_invoices FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
      AND NOT (SELECT public.is_inverter_collector())
    )
  );

DROP POLICY IF EXISTS "Staff manage customer_followups" ON public.customer_followups;
CREATE POLICY "Staff manage customer_followups"
  ON public.customer_followups FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  );

DROP POLICY IF EXISTS "Staff manage customer_issues" ON public.customer_issues;
CREATE POLICY "Staff manage customer_issues"
  ON public.customer_issues FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  );

DROP POLICY IF EXISTS "Staff manage customer_issue_history" ON public.customer_issue_history;
CREATE POLICY "Staff manage customer_issue_history"
  ON public.customer_issue_history FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  );

DROP POLICY IF EXISTS "Staff manage customer_misc_actions" ON public.customer_misc_actions;
CREATE POLICY "Staff manage customer_misc_actions"
  ON public.customer_misc_actions FOR ALL
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  )
  WITH CHECK (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_inverter_collector())
    )
  );

NOTIFY pgrst, 'reload schema';
