-- ==============================================================================
-- Migration 129: Seed Mandatory Force Update Policy for SIYA ONE v1.0.76 (Build 77)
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
    '1.0.76',
    77,
    77,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.76)',
    'Update to SIYA ONE v1.0.76 for compulsory GPS validation, one-time locked Inverter Data submission (with GPS always collectible), clickable village & collector drilldowns, and Admin-only Delete.',
    E'• Compulsory GPS Validation: Requires live/valid Site GPS coordinates when saving GPS & Data Collector forms\n• One-Time Inverter Lock: Once Photo & Serial No are saved, the Inverter tab locks for non-Admins while GPS collection stays open\n• Interactive Drilldowns & Admin Delete: Tap Villages or Collectors to view full site details; Admin can Delete invalid serial entries',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.76.apk',
    '924113a2a864ea2c77e2cc7b7c6e5478a8a82674d42e5bea69cb7bb366999276',
    80545979,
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
      '1.0.76',
      77,
      77,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.76)',
      'Update to SIYA ONE v1.0.76 for compulsory GPS validation, one-time locked Inverter Data submission (with GPS always collectible), clickable village & collector drilldowns, and Admin-only Delete.',
      E'• Compulsory GPS Validation: Requires live/valid Site GPS coordinates when saving GPS & Data Collector forms\n• One-Time Inverter Lock: Once Photo & Serial No are saved, the Inverter tab locks for non-Admins while GPS collection stays open\n• Interactive Drilldowns & Admin Delete: Tap Villages or Collectors to view full site details; Admin can Delete invalid serial entries',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.76.apk',
      '924113a2a864ea2c77e2cc7b7c6e5478a8a82674d42e5bea69cb7bb366999276',
      80545979,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
