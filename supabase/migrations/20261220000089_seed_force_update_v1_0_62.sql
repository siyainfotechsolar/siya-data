-- ==============================================================================
-- Migration 089: Seed Mandatory Force Update Policy for SIYA ONE v1.0.62 (Build 63)
-- ==============================================================================
-- Ships:
--   - Accurate 6-category Sub Vendor Dashboard material classification for real-world
--     item names/spellings (e.g. "waree 540w", "polycab inveter 3.6kw", "acdc-l&t",
--     "gp pipe", and separating "cable trey" into Other Materials).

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
    '1.0.62',
    63,
    63,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.62)',
    'Update to SIYA ONE v1.0.62 for accurate Sub Vendor material classification across Solar Panels, Inverters, ACDB/DCDB, Cables, GI Structure & Other Materials.',
    E'• Accurate Material Category Counts: Correctly classifies real-world item names & spellings (e.g. "waree 540w", "polycab inveter 3.6kw", "acdc-l&t", "gp pipe", and "cable trey")\n• Exact Cumulative Totals: Combines Individual + Bulk Material Outwards (net of confirmed returns) from beginning until today',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.62.apk',
    '24e108d29effe9f2a41dce1ab07e24aab23d51bd7a73b34291492ccf34b344ae',
    88863894,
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
      '1.0.62',
      63,
      63,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.62)',
      'Update to SIYA ONE v1.0.62 for accurate Sub Vendor material classification across Solar Panels, Inverters, ACDB/DCDB, Cables, GI Structure & Other Materials.',
      E'• Accurate Material Category Counts: Correctly classifies real-world item names & spellings (e.g. "waree 540w", "polycab inveter 3.6kw", "acdc-l&t", "gp pipe", and "cable trey")\n• Exact Cumulative Totals: Combines Individual + Bulk Material Outwards (net of confirmed returns) from beginning until today',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.62.apk',
      '24e108d29effe9f2a41dce1ab07e24aab23d51bd7a73b34291492ccf34b344ae',
      88863894,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
