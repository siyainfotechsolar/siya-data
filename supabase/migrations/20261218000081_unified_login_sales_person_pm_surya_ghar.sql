-- ==============================================================================
-- Migration 081: SIYA ONE – Unified Login & PM Surya Ghar Lead Management
-- ==============================================================================
-- Covers:
--   1. Sales Person lead ownership (sales_person_id, sales_person_name, source_type)
--   2. 'On Hold' status support + Sales Person workflow & document guards
--   3. Strict RLS isolation for BOTH Sub Vendors AND Sales Persons (own leads only)
--   4. Unified Login ID (employee_id / Mobile / Vendor Code / Email) resolution
--      + super_admin/owner permission inside admin_create_staff_user & admin_set_user_password
--   5. Sub-Vendor & Sales Person branch quick-add village authorization + notifications
-- ==============================================================================

-- 1. Schema enhancements for Sales Person ownership & 'On Hold' status
ALTER TABLE public.pm_surya_ghar_registrations
    ADD COLUMN IF NOT EXISTS sales_person_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS sales_person_name TEXT,
    ADD COLUMN IF NOT EXISTS lead_date DATE DEFAULT CURRENT_DATE;

ALTER TABLE public.pm_surya_ghar_registrations
    DROP CONSTRAINT IF EXISTS pm_surya_ghar_registrations_source_type_check;
ALTER TABLE public.pm_surya_ghar_registrations
    ADD CONSTRAINT pm_surya_ghar_registrations_source_type_check
    CHECK (source_type IN ('Office', 'Sales Person', 'Sub Vendor'));

ALTER TABLE public.pm_surya_ghar_registrations
    DROP CONSTRAINT IF EXISTS pm_surya_ghar_registrations_registration_status_check;
ALTER TABLE public.pm_surya_ghar_registrations
    ADD CONSTRAINT pm_surya_ghar_registrations_registration_status_check
    CHECK (registration_status IN (
        'Documents Pending',
        'Documents Received',
        'Documents Complete',
        'Waiting for Portal',
        'Ready for Registration',
        'Registration In Progress',
        'Registered Successfully',
        'Registered',
        'Correction Required',
        'On Hold',
        'Registration Failed',
        'Registration Rejected'
    ));

CREATE INDEX IF NOT EXISTS idx_pm_reg_sales_person_id
    ON public.pm_surya_ghar_registrations (sales_person_id)
    WHERE is_active = true AND sales_person_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_employee_id_lower_uniq
    ON public.profiles (LOWER(TRIM(employee_id)))
    WHERE employee_id IS NOT NULL AND TRIM(employee_id) <> '';

-- 2. Role Helper: active Sales Person check
CREATE OR REPLACE FUNCTION public.is_sales_person()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.profiles p
        WHERE p.id = (SELECT auth.uid())
          AND LOWER(COALESCE(p.role::TEXT, '')) IN ('sales', 'sales_person')
          AND p.is_active = true
          AND LOWER(COALESCE(p.status, 'Active')) = 'active'
    );
$$;

REVOKE ALL ON FUNCTION public.is_sales_person() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_sales_person() TO authenticated;

