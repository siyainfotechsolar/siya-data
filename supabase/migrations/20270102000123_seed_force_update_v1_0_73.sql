-- ==============================================================================
-- Migration 123: Seed Mandatory Force Update Policy for SIYA ONE v1.0.73 (Build 74)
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
    '1.0.73',
    74,
    74,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.73)',
    'Update to SIYA ONE v1.0.73 for Combined Customer Site Collection (Customer Details, Live GPS + Inverter Data in one form), Village-wise Assignment & Pending Reports (with Not Available support), Direct Customer Call, and 5-sheet Excel Reports.',
    E'• Combined Customer Site Form: Enter Customer Details, Live GPS (with Maps & Share) and Inverter Data (Manufacturer, kW Capacity, Barcode/QR Serial & JPEG Photo) in one form — save GPS even if Inverter is pending\n• Separate Status Tracking: Track GPS Completed/Pending & Inverter Completed/Pending individually per site and village\n• Village-wise Assignment & Reports: Assign specific villages to Data Collectors, compute Sites Pending = Total - Collected (Not Available when total unknown), plus All Site Data & Collector Reports\n• Direct Customer Call & Duplicate Prevention: One-tap Call dialer button next to customer mobile numbers + Consumer No & Inverter Serial duplicate blocking\n• 5-Sheet Excel Export: Village-wise Pending, All Site Data (GPS + Inverter), Collector Report, Pending Sites & GPS Pending',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.73.apk',
    '1b9a217dc218e1a51d4c964649dc4a0b0e2a480d76ba216933101e1c203741c7',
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
      '1.0.73',
      74,
      74,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.73)',
      'Update to SIYA ONE v1.0.73 for Combined Customer Site Collection (Customer Details, Live GPS + Inverter Data in one form), Village-wise Assignment & Pending Reports (with Not Available support), Direct Customer Call, and 5-sheet Excel Reports.',
      E'• Combined Customer Site Form: Enter Customer Details, Live GPS (with Maps & Share) and Inverter Data (Manufacturer, kW Capacity, Barcode/QR Serial & JPEG Photo) in one form — save GPS even if Inverter is pending\n• Separate Status Tracking: Track GPS Completed/Pending & Inverter Completed/Pending individually per site and village\n• Village-wise Assignment & Reports: Assign specific villages to Data Collectors, compute Sites Pending = Total - Collected (Not Available when total unknown), plus All Site Data & Collector Reports\n• Direct Customer Call & Duplicate Prevention: One-tap Call dialer button next to customer mobile numbers + Consumer No & Inverter Serial duplicate blocking\n• 5-Sheet Excel Export: Village-wise Pending, All Site Data (GPS + Inverter), Collector Report, Pending Sites & GPS Pending',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.73.apk',
      '1b9a217dc218e1a51d4c964649dc4a0b0e2a480d76ba216933101e1c203741c7',
      80398487,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
