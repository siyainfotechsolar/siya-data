-- ============================================================================
-- Migration: 20261204000064_sub_vendor_android_rls_and_login_fix.sql
-- Purpose:
--   1. Prevent Sub-Vendors from accessing non-assigned `consumer_records` or
--      modifying `company_bank_accounts`.
--   2. Drop duplicate/legacy permissive RLS policies on `vendor_customer_payments`
--      and `vendor_gst_recoveries`, scoping reads strictly via `get_sub_vendor_id()`.
--   3. Provide `public.get_or_link_my_sub_vendor()` SECURITY DEFINER RPC so
--      authenticated Sub-Vendor Android logins reliably resolve and self-link
--      (only when `auth_user_id IS NULL`) without RLS blocking fallback lookups.
--   4. Add missing Sub-Vendor financial tables to `supabase_realtime` publication.
-- ============================================================================

-- 1. Tighten `consumer_records` Staff policies so Sub-Vendors only see their
--    own active assigned consumer_records via "Sub-vendors can view assigned consumer records".
DROP POLICY IF EXISTS "Staff can view consumer_records" ON public.consumer_records;
CREATE POLICY "Staff can view consumer_records" ON public.consumer_records
FOR SELECT TO authenticated
USING (
  (SELECT public.is_admin())
  OR (
    (SELECT public.is_active_user())
    AND NOT (SELECT public.is_sub_vendor())
    AND deleted = false
  )
);

DROP POLICY IF EXISTS "Staff can update consumer_records" ON public.consumer_records;
CREATE POLICY "Staff can update consumer_records" ON public.consumer_records
FOR UPDATE TO authenticated
USING (
  (SELECT public.is_admin())
  OR (
    NOT (SELECT public.is_sub_vendor())
    AND (
      ((SELECT public.can_delete_records()) AND deleted = false)
      OR ((SELECT public.is_active_user()) AND deleted = false)
    )
  )
)
WITH CHECK (
  (SELECT public.is_admin())
  OR (
    NOT (SELECT public.is_sub_vendor())
    AND (
      ((SELECT public.can_delete_records()) AND deleted = true)
      OR ((SELECT public.is_active_user()) AND deleted = false)
    )
  )
);

DROP POLICY IF EXISTS "Staff can insert consumer_records" ON public.consumer_records;
CREATE POLICY "Staff can insert consumer_records" ON public.consumer_records
FOR INSERT TO authenticated
WITH CHECK (
  (SELECT public.is_admin())
  OR (
    (SELECT public.is_active_user())
    AND NOT (SELECT public.is_sub_vendor())
  )
);

-- 2. Lock down `company_bank_accounts` writes strictly to Admin/Owner roles
--    and block anonymous reads (only if table exists in target DB).
DO $$
BEGIN
  IF to_regclass('public.company_bank_accounts') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "Authenticated users can manage bank_accounts" ON public.company_bank_accounts';
    EXECUTE 'DROP POLICY IF EXISTS "Anon users can view bank_accounts" ON public.company_bank_accounts';
    EXECUTE 'DROP POLICY IF EXISTS "Authenticated users can view bank_accounts" ON public.company_bank_accounts';
    EXECUTE 'DROP POLICY IF EXISTS "Authenticated users can view active bank accounts" ON public.company_bank_accounts';
    EXECUTE 'DROP POLICY IF EXISTS "Admins can manage company bank accounts" ON public.company_bank_accounts';

    EXECUTE '
      CREATE POLICY "Authenticated users can view active bank accounts"
        ON public.company_bank_accounts FOR SELECT TO authenticated
        USING (is_active = true OR (SELECT public.is_admin()))
    ';

    EXECUTE '
      CREATE POLICY "Admins can manage company bank accounts"
        ON public.company_bank_accounts FOR ALL TO authenticated
        USING ((SELECT public.is_admin()))
        WITH CHECK ((SELECT public.is_admin()))
    ';
  ELSE
    RAISE NOTICE 'Skipping company_bank_accounts RLS: table does not exist yet.';
  END IF;
END $$;

