-- ==============================================================================
-- Migration 065: Seed Mandatory Force Update Policy for SIYA ONE v1.0.51 (Build 52)
-- ==============================================================================
-- Unified Sub-Vendor calculation engine across all 10 sections, Android
-- Sub-Vendor login auto-linking & data accuracy fixes, paginated fetches,
-- offline cache recovery, realtime sync & RLS security hardening.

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
    '1.0.51',
    52,
    52,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.51)',
    'Update to SIYA ONE v1.0.51 for unified Sub-Vendor financial calculations, improved Sub-Vendor Android login & data accuracy, realtime sync, offline fallback, and all 6 Admin Sub-Vendor Entry Forms.',
    E'• Unified Sub-Vendor financial engine across Dashboard, Outwards, Customer Payments, Payouts, Ledgers, Monthly Statements & PDF/Excel Exports\n• Upgraded Sub-Vendor Android Login with reliable auto-linking, paginated loading, offline snapshot fallback & expanded Profile/Query threads\n• Tightened Row Level Security (RLS) and realtime sync across Sub-Vendor tables alongside Mandatory Force Update',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.51.apk',
    'ffa8240291006d6137aac2de045ffbb450dfd35e4077e5cf43e122622cdf84f5',
    86218751,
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
      '1.0.51',
      52,
      52,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.51)',
      'Update to SIYA ONE v1.0.51 for unified Sub-Vendor financial calculations, improved Sub-Vendor Android login & data accuracy, realtime sync, offline fallback, and all 6 Admin Sub-Vendor Entry Forms.',
      E'• Unified Sub-Vendor financial engine across Dashboard, Outwards, Customer Payments, Payouts, Ledgers, Monthly Statements & PDF/Excel Exports\n• Upgraded Sub-Vendor Android Login with reliable auto-linking, paginated loading, offline snapshot fallback & expanded Profile/Query threads\n• Tightened Row Level Security (RLS) and realtime sync across Sub-Vendor tables alongside Mandatory Force Update',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.51.apk',
      'ffa8240291006d6137aac2de045ffbb450dfd35e4077e5cf43e122622cdf84f5',
      86218751,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
