-- ==============================================================================
-- Migration 062: Seed Mandatory Force Update Policy for SIYA ONE v1.0.50 (Build 51)
-- ==============================================================================
-- Includes all 6 Admin Sub-Vendor Entry Forms on Android (Material Outward,
-- Material Received/Return, Customer Payment, Sub-Vendor Payment, Site Assignment,
-- Advance/Deposit) with searchable pickers, validation, and Edit/Cancel audit logs.

DO $$
DECLARE
  v_cfg_id UUID;
BEGIN
  IF to_regclass('public.app_update_config') IS NULL THEN
    RAISE NOTICE 'public.app_update_config missing; apply migration 20261203000056 first.';
    RETURN;
  END IF;

  INSERT INTO public.app_update_config (
    platform,
    package_name,
    latest_version_name,
    latest_version_code,
    minimum_supported_version_code,
    update_enabled,
    update_type,
    update_title,
    update_message,
    release_notes,
    apk_storage_path,
    apk_download_url,
    apk_sha256_checksum,
    apk_file_size,
    updated_at,
    updated_by_name
  )
  VALUES (
    'android',
    'com.siyainfotech.mobile_app',
    '1.0.50',
    51,
    51,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.50)',
    'Update to SIYA ONE v1.0.50 for all 6 Admin Sub-Vendor Entry Forms on Android (Material Outward, Receipt/Return, Customer Payment, Sub-Vendor Payout, Site Assignment, Advance/Deposit) with Edit/Cancel Audit History.',
    E'• All 6 Admin Sub-Vendor Entry Forms directly on Android (Material Outward, Material Received/Return, Customer Payment, Sub-Vendor Payment, Site Assignment & Advance/Deposit)\n• Searchable Vendor/Site/Customer/Material Pickers, Stock & Outstanding Qty Guards, Edit & Soft-Cancel Audit Trail\n• Mandatory Force Update with verified SHA-256 & version.json manifest fallback',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.50.apk',
    'de73339a6b1703613659ec8abdf319db15b2c17ccefcede9d5776a785c4d77c5',
    86005463,
    now(),
    'System Release'
  )
  ON CONFLICT (platform) DO UPDATE SET
    package_name = EXCLUDED.package_name,
    latest_version_name = EXCLUDED.latest_version_name,
    latest_version_code = EXCLUDED.latest_version_code,
    minimum_supported_version_code = EXCLUDED.minimum_supported_version_code,
    update_enabled = EXCLUDED.update_enabled,
    update_type = EXCLUDED.update_type,
    update_title = EXCLUDED.update_title,
    update_message = EXCLUDED.update_message,
    release_notes = EXCLUDED.release_notes,
    apk_download_url = EXCLUDED.apk_download_url,
    apk_sha256_checksum = EXCLUDED.apk_sha256_checksum,
    apk_file_size = EXCLUDED.apk_file_size,
    updated_at = now(),
    updated_by_name = EXCLUDED.updated_by_name
  RETURNING id INTO v_cfg_id;

  INSERT INTO public.app_update_history (
    config_id,
    platform,
    package_name,
    version_name,
    version_code,
    minimum_supported_version_code,
    update_enabled,
    update_type,
    update_title,
    update_message,
    release_notes,
    apk_download_url,
    apk_sha256_checksum,
    apk_file_size,
    action,
    published_at,
    published_by_name
  )
  VALUES (
    v_cfg_id,
    'android',
    'com.siyainfotech.mobile_app',
    '1.0.50',
    51,
    51,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.50)',
    'Update to SIYA ONE v1.0.50 for all 6 Admin Sub-Vendor Entry Forms on Android (Material Outward, Receipt/Return, Customer Payment, Sub-Vendor Payout, Site Assignment, Advance/Deposit) with Edit/Cancel Audit History.',
    E'• All 6 Admin Sub-Vendor Entry Forms directly on Android (Material Outward, Material Received/Return, Customer Payment, Sub-Vendor Payment, Site Assignment & Advance/Deposit)\n• Searchable Vendor/Site/Customer/Material Pickers, Stock & Outstanding Qty Guards, Edit & Soft-Cancel Audit Trail\n• Mandatory Force Update with verified SHA-256 & version.json manifest fallback',
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.50.apk',
    'de73339a6b1703613659ec8abdf319db15b2c17ccefcede9d5776a785c4d77c5',
    86005463,
    'published',
    now(),
    'System Release'
  );
END $$;
