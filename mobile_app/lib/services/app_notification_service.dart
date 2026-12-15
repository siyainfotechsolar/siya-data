import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'sub_vendor_service.dart';
import 'supabase_service.dart';

/// Centralized Notification Service for SIYA ONE Android App (Admin, Staff & Sub-Vendor).
class AppNotificationService {
  static SupabaseClient? get _clientOrNull {
    try {
      return SupabaseService.client;
    } catch (_) {
      return null;
    }
  }

  /// Fetch current authenticated user's authorized notifications, deduplicated across
  /// central `app_notifications` and (if Sub-Vendor) legacy `sub_vendor_notifications`.
  static Future<List<AppNotificationItem>> fetchMyNotifications({
    String? vendorId,
    int limit = 150,
  }) async {
    final client = _clientOrNull;
    if (client == null) return [];

    List<AppNotificationItem> central = [];
    try {
      final res = await client
          .from('app_notifications')
          .select('*')
          .order('created_at', ascending: false)
          .limit(limit);
      central = (res as List<dynamic>)
          .map((e) => AppNotificationItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchMyNotifications central fallback ($e)');
    }

    List<AppNotificationItem> legacySv = [];
    if (vendorId != null && vendorId.isNotEmpty) {
      try {
        final rawSv = await SubVendorService.fetchNotifications(vendorId);
        legacySv = rawSv.map(AppNotificationItem.fromSubVendorNotification).toList();
      } catch (_) {}
    }

    return NotificationDeduplicator.mergeAndSort(central, legacySv);
  }

  static Future<void> markRead(AppNotificationItem item) async {
    final client = _clientOrNull;
    if (client == null) return;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    if (!item.isLegacySubVendorSource) {
      try {
        await client
            .from('app_notifications')
            .update({'is_read': true, 'read_at': nowIso})
            .eq('id', item.id);
      } catch (_) {}
    }

    final legacyId = item.isLegacySubVendorSource
        ? item.id
        : item.metadata['legacy_svn_id']?.toString();
    if (legacyId != null && legacyId.isNotEmpty) {
      await SubVendorService.markNotificationRead(legacyId);
    }
  }

  static Future<void> markAllRead({String? vendorId}) async {
    final client = _clientOrNull;
    if (client == null) return;
    final uid = SupabaseService.currentUser?.id;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    try {
      if (uid != null && uid.isNotEmpty && (vendorId == null || vendorId.isEmpty)) {
        await client
            .from('app_notifications')
            .update({'is_read': true, 'read_at': nowIso})
            .eq('recipient_user_id', uid)
            .eq('is_read', false);
      } else if (vendorId != null && vendorId.isNotEmpty) {
        await client
            .from('app_notifications')
            .update({'is_read': true, 'read_at': nowIso})
            .or('recipient_vendor_id.eq.$vendorId${uid != null ? ',recipient_user_id.eq.$uid' : ''}')
            .eq('is_read', false);
      }
    } catch (_) {}

    if (vendorId != null && vendorId.isNotEmpty) {
      await SubVendorService.markAllNotificationsRead(vendorId);
    }
  }

  /// Subscribes cleanly to Realtime changes on `app_notifications` (+ `sub_vendor_notifications` for vendors).
  static RealtimeChannel? subscribeMyNotifications({
    String? vendorId,
    required void Function() onChanged,
  }) {
    final client = _clientOrNull;
    if (client == null) return null;
    try {
      final channelName = 'app_notif_mobile_${SupabaseService.currentUser?.id ?? vendorId ?? 'anon'}';
      final channel = client.channel(channelName);
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'app_notifications',
        callback: (_) => onChanged(),
      );
      if (vendorId != null && vendorId.isNotEmpty) {
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sub_vendor_notifications',
          callback: (_) => onChanged(),
        );
      }
      channel.subscribe();
      return channel;
    } catch (_) {
      return null;
    }
  }

  /// Triggers the FCM Edge Function asynchronously to dispatch pending push alerts.
  static Future<void> dispatchPendingPushNotifications({List<String>? notificationIds}) async {
    final client = _clientOrNull;
    if (client == null) return;
    try {
      await client.functions.invoke(
        'send-push-notification',
        body: notificationIds != null ? {'notification_ids': notificationIds} : {},
      );
    } catch (e) {
      debugPrint('Notice: push dispatch skipped/deferred ($e)');
    }
  }

  // ---------------------------------------------------------------------------
  // ADMIN NOTIFICATION MANAGEMENT & AUDIT TRAIL
  // ---------------------------------------------------------------------------

  static Future<List<AppNotificationItem>> adminFetchAuditHistory({
    String? roleFilter,
    String? moduleFilter,
    String? deliveryStatusFilter,
    DateTime? fromDate,
    DateTime? toDate,
    int limit = 200,
  }) async {
    final client = _clientOrNull;
    if (client == null) return [];
    try {
      var query = client.from('app_notifications').select('*');
      if (roleFilter != null && roleFilter != 'All') {
        query = query.eq('recipient_role', roleFilter);
      }
      if (moduleFilter != null && moduleFilter != 'All') {
        query = query.eq('module_name', moduleFilter);
      }
      if (deliveryStatusFilter != null && deliveryStatusFilter != 'All') {
        query = query.eq('delivery_status', deliveryStatusFilter);
      }
      if (fromDate != null) {
        query = query.gte('created_at', DateTime(fromDate.year, fromDate.month, fromDate.day).toUtc().toIso8601String());
      }
      if (toDate != null) {
        query = query.lte('created_at', DateTime(toDate.year, toDate.month, toDate.day, 23, 59, 59).toUtc().toIso8601String());
      }
      final res = await query.order('created_at', ascending: false).limit(limit);
      return (res as List<dynamic>)
          .map((e) => AppNotificationItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: adminFetchAuditHistory ($e)');
      return [];
    }
  }

  static Future<List<AppNotificationDeliveryLog>> adminFetchDeliveryLogs(String notificationId) async {
    final client = _clientOrNull;
    if (client == null) return [];
    try {
      final res = await client
          .from('app_notification_delivery_logs')
          .select('*')
          .eq('notification_id', notificationId)
          .order('created_at', ascending: false);
      return (res as List<dynamic>)
          .map((e) => AppNotificationDeliveryLog.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: adminFetchDeliveryLogs ($e)');
      return [];
    }
  }

  static Future<int> adminSendNotification({
    required String targetMode,
    String? targetRole,
    List<String>? staffUserIds,
    List<String>? vendorIds,
    String notificationType = AppNotificationTypes.adminAnnouncement,
    String moduleName = AppNotificationModules.systemAnnouncement,
    required String title,
    required String message,
    String? referenceType,
    String? referenceId,
    String? referenceLabel,
    String? routeTarget,
  }) async {
    final client = _clientOrNull;
    if (client == null) throw StateError('Supabase not initialized');
    final res = await client.rpc(
      'admin_send_app_notification',
      params: {
        'p_target_mode': targetMode,
        'p_target_role': targetRole,
        'p_staff_user_ids': staffUserIds,
        'p_vendor_ids': vendorIds,
        'p_notification_type': notificationType,
        'p_module_name': moduleName,
        'p_title': title.trim(),
        'p_message': message.trim(),
        'p_reference_type': referenceType,
        'p_reference_id': referenceId,
        'p_reference_label': referenceLabel,
        'p_route_target': routeTarget ?? moduleName,
      },
    );
    unawaited(dispatchPendingPushNotifications());
    return (res as num?)?.toInt() ?? 0;
  }

  static Future<int> adminRetryFailedPush({List<String>? notificationIds}) async {
    final client = _clientOrNull;
    if (client == null) return 0;
    final res = await client.rpc(
      'admin_retry_failed_notifications',
      params: {'p_notification_ids': notificationIds},
    );
    await dispatchPendingPushNotifications(notificationIds: notificationIds);
    return (res as num?)?.toInt() ?? 0;
  }

  static Future<List<Map<String, dynamic>>> adminFetchSelectableUsers() async {
    final client = _clientOrNull;
    if (client == null) return [];
    try {
      final res = await client
          .from('profiles')
          .select('id, full_name, email, role, is_active')
          .eq('is_active', true)
          .order('full_name', ascending: true);
      return (res as List<dynamic>).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }
}
