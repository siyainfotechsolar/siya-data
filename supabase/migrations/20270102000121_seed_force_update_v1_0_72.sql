-- ==============================================================================
-- Migration 121: Seed Mandatory Force Update Policy for SIYA ONE v1.0.72 (Build 73)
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
    '1.0.72',
    73,
    73,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.72)',
    'Update to SIYA ONE v1.0.72 for the Modular Data Collector Dashboard (Customer Site GPS + Inverter Data) and Admin Login Manager with per-module permissions for Data Collectors.',
    E'• Modular Data Collector Dashboard: Dedicated login combining Site GPS Location & Inverter Data collection (extensible for future field modules)\n• Admin Login Manager for Data Collectors: Create Login IDs/Passwords and toggle View/Capture/Edit permissions per module on Android & Web\n• Live Customer Site GPS & Sharing: Accuracy verification, Google Maps view/navigate, WhatsApp location sharing & safe GPS RPC sync\n• PM Surya Ghar Portal & Inverter Data: All 287 portal sites, 7 Manufacturers + Add Company, Barcode/QR scanner & Excel export',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.72.apk',
    '2297c2b89272537cc118061bdf9176801231c5f7029764e769c8d6bef8d5f2d0',
    80102987,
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
      '1.0.72',
      73,
      73,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.72)',
      'Update to SIYA ONE v1.0.72 for the Modular Data Collector Dashboard (Customer Site GPS + Inverter Data) and Admin Login Manager with per-module permissions for Data Collectors.',
      E'• Modular Data Collector Dashboard: Dedicated login combining Site GPS Location & Inverter Data collection (extensible for future field modules)\n• Admin Login Manager for Data Collectors: Create Login IDs/Passwords and toggle View/Capture/Edit permissions per module on Android & Web\n• Live Customer Site GPS & Sharing: Accuracy verification, Google Maps view/navigate, WhatsApp location sharing & safe GPS RPC sync\n• PM Surya Ghar Portal & Inverter Data: All 287 portal sites, 7 Manufacturers + Add Company, Barcode/QR scanner & Excel export',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.72.apk',
      '2297c2b89272537cc118061bdf9176801231c5f7029764e769c8d6bef8d5f2d0',
      80102987,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
