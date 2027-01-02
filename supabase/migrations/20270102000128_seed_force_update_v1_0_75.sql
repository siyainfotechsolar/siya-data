-- ==============================================================================
-- Migration 128: Seed Mandatory Force Update Policy for SIYA ONE v1.0.75 (Build 76)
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
    '1.0.75',
    76,
    76,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.75)',
    'Update to SIYA ONE v1.0.75 for Excel-only Data Collection (287 sites), locked existing customer profiles, Add GPS + Customer Call inside Upload Inverter Data, and Copy S/N + Download Photo across Admin & permitted Staff.',
    E'• Excel-Only Data Collection (287 Sites): Shows only Excel-sheet customers across Data Collector & Village Reports with actual Pending/Total counts\n• Locked Customer Details: Protects existing customer Name, Mobile, Consumer No & Village while capturing GPS & Inverter Data\n• Upload Inverter Data + GPS & Call: Add/Update GPS location & Call Customer directly inside Inverter Upload\n• Admin & Staff Controls: Copy Serial No, Download Inverter Photo (JPEG), and Staff permission support',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.75.apk',
    '4da4b82071b78fef36f53717d663fb3ef008a46cb01a90bd77b8dccfda002d31',
    80513211,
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
      '1.0.75',
      76,
      76,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.75)',
      'Update to SIYA ONE v1.0.75 for Excel-only Data Collection (287 sites), locked existing customer profiles, Add GPS + Customer Call inside Upload Inverter Data, and Copy S/N + Download Photo across Admin & permitted Staff.',
      E'• Excel-Only Data Collection (287 Sites): Shows only Excel-sheet customers across Data Collector & Village Reports with actual Pending/Total counts\n• Locked Customer Details: Protects existing customer Name, Mobile, Consumer No & Village while capturing GPS & Inverter Data\n• Upload Inverter Data + GPS & Call: Add/Update GPS location & Call Customer directly inside Inverter Upload\n• Admin & Staff Controls: Copy Serial No, Download Inverter Photo (JPEG), and Staff permission support',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.75.apk',
      '4da4b82071b78fef36f53717d663fb3ef008a46cb01a90bd77b8dccfda002d31',
      80513211,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
