import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'supabase_service.dart';

/// Service managing Configurable GST Slabs, Notifications, Disputes/Queries,
/// Permanent Transaction Audit Trail, Private Receipt Storage, and Last Login tracking.
class SubVendorPortalService {
  static const String _slabsTable = 'sub_vendor_gst_slabs';
  static const String _notificationsTable = 'sub_vendor_notifications';
  static const String _queriesTable = 'sub_vendor_queries';
  static const String _queryMessagesTable = 'sub_vendor_query_messages';
  static const String _auditTable = 'sub_vendor_transaction_audit';
  static const String _bucketName = 'sub-vendor-documents';

  static final List<SubVendorGstSlab> _defaultSlabs = const [
    SubVendorGstSlab(id: 'slab-0', rate: 0.0, label: '0% GST', taxCategory: 'TAXABLE', displayOrder: 1),
    SubVendorGstSlab(id: 'slab-5', rate: 5.0, label: '5% GST', taxCategory: 'TAXABLE', isDefault: true, displayOrder: 2),
    SubVendorGstSlab(id: 'slab-12', rate: 12.0, label: '12% GST', taxCategory: 'TAXABLE', displayOrder: 3),
    SubVendorGstSlab(id: 'slab-18', rate: 18.0, label: '18% GST', taxCategory: 'TAXABLE', displayOrder: 4),
    SubVendorGstSlab(id: 'slab-28', rate: 28.0, label: '28% GST', taxCategory: 'TAXABLE', displayOrder: 5),
    SubVendorGstSlab(id: 'slab-exempt', rate: 0.0, label: 'Exempt', taxCategory: 'EXEMPT', displayOrder: 6),
    SubVendorGstSlab(id: 'slab-nil', rate: 0.0, label: 'Nil-Rated', taxCategory: 'NIL_RATED', displayOrder: 7),
  ];

  static final List<SubVendorNotification> _inMemoryNotifications = [];
  static final List<SubVendorQuery> _inMemoryQueries = [];
  static final List<SubVendorTransactionAudit> _inMemoryAudits = [];

