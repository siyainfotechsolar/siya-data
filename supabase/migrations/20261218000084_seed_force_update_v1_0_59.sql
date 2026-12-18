-- ==============================================================================
-- Migration 084: Seed Mandatory Force Update Policy for SIYA ONE v1.0.59 (Build 60)
-- ==============================================================================
-- Ships:
--   - Android Admin Sales & Staff Logins (ID & Password) management screen
--   - Official SIYA ONE unified branding & Sales Person PM Surya Ghar Lead Upload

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
    '1.0.59',
    60,
    60,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.59)',
    'Update to SIYA ONE v1.0.59 for mobile Admin Sales & Staff Logins management, unified SIYA ONE branding, and Sales Person PM Surya Ghar lead uploads.',
    E'• Mobile Admin Sales & Staff Logins: Create Sales Login IDs & Passwords, reset passwords, assign branches & copy credentials directly on Android\n• Official SIYA ONE Branding: Unified SIYA ONE name across Android launcher, screens, receipts & reports\n• Sales Person Login & Lead Upload: Dedicated Sales Person dashboard with + Add New Lead & bulk docs (PDF/JPG/PNG)',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.59.apk',
    'd5aec5eb8d6607b9c2b36da16dd65de82f5da86cb15cf103cf2a394c4acb9b70',
    88683306,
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
      '1.0.59',
      60,
      60,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.59)',
      'Update to SIYA ONE v1.0.59 for mobile Admin Sales & Staff Logins management, unified SIYA ONE branding, and Sales Person PM Surya Ghar lead uploads.',
      E'• Mobile Admin Sales & Staff Logins: Create Sales Login IDs & Passwords, reset passwords, assign branches & copy credentials directly on Android\n• Official SIYA ONE Branding: Unified SIYA ONE name across Android launcher, screens, receipts & reports\n• Sales Person Login & Lead Upload: Dedicated Sales Person dashboard with + Add New Lead & bulk docs (PDF/JPG/PNG)',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.59.apk',
      'd5aec5eb8d6607b9c2b36da16dd65de82f5da86cb15cf103cf2a394c4acb9b70',
      88683306,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
