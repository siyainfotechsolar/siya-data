-- ==============================================================================
-- Migration 100: Seed Mandatory Force Update Policy for SIYA ONE v1.0.67 (Build 68)
-- ==============================================================================
-- Ships:
--   - Sub Vendor Change of Name PDF Preview, Download PDF, Print & WhatsApp PDF Share
--   - Clean 2-word name splitting (no duplicate Father/Husband surname) & single-page Stamp Paper layout
--   - Read-only lock preventing Sub Vendor modifications to approved/completed applications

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
    '1.0.67',
    68,
    68,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.67)',
    'Update to SIYA ONE v1.0.67 for Sub Vendor Change of Name PDF Preview, Download PDF, Print & WhatsApp PDF Share plus clean single-page Stamp Paper Self Undertaking.',
    E'• Sub Vendor Change of Name PDF: Preview complete Form U + Annexure A + Form X + Stamp Paper PDF before downloading or printing\n• Download, Print & WhatsApp Share: Direct PDF download, Android/Web print, and WhatsApp PDF file sharing\n• Clean Stamp Paper Layout & Read-Only Completed Lock: Proper First/Father/Surname columns, single-page Stamp Paper undertaking without broken words, and read-only lock on finalized applications',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.67.apk',
    'ca3452889e1ff19bef30b176c9796a683d6511cd68cec21b4ce2bee5b4630631',
    90766781,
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
      '1.0.67',
      68,
      68,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.67)',
      'Update to SIYA ONE v1.0.67 for Sub Vendor Change of Name PDF Preview, Download PDF, Print & WhatsApp PDF Share plus clean single-page Stamp Paper Self Undertaking.',
      E'• Sub Vendor Change of Name PDF: Preview complete Form U + Annexure A + Form X + Stamp Paper PDF before downloading or printing\n• Download, Print & WhatsApp Share: Direct PDF download, Android/Web print, and WhatsApp PDF file sharing\n• Clean Stamp Paper Layout & Read-Only Completed Lock: Proper First/Father/Surname columns, single-page Stamp Paper undertaking without broken words, and read-only lock on finalized applications',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.67.apk',
      'ca3452889e1ff19bef30b176c9796a683d6511cd68cec21b4ce2bee5b4630631',
      90766781,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
