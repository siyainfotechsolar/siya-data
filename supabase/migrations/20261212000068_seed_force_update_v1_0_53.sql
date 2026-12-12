-- ==============================================================================
-- Migration 068: Seed Mandatory Force Update Policy for SIYA ONE v1.0.53 (Build 54)
-- ==============================================================================
-- Ships Live Sub-Vendor Realtime Sync (token-refresh sync, auto-reconnect,
-- Android lifecycle resume reload, foreground safety sync, live status badge),
-- Date-wise Material Outward grouping with item previews & daily totals,
-- and safe wildcard CRM Customer Payment compatibility.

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
    '1.0.53',
    54,
    54,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.53)',
    'Update to SIYA ONE v1.0.53 for Live Sub-Vendor Realtime Sync (auto-reconnect + resume sync + live badge), crystal-clear Date-wise Material Outward grouping with item previews & daily totals, and Customer Payment sync compatibility.',
    E'• Live Sub-Vendor Realtime Sync: Instant INSERT/UPDATE/DELETE & Site Reassignment updates with token-refresh sync, auto-reconnect, Android lifecycle resume reload, and foreground safety polling\n• Date-wise Material Outward Clarity: Chronological date group headers with daily totals, unified Outward Vouchers + Direct Site Issues timeline, material item previews on cards & Newest/Oldest sort toggle\n• Customer Payment CRM Compatibility: Safe wildcard queries prevent missing optional column errors on production',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.53.apk',
    '2e83a5bccbc7d91b1d52e8b6953d703cfbc6046304eae774c873b6e4ff5d5366',
    86562923,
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
      '1.0.53',
      54,
      54,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.53)',
      'Update to SIYA ONE v1.0.53 for Live Sub-Vendor Realtime Sync (auto-reconnect + resume sync + live badge), crystal-clear Date-wise Material Outward grouping with item previews & daily totals, and Customer Payment sync compatibility.',
      E'• Live Sub-Vendor Realtime Sync: Instant INSERT/UPDATE/DELETE & Site Reassignment updates with token-refresh sync, auto-reconnect, Android lifecycle resume reload, and foreground safety polling\n• Date-wise Material Outward Clarity: Chronological date group headers with daily totals, unified Outward Vouchers + Direct Site Issues timeline, material item previews on cards & Newest/Oldest sort toggle\n• Customer Payment CRM Compatibility: Safe wildcard queries prevent missing optional column errors on production',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.53.apk',
      '2e83a5bccbc7d91b1d52e8b6953d703cfbc6046304eae774c873b6e4ff5d5366',
      86562923,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
