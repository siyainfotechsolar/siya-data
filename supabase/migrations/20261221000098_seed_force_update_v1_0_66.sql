-- ==============================================================================
-- Migration 098: Seed Mandatory Force Update Policy for SIYA ONE v1.0.66 (Build 67)
-- ==============================================================================
-- Ships:
--   - Sub Vendor Customer Quotation & Margin Receipt Viewer (View, Download PDF, Print, WhatsApp Share)
--   - Sub Vendor MSEDCL Change of Name Module Access (Add, Multi-Doc Upload, Office Remarks, Corrected Docs)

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
    '1.0.66',
    67,
    67,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.66)',
    'Update to SIYA ONE v1.0.66 for Sub Vendor Customer Quotations & Margin Receipts (View, Print, Download & WhatsApp Share) plus MSEDCL Change of Name Module access.',
    E'• Sub Vendor Quotations & Margin Receipts: View, Download PDF, Print & Share via WhatsApp directly from Dashboard (read-only with live Received & Pending margin amounts)\n• Sub Vendor Change of Name Module: Submit new applications, upload multiple PDFs/images, track Pending/In Progress/Completed/Rejected statuses, view Office remarks & upload corrected docs\n• Unified Realtime & Notification Routing across Android & Admin Web Panel',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.66.apk',
    'e23b216ca3d3725861e44f6a7fc8d16e00be9457644a3c297e525b12ad7669ab',
    89454138,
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
      '1.0.66',
      67,
      67,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.66)',
      'Update to SIYA ONE v1.0.66 for Sub Vendor Customer Quotations & Margin Receipts (View, Print, Download & WhatsApp Share) plus MSEDCL Change of Name Module access.',
      E'• Sub Vendor Quotations & Margin Receipts: View, Download PDF, Print & Share via WhatsApp directly from Dashboard (read-only with live Received & Pending margin amounts)\n• Sub Vendor Change of Name Module: Submit new applications, upload multiple PDFs/images, track Pending/In Progress/Completed/Rejected statuses, view Office remarks & upload corrected docs\n• Unified Realtime & Notification Routing across Android & Admin Web Panel',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.66.apk',
      'e23b216ca3d3725861e44f6a7fc8d16e00be9457644a3c297e525b12ad7669ab',
      89454138,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
