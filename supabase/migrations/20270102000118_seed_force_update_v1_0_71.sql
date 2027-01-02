-- ==============================================================================
-- Migration 118: Seed Mandatory Force Update Policy for SIYA ONE v1.0.71 (Build 72)
-- ==============================================================================
-- Ships:
--   - Dedicated Inverter Data Collector role (inverter_data) & isolated UI
--   - All 287 PM Surya Ghar portal sites flagged for Inverter Data collection
--   - Sub Vendor Inverter list excluding unregistered pre-portal leads
--   - Customer Site GPS Location Capture, Verify, Google Maps Navigation & WhatsApp Sharing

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
    '1.0.71',
    72,
    72,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.71)',
    'Update to SIYA ONE v1.0.71 for dedicated Inverter Data Collector login isolation, all 287 PM Surya Ghar portal sites, Sub Vendor lead filtering, and Customer Site GPS Location Capture & Google Maps Sharing.',
    E'• Dedicated Inverter Data Collector Login (inverter_data): Shows ONLY Inverter Data collection across Android & Web\n• PM Surya Ghar Portal Sites (287 Sites): Full site list ready for inverter barcode scan & JPEG upload\n• Sub Vendor Filtering: Shows assigned work sites only (excludes unregistered pre-portal leads)\n• Customer Site GPS Location & Sharing: Capture live GPS or manual pin, view/navigate in Google Maps & share via WhatsApp',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.71.apk',
    'b4a48aa867bf08a4c0198d23cadacf55038595fa8209628a4f780c79a85d61fe',
    79971879,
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
      '1.0.71',
      72,
      72,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.71)',
      'Update to SIYA ONE v1.0.71 for dedicated Inverter Data Collector login isolation, all 287 PM Surya Ghar portal sites, Sub Vendor lead filtering, and Customer Site GPS Location Capture & Google Maps Sharing.',
      E'• Dedicated Inverter Data Collector Login (inverter_data): Shows ONLY Inverter Data collection across Android & Web\n• PM Surya Ghar Portal Sites (287 Sites): Full site list ready for inverter barcode scan & JPEG upload\n• Sub Vendor Filtering: Shows assigned work sites only (excludes unregistered pre-portal leads)\n• Customer Site GPS Location & Sharing: Capture live GPS or manual pin, view/navigate in Google Maps & share via WhatsApp',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.71.apk',
      'b4a48aa867bf08a4c0198d23cadacf55038595fa8209628a4f780c79a85d61fe',
      79971879,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