-- 3. Unified Login Resolver: Email / Login ID (employee_id) / Vendor Code / Mobile
DROP FUNCTION IF EXISTS public.resolve_login_email(TEXT);
CREATE OR REPLACE FUNCTION public.resolve_login_email(
    p_identifier TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
STABLE
AS $$
DECLARE
    v_clean TEXT;
    v_alpha TEXT;
    v_digits TEXT;
    v_resolved_email TEXT;
BEGIN
    v_clean := TRIM(COALESCE(p_identifier, ''));
    IF v_clean = '' THEN
        RETURN NULL;
    END IF;

    IF POSITION('@' IN v_clean) > 0 THEN
        RETURN LOWER(v_clean);
    END IF;

    v_alpha := REGEXP_REPLACE(UPPER(v_clean), '[^A-Z0-9]', '', 'g');
    v_digits := REGEXP_REPLACE(v_clean, '[^0-9]', '', 'g');

    -- Priority 1: Exact Login ID / Employee ID in public.profiles
    SELECT COALESCE(NULLIF(LOWER(TRIM(au.email)), ''), NULLIF(LOWER(TRIM(p.email)), ''))
    INTO v_resolved_email
    FROM public.profiles p
    LEFT JOIN auth.users au ON au.id = p.id
    WHERE NULLIF(TRIM(COALESCE(p.employee_id, '')), '') IS NOT NULL
      AND (
          UPPER(TRIM(p.employee_id)) = UPPER(v_clean)
          OR (v_alpha <> '' AND REGEXP_REPLACE(UPPER(p.employee_id), '[^A-Z0-9]', '', 'g') = v_alpha)
      )
    ORDER BY p.is_active DESC, p.created_at DESC
    LIMIT 1;

    IF v_resolved_email IS NOT NULL AND TRIM(v_resolved_email) <> '' THEN
        RETURN LOWER(TRIM(v_resolved_email));
    END IF;

    -- Priority 2: Sub-Vendor by Vendor Code or Mobile Number
    SELECT COALESCE(
        NULLIF(LOWER(TRIM(au.email)), ''),
        NULLIF(LOWER(TRIM(sv.email)), ''),
        LOWER(REGEXP_REPLACE(COALESCE(sv.mobile, ''), '[^0-9a-zA-Z]', '', 'g')) || '@vendor.siyasolar.com'
    )
    INTO v_resolved_email
    FROM public.sub_vendors sv
    LEFT JOIN auth.users au ON au.id = sv.auth_user_id
    WHERE UPPER(TRIM(COALESCE(sv.vendor_code, ''))) = UPPER(v_clean)
       OR (v_alpha <> '' AND REGEXP_REPLACE(UPPER(COALESCE(sv.vendor_code, '')), '[^A-Z0-9]', '', 'g') = v_alpha)
       OR (
           LENGTH(v_digits) >= 10
           AND RIGHT(REGEXP_REPLACE(COALESCE(sv.mobile, ''), '[^0-9]', '', 'g'), 10) = RIGHT(v_digits, 10)
       )
    ORDER BY sv.is_active DESC, sv.created_at DESC
    LIMIT 1;

    IF v_resolved_email IS NOT NULL AND TRIM(v_resolved_email) <> '' THEN
        RETURN LOWER(TRIM(v_resolved_email));
    END IF;

    -- Priority 3: Admin / Staff / Sales Person profile by 10-digit mobile
    IF LENGTH(v_digits) >= 10 THEN
        SELECT COALESCE(NULLIF(LOWER(TRIM(au.email)), ''), NULLIF(LOWER(TRIM(p.email)), ''))
        INTO v_resolved_email
        FROM public.profiles p
        LEFT JOIN auth.users au ON au.id = p.id
        WHERE LENGTH(REGEXP_REPLACE(COALESCE(p.mobile, ''), '[^0-9]', '', 'g')) >= 10
          AND RIGHT(REGEXP_REPLACE(COALESCE(p.mobile, ''), '[^0-9]', '', 'g'), 10) = RIGHT(v_digits, 10)
        ORDER BY p.is_active DESC, p.created_at DESC
        LIMIT 1;

        IF v_resolved_email IS NOT NULL AND TRIM(v_resolved_email) <> '' THEN
            RETURN LOWER(TRIM(v_resolved_email));
        END IF;
    END IF;

    IF LENGTH(v_digits) >= 10 THEN
        RETURN RIGHT(v_digits, 10) || '@vendor.siyasolar.com';
    END IF;

    RETURN LOWER(REGEXP_REPLACE(v_clean, '\s+', '', 'g')) || '@vendor.siyasolar.com';
END;
$$;

REVOKE ALL ON FUNCTION public.resolve_login_email(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_login_email(TEXT) TO anon, authenticated, service_role;

-- 4. Update Admin Create User & Reset Password RPCs (supports super_admin/owner & Login ID check)
CREATE OR REPLACE FUNCTION public.admin_create_staff_user(
  p_email text,
  p_password text,
  p_full_name text,
  p_mobile text,
  p_role text DEFAULT 'staff',
  p_employee_id text DEFAULT NULL,
  p_department text DEFAULT NULL,
  p_status text DEFAULT 'Active',
  p_permissions jsonb DEFAULT '{}'::jsonb,
  p_remarks text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_new_id uuid;
  v_uid uuid;
  v_jwt_email text;
  v_caller_role text;
  v_caller_is_active boolean;
  v_caller_status text;
  v_is_authorized boolean := false;
  v_clean_email text;
  v_clean_emp_id text;
  v_legacy_role public.app_role;
BEGIN
  v_uid := auth.uid();
  v_jwt_email := LOWER(TRIM(COALESCE(auth.jwt() ->> 'email', '')));

  SELECT
    LOWER(TRIM(COALESCE(p.role::text, ''))),
    COALESCE(p.is_active, true),
    LOWER(TRIM(COALESCE(p.status, 'Active')))
  INTO v_caller_role, v_caller_is_active, v_caller_status
  FROM public.profiles p
  WHERE (v_uid IS NOT NULL AND p.id = v_uid)
     OR (v_jwt_email <> '' AND LOWER(TRIM(COALESCE(p.email, ''))) = v_jwt_email)
  ORDER BY (p.id = v_uid) DESC, p.is_active DESC
  LIMIT 1;

  v_is_authorized :=
    COALESCE(public.is_admin(), false)
    OR (
      v_caller_role IN ('admin', 'super_admin', 'owner')
      AND (v_caller_is_active = true OR v_caller_status = 'active')
    );

  IF NOT v_is_authorized THEN
    RAISE EXCEPTION 'Unauthorized: Only active administrators can create users (role=%, active=%, status=%).',
      COALESCE(v_caller_role, 'null'), COALESCE(v_caller_is_active::text, 'null'), COALESCE(v_caller_status, 'null');
  END IF;

  v_clean_emp_id := NULLIF(TRIM(COALESCE(p_employee_id, '')), '');
  v_clean_email := LOWER(TRIM(COALESCE(p_email, '')));

  IF v_clean_email = '' AND v_clean_emp_id IS NOT NULL THEN
    v_clean_email := LOWER(REGEXP_REPLACE(v_clean_emp_id, '[^a-zA-Z0-9._-]', '', 'g')) || '@staff.siyasolar.com';
  ELSIF v_clean_email <> '' AND POSITION('@' IN v_clean_email) = 0 THEN
    v_clean_email := LOWER(REGEXP_REPLACE(v_clean_email, '[^a-zA-Z0-9._-]', '', 'g')) || '@staff.siyasolar.com';
  END IF;

  IF v_clean_email NOT LIKE '%_@__%.__%' THEN
    RAISE EXCEPTION 'Invalid email or Login ID format: %', p_email;
  END IF;

  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'Password must be at least 6 characters long.';
  END IF;

  IF v_clean_emp_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.profiles WHERE LOWER(TRIM(COALESCE(employee_id, ''))) = LOWER(v_clean_emp_id)
  ) THEN
    RAISE EXCEPTION 'Login ID "%" is already assigned to another user.', v_clean_emp_id;
  END IF;

  IF EXISTS (SELECT 1 FROM auth.users WHERE LOWER(email) = v_clean_email) THEN
    RAISE EXCEPTION 'A user with email "%" already exists.', v_clean_email;
  END IF;

  IF LOWER(p_role) IN ('admin', 'super_admin', 'owner') THEN
    v_legacy_role := 'admin'::public.app_role;
  ELSE
    v_legacy_role := 'staff'::public.app_role;
  END IF;

  v_new_id := gen_random_uuid();

  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token, recovery_token,
    email_change_token_new, email_change, phone_change, phone_change_token,
    email_change_token_current, reauthentication_token, is_sso_user, is_anonymous
  ) VALUES (
    '00000000-0000-0000-0000-000000000000',
    v_new_id, 'authenticated', 'authenticated', v_clean_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    NOW(),
    jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
    jsonb_build_object('full_name', TRIM(p_full_name), 'mobile', TRIM(p_mobile), 'role', LOWER(COALESCE(p_role, 'staff'))),
    NOW(), NOW(), '', '', '', '', '', '', '', '', false, false
  );

  INSERT INTO auth.identities (
    id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at
  ) VALUES (
    gen_random_uuid(), v_new_id, v_new_id::text,
    jsonb_build_object('sub', v_new_id::text, 'email', v_clean_email, 'email_verified', true, 'phone_verified', false),
    'email', NOW(), NOW(), NOW()
  ) ON CONFLICT (provider, provider_id) DO NOTHING;

  INSERT INTO public.profiles (
    id, email, full_name, role, mobile, employee_id, department,
    status, is_active, can_delete, permissions, remarks, created_at, updated_at
  ) VALUES (
    v_new_id, v_clean_email, TRIM(p_full_name), LOWER(COALESCE(p_role, 'staff')),
    TRIM(p_mobile), v_clean_emp_id, NULLIF(TRIM(p_department), ''),
    p_status, (p_status = 'Active'), (LOWER(p_role) IN ('admin', 'super_admin', 'owner')),
    COALESCE(p_permissions, '{}'::jsonb), NULLIF(TRIM(p_remarks), ''), NOW(), NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    email = EXCLUDED.email,
    full_name = EXCLUDED.full_name,
    role = EXCLUDED.role,
    mobile = EXCLUDED.mobile,
    employee_id = EXCLUDED.employee_id,
    department = EXCLUDED.department,
    status = EXCLUDED.status,
    is_active = EXCLUDED.is_active,
    can_delete = EXCLUDED.can_delete,
    permissions = EXCLUDED.permissions,
    remarks = EXCLUDED.remarks,
    updated_at = NOW();

  RETURN v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_user_password(
  p_target_user_id uuid,
  p_new_password text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_uid uuid;
  v_jwt_email text;
  v_caller_role text;
  v_caller_is_active boolean;
  v_caller_status text;
  v_is_authorized boolean := false;
BEGIN
  v_uid := auth.uid();
  v_jwt_email := LOWER(TRIM(COALESCE(auth.jwt() ->> 'email', '')));

  SELECT
    LOWER(TRIM(COALESCE(p.role::text, ''))),
    COALESCE(p.is_active, true),
    LOWER(TRIM(COALESCE(p.status, 'Active')))
  INTO v_caller_role, v_caller_is_active, v_caller_status
  FROM public.profiles p
  WHERE (v_uid IS NOT NULL AND p.id = v_uid)
     OR (v_jwt_email <> '' AND LOWER(TRIM(COALESCE(p.email, ''))) = v_jwt_email)
  ORDER BY (p.id = v_uid) DESC, p.is_active DESC
  LIMIT 1;

  v_is_authorized :=
    COALESCE(public.is_admin(), false)
    OR (
      v_caller_role IN ('admin', 'super_admin', 'owner')
      AND (v_caller_is_active = true OR v_caller_status = 'active')
    );

  IF NOT v_is_authorized THEN
    RAISE EXCEPTION 'Unauthorized: Only active administrators can reset passwords (role=%, active=%, status=%).',
      COALESCE(v_caller_role, 'null'), COALESCE(v_caller_is_active::text, 'null'), COALESCE(v_caller_status, 'null');
  END IF;

  IF LENGTH(COALESCE(p_new_password, '')) < 6 THEN
    RAISE EXCEPTION 'Password must be at least 6 characters long.';
  END IF;

  UPDATE auth.users
  SET encrypted_password = extensions.crypt(p_new_password, extensions.gen_salt('bf')),
      email_confirmed_at = COALESCE(email_confirmed_at, NOW()),
      updated_at = NOW()
  WHERE id = p_target_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'User auth record (%) not found.', p_target_user_id;
  END IF;

  RETURN true;
END;
$$;

-- 5. PM Access Helpers & Strict RLS Isolation for Sales Person & Sub Vendor
CREATE OR REPLACE FUNCTION public.can_access_pm_branch(
    p_branch_id UUID,
    p_require_edit BOOLEAN DEFAULT false
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT CASE
        WHEN (SELECT public.is_admin()) THEN true
        WHEN NOT (SELECT public.is_active_user()) THEN false
        WHEN (SELECT public.is_sub_vendor()) THEN (NOT p_require_edit)
        WHEN (SELECT public.is_sales_person()) THEN (
            NOT p_require_edit
            OR EXISTS (
                SELECT 1 FROM public.branches b
                WHERE b.id = p_branch_id AND b.is_active = true
            )
        )
        WHEN p_branch_id IS NULL THEN false
        ELSE EXISTS (
            SELECT 1
            FROM public.staff_branch_access sba
            WHERE sba.user_id = (SELECT auth.uid())
              AND sba.branch_id = p_branch_id
              AND sba.can_view = true
              AND (NOT p_require_edit OR sba.can_edit = true)
        )
    END;
$$;

CREATE OR REPLACE FUNCTION public.can_access_pm_customer(
    p_customer_id UUID,
    p_require_edit BOOLEAN DEFAULT false
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
    SELECT CASE
        WHEN (SELECT public.is_admin()) THEN true
        WHEN NOT (SELECT public.is_active_user()) THEN false
        WHEN (SELECT public.is_sub_vendor()) THEN EXISTS (
            SELECT 1
            FROM public.pm_surya_ghar_registrations reg
            WHERE reg.customer_id = p_customer_id
              AND reg.is_active = true
              AND reg.sub_vendor_id = (SELECT public.get_sub_vendor_id())
        )
        WHEN (SELECT public.is_sales_person()) THEN EXISTS (
            SELECT 1
            FROM public.pm_surya_ghar_registrations reg
            WHERE reg.customer_id = p_customer_id
              AND reg.is_active = true
              AND (
                  reg.sales_person_id = (SELECT auth.uid())
                  OR reg.created_by = (SELECT auth.uid())
                  OR reg.assigned_staff_id = (SELECT auth.uid())
              )
        )
        ELSE EXISTS (
            SELECT 1
            FROM public.pm_surya_ghar_registrations reg
            WHERE reg.customer_id = p_customer_id
              AND reg.is_active = true
              AND public.can_access_pm_branch(reg.branch_id, p_require_edit)
        )
    END;
$$;

-- Scope staff branch policies strictly to non-sub-vendor & non-sales-person Office Staff
DROP POLICY IF EXISTS "Staff view authorized branch pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Staff view authorized branch pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR SELECT TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (
            NOT (SELECT public.is_sub_vendor())
            AND NOT (SELECT public.is_sales_person())
            AND is_active = true
            AND public.can_access_pm_branch(branch_id, false)
        )
    );

DROP POLICY IF EXISTS "Staff insert authorized branch pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Staff insert authorized branch pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            NOT (SELECT public.is_sub_vendor())
            AND NOT (SELECT public.is_sales_person())
            AND public.can_access_pm_branch(branch_id, true)
        )
    );

DROP POLICY IF EXISTS "Staff update authorized branch pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Staff update authorized branch pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_admin())
        OR (
            NOT (SELECT public.is_sub_vendor())
            AND NOT (SELECT public.is_sales_person())
            AND is_active = true
            AND public.can_access_pm_branch(branch_id, true)
        )
    )
    WITH CHECK (
        (SELECT public.is_admin())
        OR (
            NOT (SELECT public.is_sub_vendor())
            AND NOT (SELECT public.is_sales_person())
            AND is_active = true
            AND public.can_access_pm_branch(branch_id, true)
        )
    );