-- 3. Remove legacy duplicate RLS policies and tighten Sub-Vendor scoping
DO $$
BEGIN
  IF to_regclass('public.vendor_customer_payments') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "Sub-vendors view their own customer payments" ON public.vendor_customer_payments';
    EXECUTE 'DROP POLICY IF EXISTS "Sub-vendors can view own customer payments" ON public.vendor_customer_payments';
    EXECUTE '
      CREATE POLICY "Sub-vendors can view own customer payments"
        ON public.vendor_customer_payments FOR SELECT TO authenticated
        USING (
          (SELECT public.is_sub_vendor())
          AND vendor_id = (SELECT public.get_sub_vendor_id())
        )
    ';
  END IF;

  IF to_regclass('public.vendor_gst_recoveries') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "Sub-vendors view their own approved gst recoveries" ON public.vendor_gst_recoveries';
    EXECUTE 'DROP POLICY IF EXISTS "Sub vendors can view own GST recoveries" ON public.vendor_gst_recoveries';
    EXECUTE '
      CREATE POLICY "Sub vendors can view own GST recoveries"
        ON public.vendor_gst_recoveries FOR SELECT TO authenticated
        USING (
          recovery_status IN (''Approved'', ''Collected'')
          AND vendor_id = (SELECT public.get_sub_vendor_id())
        )
    ';
  END IF;
END $$;

-- 4. SECURITY DEFINER Sub-Vendor login resolution & safe auto-link
CREATE OR REPLACE FUNCTION public.get_or_link_my_sub_vendor()
RETURNS SETOF public.sub_vendors
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_email TEXT;
  v_mobile TEXT;
  v_norm_mobile TEXT;
  v_matched_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;

  -- Priority 1: Already linked by auth_user_id
  SELECT sv.id INTO v_matched_id
  FROM public.sub_vendors sv
  WHERE sv.auth_user_id = v_uid
  ORDER BY sv.is_active DESC, sv.created_at DESC
  LIMIT 1;

  -- Priority 2: Unlinked row matching authenticated email (case-insensitive)
  IF v_matched_id IS NULL THEN
    SELECT LOWER(TRIM(COALESCE(u.email, '')))
      INTO v_email
    FROM auth.users u
    WHERE u.id = v_uid;

    IF COALESCE(v_email, '') <> '' THEN
      SELECT sv.id INTO v_matched_id
      FROM public.sub_vendors sv
      WHERE sv.auth_user_id IS NULL
        AND LOWER(TRIM(COALESCE(sv.email, ''))) = v_email
      ORDER BY sv.is_active DESC, sv.created_at DESC
      LIMIT 1;
    END IF;
  END IF;

  -- Priority 3: Unlinked row matching normalized 10-digit mobile from profiles
  IF v_matched_id IS NULL THEN
    SELECT TRIM(COALESCE(p.mobile, ''))
      INTO v_mobile
    FROM public.profiles p
    WHERE p.id = v_uid;

    v_norm_mobile := RIGHT(REGEXP_REPLACE(COALESCE(v_mobile, ''), '[^0-9]', '', 'g'), 10);
    IF LENGTH(v_norm_mobile) = 10 THEN
      SELECT sv.id INTO v_matched_id
      FROM public.sub_vendors sv
      WHERE sv.auth_user_id IS NULL
        AND RIGHT(REGEXP_REPLACE(COALESCE(sv.mobile, ''), '[^0-9]', '', 'g'), 10) = v_norm_mobile
      ORDER BY sv.is_active DESC, sv.created_at DESC
      LIMIT 1;
    END IF;
  END IF;

  IF v_matched_id IS NOT NULL THEN
    UPDATE public.sub_vendors
    SET
      auth_user_id = COALESCE(auth_user_id, v_uid),
      last_login_at = NOW(),
      updated_at = NOW()
    WHERE id = v_matched_id;

    RETURN QUERY
    SELECT * FROM public.sub_vendors WHERE id = v_matched_id;
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_or_link_my_sub_vendor() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_or_link_my_sub_vendor() TO authenticated;

-- 5. Add remaining Sub-Vendor financial tables to Realtime publication
DO $$
DECLARE
  v_tbl TEXT;
BEGIN
  FOREACH v_tbl IN ARRAY ARRAY[
    'vendor_material_transactions',
    'vendor_payouts',
    'vendor_gst_recoveries',
    'vendor_customer_payments',
    'sub_vendors',
    'sub_vendor_material_outward_items',
    'sub_vendor_query_messages',
    'sub_vendor_transaction_audit'
  ]
  LOOP
    IF to_regclass(format('public.%I', v_tbl)) IS NOT NULL
       AND NOT EXISTS (
         SELECT 1 FROM pg_publication_tables
         WHERE pubname = 'supabase_realtime'
           AND schemaname = 'public'
           AND tablename = v_tbl
       ) THEN
      BEGIN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_tbl);
      EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'Realtime publication notice for %: %', v_tbl, SQLERRM;
      END;
    END IF;
  END LOOP;
END $$;
