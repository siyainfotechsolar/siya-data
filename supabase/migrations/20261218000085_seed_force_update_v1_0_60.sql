-- ==============================================================================
-- Migration 085: Seed Mandatory Force Update Policy for SIYA ONE v1.0.60 (Build 61)
-- ==============================================================================
-- Ships:
--   - Simple Sales Person Dashboard (PM Surya Ghar Lead Registration Management only)
--   - Add New Lead + My Leads with 4 summary cards and 6 clear registration statuses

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
    '1.0.60',
    61,
    61,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.60)',
    'Update to SIYA ONE v1.0.60 for the simplified Sales Person PM Surya Ghar Dashboard (Add New Lead & My Leads only) and live Office status tracking.',
    E'• Simple Sales Person Dashboard: Shows ONLY PM Surya Ghar Lead Registration Management (Add New Lead + My Leads with 4 summary cards and 6 clear registration statuses)\n• Simplified Lead Entry Form: Streamlined fields for Sales Persons (Customer Name, Mobile, Consumer No, Village, System Capacity, Cash/Loan & Multi-Document Upload)\n• Live Registration Status Sync: Automatic status updates from Office Admin/Staff while preserving Admin, Staff & Sub-Vendor dashboards',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.60.apk',
    'f686dcc106837e424212fb2d9f304845ea53570eb6fc9ce310de687059f915f3',
    88830762,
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

  IF to_regclass('public.app_update_history') IS NOT NULL THEN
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
      '1.0.60',
      61,
      61,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.60)',
      'Update to SIYA ONE v1.0.60 for the simplified Sales Person PM Surya Ghar Dashboard (Add New Lead & My Leads only) and live Office status tracking.',
      E'• Simple Sales Person Dashboard: Shows ONLY PM Surya Ghar Lead Registration Management (Add New Lead + My Leads with 4 summary cards and 6 clear registration statuses)\n• Simplified Lead Entry Form: Streamlined fields for Sales Persons (Customer Name, Mobile, Consumer No, Village, System Capacity, Cash/Loan & Multi-Document Upload)\n• Live Registration Status Sync: Automatic status updates from Office Admin/Staff while preserving Admin, Staff & Sub-Vendor dashboards',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.60.apk',
      'f686dcc106837e424212fb2d9f304845ea53570eb6fc9ce310de687059f915f3',
      88830762,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