  // ---------------------------------------------------------------------------
  // 1. CONFIGURABLE GST SLABS
  // ---------------------------------------------------------------------------
  static Future<List<SubVendorGstSlab>> fetchGstSlabs({bool activeOnly = true}) async {
    try {
      var q = SupabaseService.client.from(_slabsTable).select();
      if (activeOnly) q = q.eq('is_active', true);
      final res = await q.order('display_order', ascending: true).order('rate', ascending: true);
      final list = (res as List<dynamic>)
          .map((e) => SubVendorGstSlab.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (list.isNotEmpty) return list;
    } catch (e) {
      debugPrint('Notice: fetchGstSlabs fallback ($e)');
    }
    return _defaultSlabs.where((s) => !activeOnly || s.isActive).toList();
  }

  static Future<SubVendorGstSlab> saveGstSlab({
    required double rate,
    required String label,
    String taxCategory = 'TAXABLE',
    bool isActive = true,
    int displayOrder = 10,
  }) async {
    try {
      final res = await SupabaseService.client
          .from(_slabsTable)
          .upsert({
            'rate': SubVendorFinancialEngine.round2(rate),
            'label': label.trim(),
            'tax_category': taxCategory.toUpperCase(),
            'is_active': isActive,
            'display_order': displayOrder,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }, onConflict: 'rate,tax_category')
          .select()
          .single();
      return SubVendorGstSlab.fromJson(Map<String, dynamic>.from(res));
    } catch (e) {
      debugPrint('Error saving GST slab: $e');
      rethrow;
    }
  }

  static Future<void> toggleGstSlab(String id, bool isActive) async {
    await SupabaseService.client.from(_slabsTable).update({
      'is_active': isActive,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  // ---------------------------------------------------------------------------
  // 2. LAST LOGIN TRACKING
  // ---------------------------------------------------------------------------
  static Future<void> recordVendorLastLogin() async {
    try {
      await SupabaseService.client.rpc('record_sub_vendor_login');
    } catch (_) {
      // Non-fatal if migration 0055 not applied yet
    }
  }

  // ---------------------------------------------------------------------------
  // 3. NOTIFICATIONS
  // ---------------------------------------------------------------------------
  static Future<List<SubVendorNotification>> fetchNotifications({String? vendorId}) async {
    try {
      var q = SupabaseService.client.from(_notificationsTable).select();
      if (vendorId != null && vendorId.isNotEmpty) {
        q = q.eq('vendor_id', vendorId);
      }
      final res = await q.order('created_at', ascending: false).limit(150);
      return (res as List<dynamic>)
          .map((e) => SubVendorNotification.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchNotifications fallback ($e)');
      return _inMemoryNotifications
          .where((n) => vendorId == null || n.vendorId == vendorId)
          .toList();
    }
  }

  static Future<void> markNotificationRead(String notificationId) async {
    try {
      await SupabaseService.client.from(_notificationsTable).update({
        'is_read': true,
        'read_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', notificationId);
    } catch (_) {}
  }

  static Future<void> markAllNotificationsRead(String vendorId) async {
    try {
      await SupabaseService.client.from(_notificationsTable).update({
        'is_read': true,
        'read_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('vendor_id', vendorId).eq('is_read', false);
    } catch (_) {}
  }

  static Future<int> sendNotification({
    String? vendorId,
    String category = 'ADMIN_NOTICE',
    required String title,
    required String message,
    String? referenceType,
    String? referenceId,
  }) async {
    try {
      final res = await SupabaseService.client.rpc('admin_send_sub_vendor_notification', params: {
        if (vendorId != null) 'p_vendor_id': vendorId,
        'p_category': category,
        'p_title': title,
        'p_message': message,
        if (referenceType != null) 'p_reference_type': referenceType,
        if (referenceId != null) 'p_reference_id': referenceId,
      });
      return (res?['sent_count'] as num?)?.toInt() ?? 1;
    } catch (e) {
      debugPrint('Error sending notification: $e');
      if (e.toString().contains('_isInitialized') || e.toString().contains('initialize')) {
        if (vendorId != null) {
          _inMemoryNotifications.insert(
            0,
            SubVendorNotification(
              id: 'notif-${DateTime.now().millisecondsSinceEpoch}',
              vendorId: vendorId,
              category: category,
              title: title,
              message: message,
              referenceType: referenceType,
              referenceId: referenceId,
              createdAt: DateTime.now(),
            ),
          );
          return 1;
        }
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // 4. DISPUTES / QUERIES
  // ---------------------------------------------------------------------------
  static Future<List<SubVendorQuery>> fetchQueries({String? vendorId}) async {
    try {
      var q = SupabaseService.client
          .from(_queriesTable)
          .select('*, sub_vendor_query_messages(*)');
      if (vendorId != null && vendorId.isNotEmpty) {
        q = q.eq('vendor_id', vendorId);
      }
      final res = await q.order('updated_at', ascending: false);
      return (res as List<dynamic>)
          .map((e) => SubVendorQuery.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchQueries fallback ($e)');
      return _inMemoryQueries
          .where((q) => vendorId == null || q.vendorId == vendorId)
          .toList();
    }
  }

  static Future<SubVendorQuery> submitQuery({
    required String category,
    required String subject,
    required String description,
    String? referenceId,
    String? referenceNumber,
  }) async {
    final res = await SupabaseService.client.rpc('submit_sub_vendor_query', params: {
      'p_category': category,
      'p_subject': subject,
      'p_description': description,
      if (referenceId != null) 'p_reference_id': referenceId,
      if (referenceNumber != null) 'p_reference_number': referenceNumber,
    });
    final row = await SupabaseService.client
        .from(_queriesTable)
        .select('*, sub_vendor_query_messages(*)')
        .eq('id', res['id'].toString())
        .single();
    return SubVendorQuery.fromJson(Map<String, dynamic>.from(row));
  }

  static Future<void> addQueryFollowUp({
    required String queryId,
    required String vendorId,
    required String senderRole,
    required String senderName,
    required String message,
  }) async {
    final uid = SupabaseService.currentUser?.id;
    await SupabaseService.client.from(_queryMessagesTable).insert({
      'query_id': queryId,
      'vendor_id': vendorId,
      'sender_role': senderRole,
      'sender_id': uid,
      'sender_name': senderName,
      'message': message.trim(),
    });
  }

  static Future<void> adminRespondToQuery({
    required String queryId,
    required String status,
    required String responseMessage,
  }) async {
    await SupabaseService.client.rpc('admin_respond_sub_vendor_query', params: {
      'p_query_id': queryId,
      'p_status': status,
      'p_response_message': responseMessage,
    });
  }

  // ---------------------------------------------------------------------------
  // 5. PERMANENT AUDIT HISTORY
  // ---------------------------------------------------------------------------
  static Future<List<SubVendorTransactionAudit>> fetchTransactionAudits({
    String? vendorId,
    String? entityId,
  }) async {
    try {
      var q = SupabaseService.client.from(_auditTable).select();
      if (vendorId != null && vendorId.isNotEmpty) q = q.eq('vendor_id', vendorId);
      if (entityId != null && entityId.isNotEmpty) q = q.eq('entity_id', entityId);
      final res = await q.order('created_at', ascending: false).limit(250);
      return (res as List<dynamic>)
          .map((e) => SubVendorTransactionAudit.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchTransactionAudits fallback ($e)');
      return _inMemoryAudits
          .where((a) =>
              (vendorId == null || a.vendorId == vendorId) &&
              (entityId == null || a.entityId == entityId))
          .toList();
    }
  }

  static void recordLocalAudit(SubVendorTransactionAudit audit) {
    _inMemoryAudits.insert(0, audit);
  }

  static void clearLocalCachesForTesting() {
    _inMemoryNotifications.clear();
    _inMemoryQueries.clear();
    _inMemoryAudits.clear();
  }

  // ---------------------------------------------------------------------------
  // 6. PRIVATE RECEIPT / ATTACHMENT STORAGE (vendor_id SCOPED)
  // ---------------------------------------------------------------------------
  static Future<String> uploadReceiptAttachment({
    required String vendorId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final storagePath = '$vendorId/${DateTime.now().millisecondsSinceEpoch}_$safeName';
    await SupabaseService.client.storage.from(_bucketName).uploadBinary(storagePath, bytes);
    return storagePath;
  }

  static Future<String> getSignedAttachmentUrl(String storagePath) async {
    if (storagePath.startsWith('http')) return storagePath;
    return await SupabaseService.client.storage
        .from(_bucketName)
        .createSignedUrl(storagePath, 3600);
  }
}
