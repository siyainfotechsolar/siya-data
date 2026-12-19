-- ==============================================================================
-- Migration 087: Seed Mandatory Force Update Policy for SIYA ONE v1.0.61 (Build 62)
-- ==============================================================================
-- Ships:
--   - Updated Sub Vendor Dashboard showing cumulative issued material quantities
--     from beginning until today (Individual + Bulk Outward, net of returns)
--     across Solar Panels, Inverters, ACDB / DCDB, Cables, GI Structure, Other Materials.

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
    '1.0.61',
    62,
    62,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.61)',
    'Update to SIYA ONE v1.0.61 for the updated Sub Vendor Dashboard with cumulative issued material counts across Solar Panels, Inverters, ACDB/DCDB, Cables, GI Structure, and Other Materials.',
    E'• Sub Vendor Dashboard Material Summary: Shows total material quantities issued from the beginning until today across Solar Panels, Inverters, ACDB / DCDB, Cables, GI Structure, and Other Materials\n• Individual + Bulk Outward Unified: Combines Individual and Bulk Material Outwards without duplicate counting, excludes cancelled entries, and subtracts confirmed material returns\n• Live Auto-Refresh & Vendor Isolation: Updates automatically after every new material issue, scoped strictly per Sub Vendor',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.61.apk',
    'e853338a9b296fac5d1777882b4d13193dbd0d2e478febb937fddb709e87a4d1',
    88863890,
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
      '1.0.61',
      62,
      62,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.61)',
      'Update to SIYA ONE v1.0.61 for the updated Sub Vendor Dashboard with cumulative issued material counts across Solar Panels, Inverters, ACDB/DCDB, Cables, GI Structure, and Other Materials.',
      E'• Sub Vendor Dashboard Material Summary: Shows total material quantities issued from the beginning until today across Solar Panels, Inverters, ACDB / DCDB, Cables, GI Structure, and Other Materials\n• Individual + Bulk Outward Unified: Combines Individual and Bulk Material Outwards without duplicate counting, excludes cancelled entries, and subtracts confirmed material returns\n• Live Auto-Refresh & Vendor Isolation: Updates automatically after every new material issue, scoped strictly per Sub Vendor',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.61.apk',
      'e853338a9b296fac5d1777882b4d13193dbd0d2e478febb937fddb709e87a4d1',
      88863890,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
