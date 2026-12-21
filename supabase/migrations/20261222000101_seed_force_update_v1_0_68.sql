-- ==============================================================================
-- Migration 101: Seed Mandatory Force Update Policy for SIYA ONE v1.0.68 (Build 69)
-- ==============================================================================
-- Ships:
--   - Age, Full Property Address, and Applicant / Old Consumer Signature upload columns in Sub Vendor Change of Name
--   - Clean 2-page Stamp Paper Self Undertaking PDF without mid-word breaks
--   - In-app Admin/Staff document viewer & status update protection preserving uploaded document URLs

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
    '1.0.68',
    69,
    69,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.68)',
    'Update to SIYA ONE v1.0.68 for Change of Name Age, Property Address & Customer Signature uploads plus 2-page Stamp Paper PDF & Admin/Staff document viewer.',
    E'• Change of Name Form Upgrades: Added Age, Full Property Address, and Applicant / Old Consumer Signature upload columns with automatic background cleanup\n• 2-Page Stamp Paper Self Undertaking PDF: Restored legible 10.5pt layout across 2 pages without broken mid-word wraps\n• Reliable Admin/Staff Document Viewer: View, preview & download all uploaded PDFs and images without status updates overwriting links',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.68.apk',
    '2fdd0d39a4a205461a012533ec0d75628fcaaf5ad1203e0a273faf10f2857c44',
    90766797,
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
      '1.0.68',
      69,
      69,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.68)',
      'Update to SIYA ONE v1.0.68 for Change of Name Age, Property Address & Customer Signature uploads plus 2-page Stamp Paper PDF & Admin/Staff document viewer.',
      E'• Change of Name Form Upgrades: Added Age, Full Property Address, and Applicant / Old Consumer Signature upload columns with automatic background cleanup\n• 2-Page Stamp Paper Self Undertaking PDF: Restored legible 10.5pt layout across 2 pages without broken mid-word wraps\n• Reliable Admin/Staff Document Viewer: View, preview & download all uploaded PDFs and images without status updates overwriting links',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.68.apk',
      '2fdd0d39a4a205461a012533ec0d75628fcaaf5ad1203e0a273faf10f2857c44',
      90766797,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
