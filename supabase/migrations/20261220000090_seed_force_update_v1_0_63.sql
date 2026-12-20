-- ==============================================================================
-- Migration 090: Seed Mandatory Force Update Policy for SIYA ONE v1.0.63 (Build 64)
-- ==============================================================================
-- Ships:
--   - Expands complete Solar / Tata system kits (e.g. "tata 3.5kw kit") into
--     6 Solar Panels + 1 Inverter per kit unit on the Sub Vendor Dashboard while
--     keeping Earthing & LA kits in Other Materials.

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
    '1.0.63',
    64,
    64,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.63)',
    'Update to SIYA ONE v1.0.63 for accurate Tata/Solar kit expansion (6 Solar Panels + 1 Inverter per kit) and cumulative material counts.',
    E'• Solar Kit Expansion: Each Solar/Tata system kit (e.g. "tata 3.5kw kit") now accurately counts 6 Solar Panels + 1 Inverter while keeping Earthing & LA kits in Other Materials\n• Verified Production Counts: Combines Individual + Bulk Material Outwards net of confirmed returns from beginning until today',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.63.apk',
    '4ae12a8ba40080fe142ba5303fa3daed27a0b01ebca1ae9d0d2707bfbcdd9c81',
    88880274,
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
      '1.0.63',
      64,
      64,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.63)',
      'Update to SIYA ONE v1.0.63 for accurate Tata/Solar kit expansion (6 Solar Panels + 1 Inverter per kit) and cumulative material counts.',
      E'• Solar Kit Expansion: Each Solar/Tata system kit (e.g. "tata 3.5kw kit") now accurately counts 6 Solar Panels + 1 Inverter while keeping Earthing & LA kits in Other Materials\n• Verified Production Counts: Combines Individual + Bulk Material Outwards net of confirmed returns from beginning until today',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.63.apk',
      '4ae12a8ba40080fe142ba5303fa3daed27a0b01ebca1ae9d0d2707bfbcdd9c81',
      88880274,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
