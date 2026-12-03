-- ==============================================================================
-- Migration 059: Seed Mandatory Force Update Policy for SIYA ONE v1.0.48 (Build 49)
-- ==============================================================================
-- Note: Ensures any Android device below versionCode 49 is prompted with
-- mandatory ForceUpdateScreen and installs verified v1.0.48 APK cleanly.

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
    '1.0.48',
    49,
    49,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.48)',
    'Please update SIYA ONE to v1.0.48 for Sub-Vendor GST Input vs Output, Per-kW Charges Statement, Dashboard Pending Balance, Quotation App-Wide Sync, and Force Update support.',
    E'• Mandatory Force Update enabled with verified SHA-256 & direct in-app APK install\n• Sub-Vendor Dashboard Pending Balance Banner + GST Input vs Output + Per-kW Charges Statement\n• Edit Site Quotation with bidirectional app-wide sync',
    NULL,
    'https://github.com/siyainfotechsolar/siya-data/releases/download/v1.0.48/siya-solar-v1.0.48.apk',
    '3341884f0e9a660599e48b554a95156942382907b0c151811598a50eede2a447',
    84709663,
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
    '1.0.48',
    49,
    49,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.48)',
    'Please update SIYA ONE to v1.0.48 for Sub-Vendor GST Input vs Output, Per-kW Charges Statement, Dashboard Pending Balance, Quotation App-Wide Sync, and Force Update support.',
    E'• Mandatory Force Update enabled with verified SHA-256 & direct in-app APK install\n• Sub-Vendor Dashboard Pending Balance Banner + GST Input vs Output + Per-kW Charges Statement\n• Edit Site Quotation with bidirectional app-wide sync',
    'https://github.com/siyainfotechsolar/siya-data/releases/download/v1.0.48/siya-solar-v1.0.48.apk',
    '3341884f0e9a660599e48b554a95156942382907b0c151811598a50eede2a447',
    84709663,
    'published',
    now(),
    'System Release'
  );
END $$;
