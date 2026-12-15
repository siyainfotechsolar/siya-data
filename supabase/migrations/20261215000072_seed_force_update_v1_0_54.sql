-- ==============================================================================
-- Migration 072: Seed Mandatory Force Update Policy for SIYA ONE v1.0.54 (Build 55)
-- ==============================================================================
-- Ships:
--   - Centralized Notification System (Notification Bell, Notification Centre,
--     Admin Broadcast & Audit Trail, role-based routing, deduplication)
--   - Firebase Cloud Messaging (FCM) Android Push Notifications
--   - PM Surya Ghar Registration Manager & v1.0.53 Realtime Sync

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
    '1.0.54',
    55,
    55,
    true,
    'mandatory',
    'Mandatory SIYA ONE Update (v1.0.54)',
    'Update to SIYA ONE v1.0.54 for Centralized Notifications (Notification Bell + Inbox + Firebase Android Push Alerts + Admin Broadcast & Audit Trail) and PM Surya Ghar Registration Manager.',
    E'• Centralized Notification System: Notification Bell with live unread badge, Notification Centre across Home & Sub-Vendor Portal, Role-Based alerts, Search/Filters & Mark All Read\n• Firebase Android Push Alerts (FCM): Foreground, background & closed-app push notifications with privacy-safe lock-screen previews, deep-link navigation & automatic retry audit logs\n• PM Surya Ghar Registration Manager: Full branch/village access, document workflows, Cash vs Loan tracking & mobile dashboard module',
    NULL,
    'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.54.apk',
    '69bec6770778432170865ae01b975d69eec3b883c2f64acf12992a2dd37838f0',
    88338354,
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
      '1.0.54',
      55,
      55,
      true,
      'mandatory',
      'Mandatory SIYA ONE Update (v1.0.54)',
      'Update to SIYA ONE v1.0.54 for Centralized Notifications (Notification Bell + Inbox + Firebase Android Push Alerts + Admin Broadcast & Audit Trail) and PM Surya Ghar Registration Manager.',
      E'• Centralized Notification System: Notification Bell with live unread badge, Notification Centre across Home & Sub-Vendor Portal, Role-Based alerts, Search/Filters & Mark All Read\n• Firebase Android Push Alerts (FCM): Foreground, background & closed-app push notifications with privacy-safe lock-screen previews, deep-link navigation & automatic retry audit logs\n• PM Surya Ghar Registration Manager: Full branch/village access, document workflows, Cash vs Loan tracking & mobile dashboard module',
      'https://siyainfotechsolar.github.io/siya-data/siya-solar-v1.0.54.apk',
      '69bec6770778432170865ae01b975d69eec3b883c2f64acf12992a2dd37838f0',
      88338354,
      'published',
      now(),
      'System Release'
    );
  END IF;
END $$;
