-- =============================================================================
-- Migration 112: Allow Sub Vendors to Add & Edit Inverter Data for Their Own Customers
-- =============================================================================
-- Enables active Sub Vendors (scoped strictly by public.is_sub_vendor_customer)
-- to:
--   1. SELECT / INSERT / UPDATE their own customers' records in public.pm_inverter_records
--   2. SELECT / INSERT manufacturer companies in public.pm_inverter_manufacturers (Add Company)
--   3. SELECT / INSERT inverter serial photos in public.customer_documents
--   4. Call public.check_pm_inverter_serial_duplicate() (returns exists boolean ONLY, no other customer PII)
-- Admin retains full access & DELETE rights; Sales Persons & Viewers remain blocked.
-- =============================================================================

-- 1. public.pm_inverter_records RLS
DROP POLICY IF EXISTS "PM Inverter select by Admin and Office Staff" ON public.pm_inverter_records;
DROP POLICY IF EXISTS "PM Inverter insert by Admin and Staff" ON public.pm_inverter_records;
DROP POLICY IF EXISTS "PM Inverter update by Admin and Staff" ON public.pm_inverter_records;

CREATE POLICY "PM Inverter select by Admin and Office Staff"
  ON public.pm_inverter_records FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sub_vendor())
      AND NOT (SELECT public.is_sales_person())
    )
    OR (
      (SELECT public.is_sub_vendor())
      AND public.is_sub_vendor_customer(customer_id, consumer_no)
    )
  );

CREATE POLICY "PM Inverter insert by Admin and Staff"
  ON public.pm_inverter_records FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.can_manage_pm_inverter())
    OR (
      (SELECT public.is_sub_vendor())
      AND (SELECT public.get_sub_vendor_id()) IS NOT NULL
      AND public.is_sub_vendor_customer(customer_id, consumer_no)
    )
  );

CREATE POLICY "PM Inverter update by Admin and Staff"
  ON public.pm_inverter_records FOR UPDATE
  TO authenticated
  USING (
    (SELECT public.can_manage_pm_inverter())
    OR (
      (SELECT public.is_sub_vendor())
      AND (SELECT public.get_sub_vendor_id()) IS NOT NULL
      AND public.is_sub_vendor_customer(customer_id, consumer_no)
    )
  )
  WITH CHECK (
    (SELECT public.can_manage_pm_inverter())
    OR (
      (SELECT public.is_sub_vendor())
      AND (SELECT public.get_sub_vendor_id()) IS NOT NULL
      AND public.is_sub_vendor_customer(customer_id, consumer_no)
    )
  );

-- 2. public.pm_inverter_manufacturers RLS
DROP POLICY IF EXISTS "PM Inverter manufacturers select" ON public.pm_inverter_manufacturers;
DROP POLICY IF EXISTS "PM Inverter manufacturers insert" ON public.pm_inverter_manufacturers;

CREATE POLICY "PM Inverter manufacturers select"
  ON public.pm_inverter_manufacturers FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_admin())
    OR (
      (SELECT public.is_active_user())
      AND NOT (SELECT public.is_sales_person())
    )
    OR (SELECT public.is_sub_vendor())
  );

CREATE POLICY "PM Inverter manufacturers insert"
  ON public.pm_inverter_manufacturers FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.can_manage_pm_inverter())
    OR (
      (SELECT public.is_sub_vendor())
      AND (SELECT public.get_sub_vendor_id()) IS NOT NULL
    )
  );

-- 3. public.customer_documents: Sub Vendor SELECT/INSERT for own pm_inverter serial photos
DROP POLICY IF EXISTS "Sub vendors select own inverter photos" ON public.customer_documents;
DROP POLICY IF EXISTS "Sub vendors insert own inverter photos" ON public.customer_documents;

CREATE POLICY "Sub vendors select own inverter photos"
  ON public.customer_documents FOR SELECT
  TO authenticated
  USING (
    (SELECT public.is_sub_vendor())
    AND COALESCE(module_tag, '') = 'pm_inverter'
    AND document_type = 'Inverter Serial Photo'
    AND public.is_sub_vendor_customer(customer_id, consumer_no)
  );

CREATE POLICY "Sub vendors insert own inverter photos"
  ON public.customer_documents FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.is_sub_vendor())
    AND (SELECT public.get_sub_vendor_id()) IS NOT NULL
    AND COALESCE(module_tag, '') = 'pm_inverter'
    AND document_type = 'Inverter Serial Photo'
    AND public.is_sub_vendor_customer(customer_id, consumer_no)
  );

-- 4. Duplicate Serial Checker RPC: allow active Sub Vendors (redacted: no customer PII shown)
CREATE OR REPLACE FUNCTION public.check_pm_inverter_serial_duplicate(
  p_serial_no text,
  p_exclude_customer_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_norm text;
  v_caller_is_admin boolean := false;
  v_caller_allowed boolean := false;
  v_match RECORD;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT
    (lower(coalesce(role, '')) IN ('admin', 'super_admin', 'owner')),
    (is_active = true AND lower(coalesce(role, '')) NOT IN ('sub_vendor', 'vendor', 'sales', 'sales_person'))
  INTO v_caller_is_admin, v_caller_allowed
  FROM public.profiles
  WHERE id = auth.uid();

  IF NOT coalesce(v_caller_allowed, false) THEN
    v_caller_allowed := coalesce((SELECT public.is_sub_vendor()), false);
  END IF;

  IF NOT coalesce(v_caller_allowed, false) THEN
    RAISE EXCEPTION 'Permission denied';
  END IF;

  v_norm := upper(regexp_replace(btrim(coalesce(p_serial_no, '')), '\s+', '', 'g'));
  IF v_norm = '' THEN
    RETURN jsonb_build_object('exists', false, 'is_admin', coalesce(v_caller_is_admin, false));
  END IF;

  SELECT
    r.customer_id,
    r.consumer_no,
    r.customer_name,
    r.village_name,
    r.manufacturer_name,
    r.serial_number
  INTO v_match
  FROM public.pm_inverter_records r
  WHERE r.is_active = true
    AND r.normalized_serial_no = v_norm
    AND (p_exclude_customer_id IS NULL OR r.customer_id <> p_exclude_customer_id)
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('exists', false, 'is_admin', coalesce(v_caller_is_admin, false));
  END IF;

  IF coalesce(v_caller_is_admin, false) THEN
    RETURN jsonb_build_object(
      'exists', true,
      'is_admin', true,
      'existing_customer_id', v_match.customer_id,
      'existing_customer_name', v_match.customer_name,
      'existing_consumer_no', v_match.consumer_no,
      'existing_village', coalesce(v_match.village_name, ''),
      'existing_manufacturer', v_match.manufacturer_name,
      'existing_serial_number', v_match.serial_number
    );
  END IF;

  -- Non-admin staff & Sub Vendors see duplicate error WITHOUT another customer's PII
  RETURN jsonb_build_object(
    'exists', true,
    'is_admin', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.check_pm_inverter_serial_duplicate(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_pm_inverter_serial_duplicate(text, uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
