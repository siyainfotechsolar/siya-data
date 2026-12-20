-- ==============================================================================
-- Migration 095: Seed Mandatory Force Update Policy for SIYA ONE v1.0.64 (Build 65)
-- ==============================================================================
-- Ships:
--   - Central Task Manager for All Staff across all 10 SIYA ONE modules
--   - Atomic claim & start lock with Task Taken By + Start Date & Time
--   - Proof upload on completion, full remarks history, and module auto-completion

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
    '1.0.64',
    65,
    65,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.64)',
    'Update to SIYA ONE v1.0.64 for the shared Central Task Manager across all modules, atomic task claim & start tracking, proof upload, and automatic completion.',
    E'• Central Task Manager for All Staff: View all pending tasks across all 10 SIYA ONE modules\n• Atomic Task Claim Lock: Clicking Start marks In Progress with Task Taken By & Start Time to prevent duplicate staff work\n• Proof Upload & History: Attach Photo/PDF proof and track full remarks history',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.64.apk',
    '072b0d166802068dcc1a0c0f3026a7c01a25bd0b308f3c6dd1b29f784625bf30',
    89126414,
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
      '1.0.64',
      65,
      65,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.64)',
      'Update to SIYA ONE v1.0.64 for the shared Central Task Manager across all modules, atomic task claim & start tracking, proof upload, and automatic completion.',
      E'• Central Task Manager for All Staff: View all pending tasks across all 10 SIYA ONE modules\n• Atomic Task Claim Lock: Clicking Start marks In Progress with Task Taken By & Start Time to prevent duplicate staff work\n• Proof Upload & History: Attach Photo/PDF proof and track full remarks history',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.64.apk',
      '072b0d166802068dcc1a0c0f3026a7c01a25bd0b308f3c6dd1b29f784625bf30',
      89126414,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
