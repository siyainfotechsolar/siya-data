-- ==============================================================================
-- Migration 082: Seed Mandatory Force Update Policy for SIYA ONE v1.0.58 (Build 59)
-- ==============================================================================
-- Ships:
--   - Official SIYA ONE unified branding across Android, Web Panel, Receipts & Reports
--   - Sales Person Unified Login & full Android "+ Add New Lead" with bulk document upload
--   - Admin User Login ID/Password/Branch/Status controls & PM Surya Ghar "On Hold" status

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
    '1.0.58',
    59,
    59,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.58)',
    'Update to SIYA ONE v1.0.58 for unified SIYA ONE branding, Sales Person Login & Lead Upload with bulk documents, and PM Surya Ghar workflow enhancements.',
    E'• Official SIYA ONE Branding: Unified SIYA ONE name across Android launcher, screens, receipts & reports\n• Sales Person Login & Lead Upload: Dedicated Sales Person dashboard with + Add New Lead, bulk docs (PDF/JPG/PNG), consumer duplicate check & On Hold status\n• Admin Login & Permission Controls: Manage Login IDs, Password resets, Branch assignments & active status across roles',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.58.apk',
    '185df0b55fe7ed77773b73a66a5534b5826ac4f8f3c1c6b513fa2bb76009f87c',
    88617158,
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
      '1.0.58',
      59,
      59,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.58)',
      'Update to SIYA ONE v1.0.58 for unified SIYA ONE branding, Sales Person Login & Lead Upload with bulk documents, and PM Surya Ghar workflow enhancements.',
      E'• Official SIYA ONE Branding: Unified SIYA ONE name across Android launcher, screens, receipts & reports\n• Sales Person Login & Lead Upload: Dedicated Sales Person dashboard with + Add New Lead, bulk docs (PDF/JPG/PNG), consumer duplicate check & On Hold status\n• Admin Login & Permission Controls: Manage Login IDs, Password resets, Branch assignments & active status across roles',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.58.apk',
      '185df0b55fe7ed77773b73a66a5534b5826ac4f8f3c1c6b513fa2bb76009f87c',
      88617158,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
