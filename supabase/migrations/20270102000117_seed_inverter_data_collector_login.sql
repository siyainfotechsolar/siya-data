-- =============================================================================
-- Migration 117: Seed Dedicated Inverter Data Collector Login (data01)
-- =============================================================================
-- Creates an active, isolated Inverter Data Collector account:
--   - Login ID / Employee ID : data01
--   - Auth Email             : data01@staff.siyasolar.com
--   - Role                   : inverter_data
--   - Permissions            : {"pm_inverter": ["view", "create", "edit"]}
-- Idempotent: skips/updates cleanly if account already exists.
-- =============================================================================

DO $$
DECLARE
  v_user_id uuid;
  v_email constant text := 'data01@staff.siyasolar.com';
  v_emp_id constant text := 'data01';
  v_initial_pw constant text := 'Siya@2027';
  v_perms constant jsonb := '{"pm_inverter": ["view", "create", "edit"]}'::jsonb;
BEGIN
  SELECT id INTO v_user_id
  FROM auth.users
  WHERE LOWER(email) = v_email
  LIMIT 1;

  IF v_user_id IS NULL THEN
    v_user_id := gen_random_uuid();

    INSERT INTO auth.users (
      instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at, confirmation_token, recovery_token,
      email_change_token_new, email_change, phone_change, phone_change_token,
      email_change_token_current, reauthentication_token, is_sso_user, is_anonymous
    ) VALUES (
      '00000000-0000-0000-0000-000000000000',
      v_user_id, 'authenticated', 'authenticated', v_email,
      extensions.crypt(v_initial_pw, extensions.gen_salt('bf')),
      NOW(),
      jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
      jsonb_build_object(
        'full_name', 'Inverter Data Collector',
        'role', 'inverter_data',
        'employee_id', v_emp_id
      ),
      NOW(), NOW(), '', '', '', '', '', '', '', '', false, false
    );

    INSERT INTO auth.identities (
      id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at
    ) VALUES (
      gen_random_uuid(), v_user_id, v_user_id::text,
      jsonb_build_object('sub', v_user_id::text, 'email', v_email, 'email_verified', true, 'phone_verified', false),
      'email', NOW(), NOW(), NOW()
    ) ON CONFLICT (provider, provider_id) DO NOTHING;
  END IF;

  INSERT INTO public.profiles (
    id, email, full_name, role, mobile, employee_id, department,
    status, is_active, can_delete, permissions, remarks, created_at, updated_at
  ) VALUES (
    v_user_id,
    v_email,
    'Inverter Data Collector',
    'inverter_data',
    '',
    v_emp_id,
    'Technical & Installation',
    'Active',
    true,
    false,
    v_perms,
    'Dedicated Inverter Data Collection login',
    NOW(),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE SET
    role = 'inverter_data',
    employee_id = COALESCE(NULLIF(TRIM(public.profiles.employee_id), ''), EXCLUDED.employee_id),
    department = COALESCE(NULLIF(TRIM(public.profiles.department), ''), EXCLUDED.department),
    status = 'Active',
    is_active = true,
    can_delete = false,
    permissions = v_perms,
    updated_at = NOW();
END $$;
