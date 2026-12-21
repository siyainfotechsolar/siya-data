-- ==============================================================================
-- Migration 096: Seed Mandatory Force Update Policy for SIYA ONE v1.0.65 (Build 66)
-- ==============================================================================
-- Ships:
--   - Simplified Central Task Manager UI (Pending vs Completed tabs across Web & Mobile)
--   - 1-Tap Start & Complete buttons on Mobile cards with Staff Name, Remarks & Proof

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
    '1.0.65',
    66,
    66,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.65)',
    'Update to SIYA ONE v1.0.65 for the simplified Central Task Manager with Pending/Completed tabs and 1-tap Start & Complete for all Staff.',
    E'• Simplified Central Task Manager: Clean Pending vs Completed tabs so completed tasks automatically move out of Pending\n• 1-Tap Start & Complete: Staff can claim & complete tasks directly from cards with short remarks, proof upload, and Staff name tracking\n• Admin Overview: Clear Total Pending, In Progress & Completed counts',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.65.apk',
    '22ccfb4ec1312910f7535094f7dff6bf85024d7d7d1155c1a25f9d3258622a26',
    89191946,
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
      '1.0.65',
      66,
      66,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.65)',
      'Update to SIYA ONE v1.0.65 for the simplified Central Task Manager with Pending/Completed tabs and 1-tap Start & Complete for all Staff.',
      E'• Simplified Central Task Manager: Clean Pending vs Completed tabs so completed tasks automatically move out of Pending\n• 1-Tap Start & Complete: Staff can claim & complete tasks directly from cards with short remarks, proof upload, and Staff name tracking\n• Admin Overview: Clear Total Pending, In Progress & Completed counts',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.65.apk',
      '22ccfb4ec1312910f7535094f7dff6bf85024d7d7d1155c1a25f9d3258622a26',
      89191946,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