-- Sales Person Policies: Own Leads ONLY
DROP POLICY IF EXISTS "Sales persons view own pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Sales persons view own pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR SELECT TO authenticated
    USING (
        (SELECT public.is_sales_person())
        AND is_active = true
        AND (
            sales_person_id = (SELECT auth.uid())
            OR created_by = (SELECT auth.uid())
            OR assigned_staff_id = (SELECT auth.uid())
        )
    );

DROP POLICY IF EXISTS "Sales persons insert own pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Sales persons insert own pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR INSERT TO authenticated
    WITH CHECK (
        (SELECT public.is_sales_person())
        AND (sales_person_id IS NULL OR sales_person_id = (SELECT auth.uid()))
    );

DROP POLICY IF EXISTS "Sales persons update own pm_surya_ghar_registrations" ON public.pm_surya_ghar_registrations;
CREATE POLICY "Sales persons update own pm_surya_ghar_registrations"
    ON public.pm_surya_ghar_registrations FOR UPDATE TO authenticated
    USING (
        (SELECT public.is_sales_person())
        AND is_active = true
        AND (
            sales_person_id = (SELECT auth.uid())
            OR created_by = (SELECT auth.uid())
        )
    )
    WITH CHECK (
        (SELECT public.is_sales_person())
        AND is_active = true
        AND (
            sales_person_id = (SELECT auth.uid())
            OR created_by = (SELECT auth.uid())
        )
    );

