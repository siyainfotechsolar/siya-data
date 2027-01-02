-- =============================================================================
-- Migration 110: SIYA ONE - PM Surya Ghar Inverter Data Upload Module
-- =============================================================================
-- Creates:
--   1. public.pm_inverter_records (linked 1:1 per active completed consumer_record)
--   2. Unique database indexes on customer_id & normalized_serial_no (prevents duplicates at DB level)
--   3. Role-based RLS (Admin & active non-viewer Office Staff; blocked for Sub Vendor / Sales / Viewer)
--   4. public.check_pm_inverter_serial_duplicate() RPC (returns existing customer details ONLY to Admin)
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.pm_inverter_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL REFERENCES public.consumer_records(id) ON DELETE CASCADE,
  consumer_no text NOT NULL,
  customer_name text NOT NULL,
  village_name text,
  system_capacity text,
  manufacturer_name text NOT NULL,
  serial_number text NOT NULL,
  normalized_serial_no text GENERATED ALWAYS AS (
    upper(regexp_replace(btrim(serial_number), '\s+', '', 'g'))
  ) STORED,
  photo_storage_path text NOT NULL,
  photo_file_name text NOT NULL,
  photo_file_url text,
  remarks text,
  is_active boolean NOT NULL DEFAULT true,
  uploaded_by uuid REFERENCES auth.users(id),
  uploaded_by_name text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES auth.users(id),
  updated_by_name text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_pm_inverter_manufacturer_nonempty CHECK (btrim(manufacturer_name) <> ''),
  CONSTRAINT chk_pm_inverter_serial_nonempty CHECK (btrim(serial_number) <> ''),
  CONSTRAINT chk_pm_inverter_photo_nonempty CHECK (btrim(photo_storage_path) <> '')
);

-- One active inverter record per completed customer
CREATE UNIQUE INDEX IF NOT EXISTS uq_pm_inverter_customer_id
  ON public.pm_inverter_records (customer_id)
  WHERE is_active = true;

-- Global unique normalized serial number across active records
CREATE UNIQUE INDEX IF NOT EXISTS uq_pm_inverter_norm_serial
  ON public.pm_inverter_records (normalized_serial_no)
  WHERE is_active = true AND btrim(normalized_serial_no) <> '';

CREATE INDEX IF NOT EXISTS idx_pm_inverter_updated_at
  ON public.pm_inverter_records (updated_at DESC)
  WHERE is_active = true;

-- Helper: true when caller is Admin or active Office Staff with add/edit rights
-- (excludes sub_vendor, vendor, sales, sales_person, and viewer)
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
    WHERE p.id = auth.uid()
      AND p.is_active = true
      AND lower(coalesce(p.role, '')) IN ('admin', 'super_admin', 'owner', 'staff', 'office_staff', 'manager', 'operator')
  );
$$;

REVOKE ALL ON FUNCTION public.can_manage_pm_inverter() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_manage_pm_inverter() TO authenticated;

-- RLS Policies
ALTER TABLE public.pm_inverter_records ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "PM Inverter select by Admin and Office Staff" ON public.pm_inverter_records;
DROP POLICY IF EXISTS "PM Inverter insert by Admin and Staff" ON public.pm_inverter_records;
DROP POLICY IF EXISTS "PM Inverter update by Admin and Staff" ON public.pm_inverter_records;
DROP POLICY IF EXISTS "PM Inverter delete by Admin" ON public.pm_inverter_records;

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
  );

CREATE POLICY "PM Inverter insert by Admin and Staff"
  ON public.pm_inverter_records FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT public.can_manage_pm_inverter()));

CREATE POLICY "PM Inverter update by Admin and Staff"
  ON public.pm_inverter_records FOR UPDATE
  TO authenticated
  USING ((SELECT public.can_manage_pm_inverter()))
  WITH CHECK ((SELECT public.can_manage_pm_inverter()));

CREATE POLICY "PM Inverter delete by Admin"
  ON public.pm_inverter_records FOR DELETE
  TO authenticated
  USING ((SELECT public.is_admin()));

-- Privacy-safe duplicate serial checker:
-- Always validates uniqueness; reveals existing customer details ONLY when caller is Admin.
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
    RAISE EXCEPTION 'Permission denied';
  END IF;

  v_norm := upper(regexp_replace(btrim(coalesce(p_serial_no, '')), '\s+', '', 'g'));
  IF v_norm = '' THEN
    RETURN jsonb_build_object('exists', false, 'is_admin', v_caller_is_admin);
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
    RETURN jsonb_build_object('exists', false, 'is_admin', v_caller_is_admin);
  END IF;

  IF v_caller_is_admin THEN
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

  -- Non-admin staff must see duplicate error WITHOUT another customer's details
  RETURN jsonb_build_object(
    'exists', true,
    'is_admin', false
  );
END;
$$;

REVOKE ALL ON FUNCTION public.check_pm_inverter_serial_duplicate(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_pm_inverter_serial_duplicate(text, uuid) TO authenticated;
