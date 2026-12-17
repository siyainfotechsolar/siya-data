-- ==============================================================================
-- Migration 076: Seed Mandatory Force Update Policy for SIYA ONE v1.0.55 (Build 56)
-- ==============================================================================
-- Ships:
--   - Unified GST Liability & Settlement Accuracy (credits unallocated Material
--     Outward Input GST across Settlement, Ledger & PDFs)
--   - Output GST Total & Input GST Total pills directly on Sub-Vendor Dashboard
--   - PM Surya Ghar inline Quick Add Village & Document Upload in customer form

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
    '1.0.55',
    56,
    56,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.55)',
    'Update to SIYA ONE v1.0.55 for Unified Output & Input GST Totals on Dashboard/Settlement, Inline Add Village & Document Upload in PM Surya Ghar, and Live FCM Push Fixes.',
    E'• Unified GST & Settlement Accuracy: Unallocated Material Outward ITC is now credited across Settlement, Ledger & PDF, with Output GST Total & Input GST Total shown directly on Home Dashboard\n• PM Surya Ghar Manager: Inline Quick Add Village & Document Upload directly inside the registration form\n• Centralized Notifications & Stability: Verified FCM push alerts across Admin & Sub-Vendor accounts',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.55.apk',
    'b0c7a3cc9b8d513e3e96c45907d2f99068a868f414e2973d7bb11d895fe1ab1e',
    88420346,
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
      '1.0.55',
      56,
      56,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.55)',
      'Update to SIYA ONE v1.0.55 for Unified Output & Input GST Totals on Dashboard/Settlement, Inline Add Village & Document Upload in PM Surya Ghar, and Live FCM Push Fixes.',
      E'• Unified GST & Settlement Accuracy: Unallocated Material Outward ITC is now credited across Settlement, Ledger & PDF, with Output GST Total & Input GST Total shown directly on Home Dashboard\n• PM Surya Ghar Manager: Inline Quick Add Village & Document Upload directly inside the registration form\n• Centralized Notifications & Stability: Verified FCM push alerts across Admin & Sub-Vendor accounts',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.55.apk',
      'b0c7a3cc9b8d513e3e96c45907d2f99068a868f414e2973d7bb11d895fe1ab1e',
      88420346,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
