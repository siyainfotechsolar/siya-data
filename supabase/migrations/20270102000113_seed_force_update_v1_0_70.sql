-- ==============================================================================
-- Migration 113: Seed Mandatory Force Update Policy for SIYA ONE v1.0.70 (Build 71)
-- ==============================================================================
-- Ships:
--   - PM Surya Ghar Inverter Data Upload with Barcode/QR Scanner & JPEG Serial Photo
--   - Custom Manufacturers (Polycab, Servotech, Fujiyama, V-Sole, Cathode, Waaree, Xwatt) + Add Company
--   - Sub Vendor access to upload/edit inverter data for their own customers
--   - Global database-level duplicate serial protection & Excel Export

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
    '1.0.70',
    71,
    71,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.70)',
    'Update to SIYA ONE v1.0.70 for the PM Surya Ghar Inverter Data Upload module with Barcode/QR Scanner, JPEG Serial Photo upload, custom Manufacturer & Add Company options, Sub Vendor customer upload support, and duplicate serial protection.',
    E'• PM Surya Ghar Inverter Data Upload: Barcode/QR Scanner + manual serial entry with mandatory JPEG photo upload & preview\n• Preloaded Manufacturer Companies (Polycab, Servotech, Fujiyama, V-Sole, Cathode, Waaree, Xwatt) + Add Company option\n• Sub Vendor Access: Sub Vendors can scan and upload inverter details for their own customers\n• Global Duplicate Serial Prevention & Excel Export across Android and Admin Web Panel',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.70.apk',
    'e57dad0665ed3c313581b3188ce08a9a1ba72d51d7e70e456695d482521355bb',
    79757788,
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
      '1.0.70',
      71,
      71,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.70)',
      'Update to SIYA ONE v1.0.70 for the PM Surya Ghar Inverter Data Upload module with Barcode/QR Scanner, JPEG Serial Photo upload, custom Manufacturer & Add Company options, Sub Vendor customer upload support, and duplicate serial protection.',
      E'• PM Surya Ghar Inverter Data Upload: Barcode/QR Scanner + manual serial entry with mandatory JPEG photo upload & preview\n• Preloaded Manufacturer Companies (Polycab, Servotech, Fujiyama, V-Sole, Cathode, Waaree, Xwatt) + Add Company option\n• Sub Vendor Access: Sub Vendors can scan and upload inverter details for their own customers\n• Global Duplicate Serial Prevention & Excel Export across Android and Admin Web Panel',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.70.apk',
      'e57dad0665ed3c313581b3188ce08a9a1ba72d51d7e70e456695d482521355bb',
      79757788,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
