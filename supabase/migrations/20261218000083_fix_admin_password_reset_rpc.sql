-- ==============================================================================
-- Migration 083: Fix Admin Password Reset & Staff/Sales Creation Authorization
-- ==============================================================================
-- Fixes: PostgrestException(Unauthorized: Only active administrators can reset passwords., code: P0001)
-- Ensures:
--   1. Active admin@siyasolar.com & any admin/super_admin/owner profile matches auth.users
--   2. public.is_admin() handles case/whitespace safely
--   3. admin_create_staff_user & admin_set_user_password accept admin, super_admin,
--      and owner callers (matched by auth.uid() or authenticated JWT email fallback)
--   4. Resetting password also ensures email_confirmed_at is populated so Sales/Staff
--      can sign in immediately.
-- ==============================================================================

-- 1. Ensure primary admin profile matches its auth.users record and is Active
DO $$
DECLARE
  v_auth_id uuid;
BEGIN
  SELECT id INTO v_auth_id
  FROM auth.users
  WHERE LOWER(email) = 'admin@siyasolar.com'
  ORDER BY created_at ASC
  LIMIT 1;

  IF v_auth_id IS NOT NULL THEN
    INSERT INTO public.profiles (id, email, full_name, role, status, is_active, can_delete)
    VALUES (v_auth_id, 'admin@siyasolar.com', 'Admin', 'admin', 'Active', true, true)
    ON CONFLICT (id) DO UPDATE SET
      role = CASE
        WHEN LOWER(TRIM(COALESCE(public.profiles.role::text, ''))) IN ('admin', 'super_admin', 'owner')
          THEN LOWER(TRIM(public.profiles.role::text))
        ELSE 'admin'
      END,
      status = 'Active',
      is_active = true,
      can_delete = true,
      updated_at = NOW();
  END IF;
END $$;

-- 2. Harden public.is_admin() helper
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, auth
STABLE
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE (
      p.id = (SELECT auth.uid())
      OR (
        NULLIF(TRIM(COALESCE(auth.jwt() ->> 'email', '')), '') IS NOT NULL
        AND LOWER(TRIM(COALESCE(p.email, ''))) = LOWER(TRIM(COALESCE(auth.jwt() ->> 'email', '')))
      )
    )
    AND LOWER(TRIM(COALESCE(p.role::text, ''))) IN ('admin', 'super_admin', 'owner')
    AND (COALESCE(p.is_active, true) = true OR LOWER(TRIM(COALESCE(p.status, 'Active'))) = 'active')
  );
$$;

REVOKE EXECUTE ON FUNCTION public.is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;

-- 3. Harden admin_set_user_password RPC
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

REVOKE ALL ON FUNCTION public.admin_set_user_password(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_user_password(uuid, text) TO authenticated;

-- 4. Harden admin_create_staff_user RPC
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

REVOKE ALL ON FUNCTION public.admin_create_staff_user(text, text, text, text, text, text, text, text, jsonb, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_create_staff_user(text, text, text, text, text, text, text, text, jsonb, text) TO authenticated;

NOTIFY pgrst, 'reload schema';