DROP POLICY IF EXISTS "Sales persons manage own PM consumer records" ON public.consumer_records;
CREATE POLICY "Sales persons manage own PM consumer records"
    ON public.consumer_records FOR ALL TO authenticated
    USING (
        (SELECT public.is_sales_person())
        AND (
            created_by = (SELECT auth.uid())
            OR id IN (
                SELECT reg.customer_id
                FROM public.pm_surya_ghar_registrations reg
                WHERE reg.is_active = true
                  AND (reg.sales_person_id = (SELECT auth.uid()) OR reg.created_by = (SELECT auth.uid()))
            )
        )
    )
    WITH CHECK (
        (SELECT public.is_sales_person())
        AND (created_by IS NULL OR created_by = (SELECT auth.uid()))
    );

-- Document Guard Trigger: Neither Sub Vendors nor Sales Persons can self-verify/reject docs
CREATE OR REPLACE FUNCTION public.trg_pm_doc_sub_vendor_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF COALESCE(NEW.module_tag, 'general') = 'pm_surya_ghar'
       AND (public.is_sub_vendor() OR public.is_sales_person()) THEN
        IF TG_OP = 'INSERT' THEN
            NEW.verification_status := 'Received';
            NEW.verified_by := NULL;
            NEW.verified_by_name := NULL;
            NEW.verified_at := NULL;
        ELSIF TG_OP = 'UPDATE' THEN
            NEW.verification_status := OLD.verification_status;
            NEW.verification_remarks := OLD.verification_remarks;
            NEW.verified_by := OLD.verified_by;
            NEW.verified_by_name := OLD.verified_by_name;
            NEW.verified_at := OLD.verified_at;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

-- 6. Trigger Guard on pm_surya_ghar_registrations (enforces Sales Person & Sub-Vendor isolation)
CREATE OR REPLACE FUNCTION public.trg_pm_reg_before_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_portal_status TEXT;
    v_uid UUID := auth.uid();
    v_actor_name TEXT;
    v_vendor_id UUID;
    v_vendor_name TEXT;
    v_is_system_sync BOOLEAN := COALESCE(current_setting('app.pm_system_sync', true), '') = '1';
