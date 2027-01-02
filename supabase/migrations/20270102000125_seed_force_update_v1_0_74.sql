-- ==============================================================================
-- Migration 125: Seed Mandatory Force Update Policy for SIYA ONE v1.0.74 (Build 75)
-- ==============================================================================

DO $$
DECLARE
  v_cfg_id UUID;
BEGIN
  IF to_regclass('public.app_update_config') IS NULL THEN
    RAISE NOTICE 'public.app_update_config missing; skipping.';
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
    '1.0.74',
    75,
    75,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.74)',
    'Update to SIYA ONE v1.0.74 for prominent Admin Data Collector & Village shortcuts right on the Home screen and assigned villages active on Data Collector login.',
    E'• Admin Home Quick Card: Prominent Data Collector Logins & Site Data / Villages shortcuts right on Home screen\n• Data Collector Login (data01): Pre-assigned all 9 active Betawad branch villages for immediate Combined GPS & Inverter collection\n• Combined Form & Separate Tracking: Collect Customer, GPS & Inverter Data in one screen with separate GPS Completed/Pending & Inverter Completed/Pending status',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.74.apk',
    '0f5c8bd012f9b45a471df31a59e8bded23e5f045074c11e27886b3277897f6c8',
    80398487,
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
      '1.0.74',
      75,
      75,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.74)',
      'Update to SIYA ONE v1.0.74 for prominent Admin Data Collector & Village shortcuts right on the Home screen and assigned villages active on Data Collector login.',
      E'• Admin Home Quick Card: Prominent Data Collector Logins & Site Data / Villages shortcuts right on Home screen\n• Data Collector Login (data01): Pre-assigned all 9 active Betawad branch villages for immediate Combined GPS & Inverter collection\n• Combined Form & Separate Tracking: Collect Customer, GPS & Inverter Data in one screen with separate GPS Completed/Pending & Inverter Completed/Pending status',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.74.apk',
      '0f5c8bd012f9b45a471df31a59e8bded23e5f045074c11e27886b3277897f6c8',
      80398487,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
