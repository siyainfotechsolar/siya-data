-- ==============================================================================
-- Migration 066: Seed Mandatory Force Update Policy for SIYA ONE v1.0.52 (Build 53)
-- ==============================================================================
-- Adds Sub-Vendor Customer Receivables Separate Accounts directly on the Android
-- Home Dashboard (Total Receivables, Margin Receipt, Customer Cash, Loan Account,
-- Other Receivables, Overdue separation, and Customer-wise Transaction Lists).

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
    '1.0.52',
    53,
    53,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.52)',
    'Update to SIYA ONE v1.0.52 for Customer Receivables Separate Accounts directly on the Sub-Vendor Home Dashboard (Total Receivables, Margin Receipt, Customer Cash, Loan Account, Other Receivables, Overdue separation, and customer-wise transaction drill-downs).',
    E'• Customer Receivables Separate Accounts on Sub-Vendor Home Dashboard: Overall Summary + 5 separate clickable cards (Total Receivables, Margin Receipt, Customer Cash, Loan Account, Other Receivables) with Overdue kept separate\n• Customer-wise Details & Separate Category Transaction Lists with Receipt/Txn ID, Mode, UTR/Ref, Date, Total, Received, Pending & Status\n• Strict Loan Sanction vs Loan Disbursement separation, deduplicated Margin Receipts & Admin Review flagging for uncategorized records',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.52.apk',
    '83646d79b727390e9d78fe40bf06a8cf7d57cc3e2d773958a497286b669d0cb3',
    86464551,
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
      '1.0.52',
      53,
      53,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.52)',
      'Update to SIYA ONE v1.0.52 for Customer Receivables Separate Accounts directly on the Sub-Vendor Home Dashboard (Total Receivables, Margin Receipt, Customer Cash, Loan Account, Other Receivables, Overdue separation, and customer-wise transaction drill-downs).',
      E'• Customer Receivables Separate Accounts on Sub-Vendor Home Dashboard: Overall Summary + 5 separate clickable cards (Total Receivables, Margin Receipt, Customer Cash, Loan Account, Other Receivables) with Overdue kept separate\n• Customer-wise Details & Separate Category Transaction Lists with Receipt/Txn ID, Mode, UTR/Ref, Date, Total, Received, Pending & Status\n• Strict Loan Sanction vs Loan Disbursement separation, deduplicated Margin Receipts & Admin Review flagging for uncategorized records',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.52.apk',
      '83646d79b727390e9d78fe40bf06a8cf7d57cc3e2d773958a497286b669d0cb3',
      86464551,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