BEGIN
    NEW.normalized_consumer_no := public.normalize_consumer_no(NEW.consumer_no);
    NEW.updated_at := timezone('utc'::text, now());
    NEW.lead_date := COALESCE(NEW.lead_date, CURRENT_DATE);

    IF NEW.updated_by IS NULL AND v_uid IS NOT NULL THEN
        NEW.updated_by := v_uid;
    END IF;
    IF COALESCE(TRIM(NEW.updated_by_name), '') = '' AND NEW.updated_by IS NOT NULL THEN
        SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Staff')
        INTO v_actor_name
        FROM public.profiles WHERE id = NEW.updated_by LIMIT 1;
        NEW.updated_by_name := v_actor_name;
    END IF;

    IF NEW.branch_id IS NOT NULL THEN
        SELECT b.name INTO NEW.branch_name FROM public.branches b WHERE b.id = NEW.branch_id LIMIT 1;
    END IF;
    IF NEW.village_id IS NOT NULL THEN
        SELECT v.name INTO NEW.village_name FROM public.villages v WHERE v.id = NEW.village_id LIMIT 1;
    END IF;

    IF NOT v_is_system_sync AND public.is_sub_vendor() THEN
        v_vendor_id := public.get_sub_vendor_id();
        SELECT sv.name INTO v_vendor_name FROM public.sub_vendors sv WHERE sv.id = v_vendor_id LIMIT 1;

        IF TG_OP = 'INSERT' THEN
            NEW.sub_vendor_id := v_vendor_id;
            NEW.sub_vendor_name := COALESCE(NULLIF(TRIM(v_vendor_name), ''), 'Sub Vendor');
            NEW.sales_person_id := NULL;
            NEW.sales_person_name := NULL;
            NEW.source_type := 'Sub Vendor';
            IF COALESCE(NEW.registration_status, '') NOT IN ('Documents Pending', 'Documents Received') THEN
                NEW.registration_status := CASE WHEN NEW.document_received_date IS NOT NULL THEN 'Documents Received' ELSE 'Documents Pending' END;
            END IF;
            NEW.portal_registration_id := NULL;
            NEW.registration_date := NULL;
            NEW.registered_by := NULL;
            NEW.registered_by_name := NULL;
            NEW.registration_proof_url := NULL;
            NEW.registration_proof_doc_id := NULL;
        ELSIF TG_OP = 'UPDATE' THEN
            NEW.sub_vendor_id := OLD.sub_vendor_id;
            NEW.sub_vendor_name := OLD.sub_vendor_name;
            NEW.sales_person_id := OLD.sales_person_id;
            NEW.sales_person_name := OLD.sales_person_name;
            NEW.source_type := OLD.source_type;
            NEW.registration_status := OLD.registration_status;
            NEW.document_completion_status := OLD.document_completion_status;
            NEW.portal_registration_id := OLD.portal_registration_id;
            NEW.registration_date := OLD.registration_date;
            NEW.registered_by := OLD.registered_by;
            NEW.registered_by_name := OLD.registered_by_name;
            NEW.registration_proof_url := OLD.registration_proof_url;
            NEW.registration_proof_doc_id := OLD.registration_proof_doc_id;
            NEW.final_remarks := OLD.final_remarks;
        END IF;
    ELSIF NOT v_is_system_sync AND public.is_sales_person() THEN
        SELECT COALESCE(NULLIF(TRIM(full_name), ''), email, 'Sales Person')
        INTO v_actor_name
        FROM public.profiles WHERE id = v_uid LIMIT 1;

        IF TG_OP = 'INSERT' THEN
            NEW.sales_person_id := v_uid;
            NEW.sales_person_name := v_actor_name;
            NEW.sub_vendor_id := NULL;
            NEW.sub_vendor_name := NULL;
            NEW.source_type := 'Sales Person';
            IF COALESCE(NEW.registration_status, '') NOT IN ('Documents Pending', 'Documents Received') THEN
                NEW.registration_status := CASE WHEN NEW.document_received_date IS NOT NULL THEN 'Documents Received' ELSE 'Documents Pending' END;
            END IF;
            NEW.portal_registration_id := NULL;
            NEW.registration_date := NULL;
            NEW.registered_by := NULL;
            NEW.registered_by_name := NULL;
            NEW.registration_proof_url := NULL;
            NEW.registration_proof_doc_id := NULL;
        ELSIF TG_OP = 'UPDATE' THEN
            NEW.sales_person_id := OLD.sales_person_id;
            NEW.sales_person_name := OLD.sales_person_name;
            NEW.sub_vendor_id := OLD.sub_vendor_id;
            NEW.sub_vendor_name := OLD.sub_vendor_name;
            NEW.source_type := OLD.source_type;
            NEW.registration_status := OLD.registration_status;
            NEW.document_completion_status := OLD.document_completion_status;
            NEW.portal_registration_id := OLD.portal_registration_id;
            NEW.registration_date := OLD.registration_date;
            NEW.registered_by := OLD.registered_by;
            NEW.registered_by_name := OLD.registered_by_name;
            NEW.registration_proof_url := OLD.registration_proof_url;
            NEW.registration_proof_doc_id := OLD.registration_proof_doc_id;
            NEW.final_remarks := OLD.final_remarks;
        END IF;
    ELSE
        IF NEW.sub_vendor_id IS NOT NULL THEN
            NEW.source_type := 'Sub Vendor';
            IF COALESCE(TRIM(NEW.sub_vendor_name), '') = '' THEN
                SELECT sv.name INTO NEW.sub_vendor_name FROM public.sub_vendors sv WHERE sv.id = NEW.sub_vendor_id LIMIT 1;
            END IF;
        ELSIF NEW.sales_person_id IS NOT NULL THEN
            NEW.source_type := 'Sales Person';
            IF COALESCE(TRIM(NEW.sales_person_name), '') = '' THEN
                SELECT COALESCE(NULLIF(TRIM(p.full_name), ''), p.email) INTO NEW.sales_person_name
                FROM public.profiles p WHERE p.id = NEW.sales_person_id LIMIT 1;
            END IF;
        ELSE
            NEW.source_type := COALESCE(NULLIF(TRIM(NEW.source_type), ''), 'Office');
        END IF;
    END IF;

    IF NEW.registration_status IN ('Registered Successfully', 'Registered') THEN
        SELECT portal_status INTO v_portal_status
        FROM public.pm_surya_ghar_settings WHERE id = 'default' LIMIT 1;

        IF COALESCE(v_portal_status, 'Portal Closed') = 'Portal Closed'
           AND (TG_OP = 'INSERT' OR OLD.registration_status NOT IN ('Registered Successfully', 'Registered')) THEN
            RAISE EXCEPTION 'Cannot mark Registered Successfully while PM Surya Ghar Portal is Closed.';
        END IF;

        IF NULLIF(TRIM(COALESCE(NEW.portal_registration_id, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Portal Registration ID is required before marking Registered Successfully.';
        END IF;
        IF NEW.registration_date IS NULL THEN
            RAISE EXCEPTION 'Registration Date is required before marking Registered Successfully.';
        END IF;
        IF NULLIF(TRIM(COALESCE(NEW.registration_proof_url, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Registration Proof / Screenshot is required before marking Registered Successfully.';
        END IF;
        IF NEW.registered_by IS NULL THEN
            NEW.registered_by := v_uid;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

-- 7. Preserve 'On Hold' during automatic document sync
CREATE OR REPLACE FUNCTION public.recalculate_pm_document_completion(p_customer_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reg RECORD;
    v_portal_status TEXT;
    v_req_docs TEXT[];
    v_doc_type TEXT;
    v_total_docs INT := 0;
    v_rejected_count INT := 0;
    v_reupload_count INT := 0;
    v_req_total INT := 0;
    v_req_present INT := 0;
    v_req_verified INT := 0;
    v_new_doc_comp TEXT := 'Pending';
    v_new_reg_status TEXT;
BEGIN
    SELECT * INTO v_reg
    FROM public.pm_surya_ghar_registrations
    WHERE customer_id = p_customer_id AND is_active = true
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT portal_status,
           ARRAY(SELECT jsonb_array_elements_text(required_doc_types))
    INTO v_portal_status, v_req_docs
    FROM public.pm_surya_ghar_settings
    WHERE id = 'default'
    LIMIT 1;

    v_portal_status := COALESCE(v_portal_status, 'Portal Closed');
    IF v_req_docs IS NULL OR array_length(v_req_docs, 1) IS NULL THEN
        v_req_docs := ARRAY['Electricity Bill', 'Aadhaar Card', 'Bank Passbook', 'Customer Photograph'];
    END IF;
    v_req_total := array_length(v_req_docs, 1);

    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE verification_status = 'Rejected'),
        COUNT(*) FILTER (WHERE verification_status = 'Re-upload Required')
    INTO v_total_docs, v_rejected_count, v_reupload_count
    FROM public.customer_documents
    WHERE customer_id = p_customer_id
      AND is_current = true
      AND module_tag = 'pm_surya_ghar';

    FOREACH v_doc_type IN ARRAY v_req_docs
    LOOP
        IF EXISTS (
            SELECT 1 FROM public.customer_documents d
            WHERE d.customer_id = p_customer_id
              AND d.is_current = true
              AND d.module_tag = 'pm_surya_ghar'
              AND LOWER(TRIM(d.document_type)) = LOWER(TRIM(v_doc_type))
              AND d.verification_status <> 'Rejected'
        ) THEN
            v_req_present := v_req_present + 1;
        END IF;

        IF EXISTS (
            SELECT 1 FROM public.customer_documents d
            WHERE d.customer_id = p_customer_id
              AND d.is_current = true
              AND d.module_tag = 'pm_surya_ghar'
              AND LOWER(TRIM(d.document_type)) = LOWER(TRIM(v_doc_type))
              AND d.verification_status = 'Verified'
        ) THEN
            v_req_verified := v_req_verified + 1;
        END IF;
    END LOOP;

    IF v_total_docs = 0 THEN
        v_new_doc_comp := 'Pending';
    ELSIF v_reupload_count > 0 THEN
        v_new_doc_comp := 'Re-upload Required';
    ELSIF v_rejected_count > 0 AND v_req_verified < v_req_total THEN
        v_new_doc_comp := 'Rejected';
    ELSIF v_req_verified >= v_req_total THEN
        v_new_doc_comp := 'Complete';
    ELSE
        v_new_doc_comp := 'Partial';
    END IF;

    v_new_reg_status := v_reg.registration_status;

    IF v_reg.registration_status IN ('Documents Pending', 'Documents Received', 'Documents Complete', 'Waiting for Portal', 'Ready for Registration', 'Correction Required') THEN
        IF v_new_doc_comp IN ('Rejected', 'Re-upload Required') THEN
            v_new_reg_status := 'Correction Required';
        ELSIF v_new_doc_comp = 'Complete' THEN
            IF v_portal_status = 'Portal Open' THEN
                v_new_reg_status := 'Ready for Registration';
            ELSE
                v_new_reg_status := 'Waiting for Portal';
            END IF;
        ELSIF v_total_docs > 0 THEN
            IF v_reg.registration_status IN ('Documents Pending', 'Waiting for Portal', 'Ready for Registration', 'Documents Complete', 'Correction Required') THEN
                v_new_reg_status := 'Documents Received';
            END IF;
        ELSE
            v_new_reg_status := 'Documents Pending';
        END IF;
    END IF;

    PERFORM set_config('app.pm_system_sync', '1', true);

    UPDATE public.pm_surya_ghar_registrations
    SET document_completion_status = v_new_doc_comp,
        registration_status = v_new_reg_status,
        document_received_date = CASE
            WHEN document_received_date IS NULL AND v_total_docs > 0 THEN CURRENT_DATE
            ELSE document_received_date
        END
    WHERE id = v_reg.id
      AND (
          document_completion_status IS DISTINCT FROM v_new_doc_comp
          OR registration_status IS DISTINCT FROM v_new_reg_status
          OR (document_received_date IS NULL AND v_total_docs > 0)
      );
END;
$$;

-- 8. Notifications routed to Admin + Branch Office Staff + Sales Person + Assigned Staff + Sub Vendor
CREATE OR REPLACE FUNCTION public.trg_pm_reg_after_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_actor_id UUID := COALESCE(NEW.updated_by, NEW.created_by, auth.uid());
    v_actor_name TEXT := COALESCE(NULLIF(TRIM(NEW.updated_by_name), ''), NULLIF(TRIM(NEW.created_by_name), ''), 'System');
    v_staff_arr UUID[];
    v_vendor_arr UUID[];
    v_cust_name TEXT := '';
BEGIN
    SELECT ARRAY(
        SELECT DISTINCT x FROM unnest(
            ARRAY_REMOVE(ARRAY[NEW.assigned_staff_id, NEW.sales_person_id], NULL)
        ) AS x
        UNION
        SELECT DISTINCT sba.user_id
        FROM public.staff_branch_access sba
        JOIN public.profiles p ON p.id = sba.user_id
        WHERE sba.branch_id = NEW.branch_id
          AND sba.can_view = true
          AND p.is_active = true
          AND LOWER(COALESCE(p.role::text, '')) NOT IN ('sales', 'sales_person', 'sub_vendor', 'vendor')
    ) INTO v_staff_arr;

    v_vendor_arr := CASE WHEN NEW.sub_vendor_id IS NOT NULL THEN ARRAY[NEW.sub_vendor_id] ELSE NULL END;

    SELECT COALESCE(NULLIF(TRIM(name), ''), '') INTO v_cust_name
    FROM public.consumer_records WHERE id = NEW.customer_id LIMIT 1;

    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.pm_registration_status_history (
            registration_id, customer_id, previous_status, new_status, updated_by, updated_by_name, remarks
        ) VALUES (
            NEW.id, NEW.customer_id, NULL, NEW.registration_status, v_actor_id, v_actor_name,
            COALESCE(NULLIF(TRIM(NEW.remarks), ''), 'Customer lead submitted in SIYA ONE')
        );

        PERFORM public.notify_role_recipients(
            'NEW_RECORD', 'pm_surya_ghar',
            format('PM Surya Ghar New Lead: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
            format('New %s lead %s (%s • %s) in %s, %s.',
                COALESCE(NEW.source_type, 'Office'),
                COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no),
                NEW.consumer_no,
                COALESCE(NEW.system_capacity, 'Solar'),
                COALESCE(NULLIF(NEW.village_name, ''), 'Village'),
                COALESCE(NULLIF(NEW.branch_name, ''), 'Branch')
            ),
            'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
            jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status, 'source_type', NEW.source_type),
            v_actor_id, v_actor_name,
            'pmsg_ins_' || NEW.id::text,
            true, NULL, v_staff_arr, v_vendor_arr
        );

    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.registration_status IS DISTINCT FROM NEW.registration_status THEN
            INSERT INTO public.pm_registration_status_history (
                registration_id, customer_id, previous_status, new_status, updated_by, updated_by_name, remarks
            ) VALUES (
                NEW.id, NEW.customer_id, OLD.registration_status, NEW.registration_status,
                v_actor_id, v_actor_name,
                COALESCE(NULLIF(TRIM(NEW.final_remarks), ''), NULLIF(TRIM(NEW.remarks), ''), 'Status updated')
            );

            IF NEW.registration_status = 'Ready for Registration' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Ready for Registration: %s', NEW.consumer_no),
                    format('Customer %s (%s) is Ready for Registration.', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), COALESCE(NULLIF(NEW.village_name, ''), 'Branch')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_ready_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            ELSIF NEW.registration_status = 'Registration In Progress' THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Registration Started: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('Office portal registration has started for %s (%s).', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_start_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            ELSIF NEW.registration_status IN ('Registered Successfully', 'Registered') THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Registration Completed: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('PM Surya Ghar registration completed for %s (Portal ID: %s).', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), COALESCE(NEW.portal_registration_id, 'Recorded')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'portal_registration_id', NEW.portal_registration_id),
                    v_actor_id, v_actor_name,
                    'pmsg_done_' || NEW.id::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            ELSIF NEW.registration_status IN ('Registration Failed', 'Registration Rejected') THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Registration Failed: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('PM Surya Ghar registration failed for %s (%s). %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no, COALESCE(NULLIF(NEW.final_remarks, ''), NULLIF(NEW.remarks, ''), 'Please check details.')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_fail_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            ELSIF NEW.registration_status = 'Correction Required' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Correction Required: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('Customer %s (%s) requires document correction: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no, COALESCE(NULLIF(NEW.remarks, ''), 'Please upload corrected documents.')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_corr_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            ELSIF NEW.registration_status = 'On Hold' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Registration On Hold: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no)),
                    format('PM Surya Ghar lead %s (%s) was placed On Hold: %s', COALESCE(NULLIF(v_cust_name, ''), NEW.consumer_no), NEW.consumer_no, COALESCE(NULLIF(NEW.final_remarks, ''), NULLIF(NEW.remarks, ''), 'Office review pending.')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'customer_id', NEW.customer_id, 'status', NEW.registration_status),
                    v_actor_id, v_actor_name,
                    'pmsg_hold_' || NEW.id::text || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            END IF;
        END IF;

        IF OLD.payment_type IS DISTINCT FROM NEW.payment_type THEN
            INSERT INTO public.pm_payment_type_history (
                registration_id, customer_id, previous_payment_type, new_payment_type, changed_by, changed_by_name, remarks
            ) VALUES (
                NEW.id, NEW.customer_id, OLD.payment_type, NEW.payment_type,
                v_actor_id, v_actor_name,
                COALESCE(NULLIF(TRIM(NEW.cash_payment_remarks), ''), NULLIF(TRIM(NEW.loan_remarks), ''), NULLIF(TRIM(NEW.remarks), ''), 'Payment type changed')
            );
        END IF;

        IF NEW.payment_type = 'Loan' THEN
            IF OLD.loan_application_status IS DISTINCT FROM NEW.loan_application_status
               AND COALESCE(NEW.loan_application_status, '') NOT IN ('', 'Pending', 'Not Applied') THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Loan Application Updated: %s', NEW.consumer_no),
                    format('Loan application status for %s is now %s (%s).', NEW.consumer_no, NEW.loan_application_status, COALESCE(NEW.bank_name, 'Bank')),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'loan_application_status', NEW.loan_application_status),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_app_' || NEW.id::text || '_' || COALESCE(NEW.loan_application_status, '') || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            END IF;

            IF OLD.loan_sanction_status IS DISTINCT FROM NEW.loan_sanction_status
               AND NEW.loan_sanction_status = 'Sanctioned' THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Loan Sanctioned: %s', NEW.consumer_no),
                    format('Loan sanctioned for %s (Sanctioned: Rs. %s).', NEW.consumer_no, COALESCE(NEW.sanctioned_amount, 0)),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'sanctioned_amount', NEW.sanctioned_amount),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_sanc_' || NEW.id::text || '_' || COALESCE(NEW.sanctioned_amount::text, '0'),
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            END IF;

            IF (OLD.disbursement_status IS DISTINCT FROM NEW.disbursement_status OR OLD.disbursed_amount IS DISTINCT FROM NEW.disbursed_amount)
               AND NEW.disbursement_status IN ('Partially Disbursed', 'Disbursed') THEN
                PERFORM public.notify_role_recipients(
                    'PAYMENT_RECEIVED', 'pm_surya_ghar',
                    format('Loan Disbursed (%s): %s', NEW.disbursement_status, NEW.consumer_no),
                    format('Disbursed Rs. %s for %s (%s).', COALESCE(NEW.disbursed_amount, 0), NEW.consumer_no, NEW.disbursement_status),
                    'pm_surya_ghar_registration', NEW.id::text, NEW.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('registration_id', NEW.id, 'disbursed_amount', NEW.disbursed_amount),
                    v_actor_id, v_actor_name,
                    'pmsg_loan_disb_' || NEW.id::text || '_' || NEW.disbursement_status || '_' || COALESCE(NEW.disbursed_amount::text, '0'),
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            END IF;
        END IF;
    END IF;

    UPDATE public.consumer_records
    SET village_city = COALESCE(NULLIF(TRIM(NEW.village_name), ''), village_city),
        address = COALESCE(NULLIF(TRIM(NEW.full_address), ''), address),
        system_capacity = COALESCE(NULLIF(TRIM(NEW.system_capacity), ''), system_capacity),
        assigned_staff = COALESCE(NULLIF(TRIM(NEW.assigned_staff_name), ''), assigned_staff),
        loan_required = CASE WHEN NEW.payment_type = 'Loan' THEN 'Yes' WHEN NEW.payment_type = 'Cash' THEN 'No' ELSE loan_required END,
        loan_sanctioned_amount = CASE WHEN NEW.payment_type = 'Loan' THEN COALESCE(NEW.sanctioned_amount, loan_sanctioned_amount) ELSE loan_sanctioned_amount END,
        total_amount = CASE WHEN NEW.payment_type = 'Cash' AND NEW.quotation_amount IS NOT NULL THEN NEW.quotation_amount ELSE total_amount END,
        application_id = COALESCE(NULLIF(TRIM(NEW.portal_registration_id), ''), application_id)
    WHERE id = NEW.customer_id;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_pm_customer_documents_sync()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_reg RECORD;
    v_staff_arr UUID[];
    v_vendor_arr UUID[];
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.module_tag = 'pm_surya_ghar' THEN
            PERFORM public.recalculate_pm_document_completion(OLD.customer_id);
        END IF;
        RETURN OLD;
    END IF;

    IF NEW.module_tag = 'pm_surya_ghar' THEN
        PERFORM public.recalculate_pm_document_completion(NEW.customer_id);

        SELECT * INTO v_reg
        FROM public.pm_surya_ghar_registrations
        WHERE customer_id = NEW.customer_id AND is_active = true
        LIMIT 1;

        IF FOUND THEN
            SELECT ARRAY(
                SELECT DISTINCT x FROM unnest(
                    ARRAY_REMOVE(ARRAY[v_reg.assigned_staff_id, v_reg.sales_person_id], NULL)
                ) AS x
                UNION
                SELECT DISTINCT sba.user_id
                FROM public.staff_branch_access sba
                JOIN public.profiles p ON p.id = sba.user_id
                WHERE sba.branch_id = v_reg.branch_id
                  AND sba.can_view = true
                  AND p.is_active = true
                  AND LOWER(COALESCE(p.role::text, '')) NOT IN ('sales', 'sales_person', 'sub_vendor', 'vendor')
            ) INTO v_staff_arr;

            v_vendor_arr := CASE WHEN v_reg.sub_vendor_id IS NOT NULL THEN ARRAY[v_reg.sub_vendor_id] ELSE NULL END;

            IF TG_OP = 'INSERT' AND NEW.is_current = true THEN
                PERFORM public.notify_role_recipients(
                    'UPDATED_RECORD', 'pm_surya_ghar',
                    format('Documents Uploaded: %s', v_reg.consumer_no),
                    format('Document "%s" (%s) uploaded for %s.', NEW.document_name, NEW.document_type, v_reg.consumer_no),
                    'customer_document', NEW.id::text, v_reg.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('customer_id', NEW.customer_id, 'document_id', NEW.id),
                    NEW.uploaded_by, COALESCE(NEW.uploaded_by_name, 'Staff'),
                    'pmsg_doc_rcvd_' || NEW.id::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            ELSIF TG_OP = 'UPDATE' AND OLD.verification_status IS DISTINCT FROM NEW.verification_status
                  AND NEW.verification_status IN ('Rejected', 'Re-upload Required') THEN
                PERFORM public.notify_role_recipients(
                    'IMPORTANT_ALERT', 'pm_surya_ghar',
                    format('Correction Required (%s): %s', NEW.verification_status, v_reg.consumer_no),
                    format('%s (%s) marked %s. %s', NEW.document_type, NEW.document_name, NEW.verification_status, COALESCE(NEW.verification_remarks, '')),
                    'customer_document', NEW.id::text, v_reg.consumer_no, 'pm_surya_ghar',
                    jsonb_build_object('customer_id', NEW.customer_id, 'document_id', NEW.id, 'verification_status', NEW.verification_status),
                    NEW.verified_by, COALESCE(NEW.verified_by_name, 'Reviewer'),
                    'pmsg_doc_rej_' || NEW.id::text || '_' || NEW.verification_status || '_' || extract(epoch from now())::bigint::text,
                    true, NULL, v_staff_arr, v_vendor_arr
                );
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

NOTIFY pgrst, 'reload schema';
