-- ==============================================================================
-- Migration 104: Seed Mandatory Force Update Policy for SIYA ONE v1.0.69 (Build 70)
-- ==============================================================================
-- Ships:
--   - Sub Vendor My Sites -> Customer Details sheet now includes Customer Quotation
--     & Margin Money Receipt with View, Download PDF, Print & WhatsApp Share
--   - Deterministic fallback quotations & pending-safe margin receipts for assigned sites
--   - Accurate Pending Confirmation wording on Margin Receipt PDFs when margin is unpaid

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
    '1.0.69',
    70,
    70,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.69)',
    'Update to SIYA ONE v1.0.69 to view Customer Quotation & Margin Money Receipt directly inside My Sites customer details (View, Download, Print & WhatsApp PDF).',
    E'• My Sites Customer Details Upgrade: Tap any customer in My Sites to view Customer Quotation & Margin Money Receipt with View, Download PDF, Print & WhatsApp Share\n• Synced Existing Customer Quotations & Loan Margin Receipts with live Total, Received & Pending figures\n• Accurate Pending Confirmation wording on Margin Receipt PDFs when margin money is not yet received',
    NULL,
    'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.69.apk',
    'de78e21a6e1a1bd591bdbdc16d851359a88252c8311675daec24a30e637532df',
    90881485,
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
      '1.0.69',
      70,
      70,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.69)',
      'Update to SIYA ONE v1.0.69 to view Customer Quotation & Margin Money Receipt directly inside My Sites customer details (View, Download, Print & WhatsApp PDF).',
      E'• My Sites Customer Details Upgrade: Tap any customer in My Sites to view Customer Quotation & Margin Money Receipt with View, Download PDF, Print & WhatsApp Share\n• Synced Existing Customer Quotations & Loan Margin Receipts with live Total, Received & Pending figures\n• Accurate Pending Confirmation wording on Margin Receipt PDFs when margin money is not yet received',
      'https://raw.githubusercontent.com/siyainfotechsolar/siya-data/main/docs/siya-solar-v1.0.69.apk',
      'de78e21a6e1a1bd591bdbdc16d851359a88252c8311675daec24a30e637532df',
      90881485,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
