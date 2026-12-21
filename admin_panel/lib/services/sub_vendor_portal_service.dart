import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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

  // ---------------------------------------------------------------------------
  // 7. READ-ONLY CUSTOMER PAYMENTS FOR ASSIGNED SITES
  // ---------------------------------------------------------------------------
  static Future<List<VendorCustomerPayment>> fetchAssignedSiteCustomerPayments(
    String vendorId, {
    required List<VendorSiteAssignment> assignments,
  }) async {
    try {
      final client = SupabaseService.client;
      final res = await client
          .from('vendor_customer_payments')
          .select('*, customer:consumer_records(name, consumer_no)')
          .eq('vendor_id', vendorId)
          .order('payment_date', ascending: false);

      final payments = (res as List<dynamic>).map((raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        if (map['customer'] is Map) {
          final c = map['customer'] as Map;
          map['customer_name'] ??= c['name'] ?? c['customer_name'];
          map['consumer_no'] ??= c['consumer_no'] ?? c['consumer_number'];
        }
        return VendorCustomerPayment.fromJson(map);
      }).toList();

      final targetSites = assignments
          .where((a) => a.status.toLowerCase() != 'cancelled' && a.customerId.isNotEmpty)
          .toList();
      final customerIds = targetSites.map((a) => a.customerId).toSet().toList();
      if (customerIds.isNotEmpty) {
        final assignByCust = <String, VendorSiteAssignment>{
          for (final a in targetSites) a.customerId: a,
        };
        final cptRes = await client
            .from('customer_payment_transactions')
            .select('id, customer_id, amount, payment_date, payment_mode, payment_type, reference_number, remarks, status, deleted, verification_status')
            .inFilter('customer_id', customerIds)
            .order('payment_date', ascending: false);

        for (final raw in (cptRes as List<dynamic>)) {
          final row = Map<String, dynamic>.from(raw as Map);
          final amt = (row['amount'] as num?)?.toDouble() ?? 0.0;
          final custId = row['customer_id']?.toString() ?? '';
          final a = assignByCust[custId];
          if (amt <= 0 || a == null) continue;

          final statusRaw = (row['status'] as String? ?? 'Valid').trim();
          final deleted = row['deleted'] == true;
          final verStatus = (row['verification_status'] as String? ?? 'Pending').trim();
          final String resolvedStatus;
          if (deleted || statusRaw.toLowerCase() == 'cancelled') {
            resolvedStatus = 'Cancelled';
          } else if (verStatus.toLowerCase() == 'rejected') {
            resolvedStatus = 'Rejected';
          } else if (verStatus.toLowerCase() == 'void' || statusRaw.toLowerCase() == 'void') {
            resolvedStatus = 'Void';
          } else if (verStatus.toLowerCase() == 'verified' || verStatus.toLowerCase() == 'approved') {
            resolvedStatus = 'Approved';
          } else if (statusRaw.toLowerCase() == 'valid') {
            resolvedStatus = verStatus.isNotEmpty ? verStatus : 'Valid';
          } else {
            resolvedStatus = statusRaw;
          }

          final pDate = row['payment_date'] != null
              ? DateTime.tryParse(row['payment_date'].toString()) ?? DateTime.now()
              : DateTime.now();
          final ref = (row['reference_number']?.toString() ?? '').trim();
          final dup = payments.any((ex) {
            if (ex.assignmentId != a.id) return false;
            final eRef = (ex.referenceNumber ?? '').trim();
            if (ref.isNotEmpty && eRef.isNotEmpty && eRef.toUpperCase() == ref.toUpperCase()) return true;
            return (ex.amount - amt).abs() < 0.01 && ex.paymentDate.difference(pDate).inDays.abs() <= 1;
          });
          if (dup) continue;

          final isLoan = (row['payment_type']?.toString() ?? '').toLowerCase().contains('loan');
          payments.add(
            VendorCustomerPayment(
              id: 'cpt_${row['id']}',
              assignmentId: a.id,
              vendorId: vendorId,
              customerId: custId,
              paymentType: isLoan ? 'BANK_LOAN' : 'CASH',
              paymentStage: isLoan ? 'LOAN_CREDIT' : 'PARTIAL',
              amount: amt,
              paymentDate: pDate,
              paymentMode: row['payment_mode']?.toString() ?? 'Bank Transfer',
              referenceNumber: ref.isNotEmpty ? ref : null,
              remarks: row['remarks']?.toString(),
              status: resolvedStatus,
              customerName: a.customerName,
              consumerNo: a.consumerNo,
            ),
          );
        }
        payments.sort((x, y) => y.paymentDate.compareTo(x.paymentDate));
      }
      return payments;
    } catch (e) {
      debugPrint('Notice: fetchAssignedSiteCustomerPayments fallback ($e)');
      return const [];
    }
  }

  /// Fetch Customer Quotations scoped strictly to the vendor's active assigned / PM customers.
  static Future<List<SolarQuotation>> fetchQuotationsForSites({
    required List<VendorSiteAssignment> assignments,
    String? subVendorId,
  }) async {
    final client = SupabaseService.client;
    final activeSites = SubVendorFinancialEngine.filterActiveAssignments(assignments);
    final customerIds = activeSites
        .map((a) => a.customerId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final consumerNos = activeSites
        .map((a) => (a.consumerNo ?? '').trim())
        .where((c) => c.isNotEmpty)
        .toSet();
    final custNameMap = <String, String>{
      for (final a in activeSites)
        if (a.customerId.isNotEmpty && (a.customerName?.isNotEmpty ?? false))
          a.customerId: a.customerName!,
    };

    if (subVendorId != null && subVendorId.isNotEmpty) {
      try {
        final pmRows = await client
            .from('pm_surya_ghar_registrations')
            .select('customer_id, consumer_no, consumer_records(name)')
            .eq('sub_vendor_id', subVendorId)
            .eq('is_active', true);
        for (final raw in (pmRows as List<dynamic>)) {
          final m = Map<String, dynamic>.from(raw as Map);
          final cid = m['customer_id']?.toString() ?? '';
          final cno = m['consumer_no']?.toString().trim() ?? '';
          final crMap = m['consumer_records'] is Map ? m['consumer_records'] as Map : null;
          final cname = crMap?['name']?.toString().trim() ?? '';
          if (cid.isNotEmpty) {
            customerIds.add(cid);
            if (cname.isNotEmpty) custNameMap.putIfAbsent(cid, () => cname);
          }
          if (cno.isNotEmpty) consumerNos.add(cno);
        }
      } catch (_) {}
    }

    if (customerIds.isEmpty && consumerNos.isEmpty) return const [];

    final List<SolarQuotation> results = [];
    final seen = <String>{};

    void addUnique(SolarQuotation q) {
      final normCons = ConsumerNoNormalizer.normalize(q.consumerNo);
      final key = '${q.quotationNo.trim().toUpperCase()}_$normCons';
      if (seen.add(key)) {
        results.add(q);
      }
    }

    try {
      if (customerIds.isNotEmpty) {
        final rows = await client
            .from('customer_quotations')
            .select('*')
            .inFilter('customer_id', customerIds.toList())
            .order('created_at', ascending: false);
        for (final raw in (rows as List<dynamic>)) {
          addUnique(SolarQuotation.fromJson(Map<String, dynamic>.from(raw as Map)));
        }
      }
      if (consumerNos.isNotEmpty) {
        final rows = await client
            .from('customer_quotations')
            .select('*')
            .inFilter('consumer_no', consumerNos.toList())
            .order('created_at', ascending: false);
        for (final raw in (rows as List<dynamic>)) {
          addUnique(SolarQuotation.fromJson(Map<String, dynamic>.from(raw as Map)));
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchQuotationsForSites customer_quotations ($e)');
    }

    try {
      if (customerIds.isNotEmpty) {
        final docRows = await client
            .from('customer_documents')
            .select('id, customer_id, consumer_no, document_type, document_name, file_url, extracted_data, created_at')
            .inFilter('document_type', ['Bank Loan Quotation', 'Solar Quotation'])
            .inFilter('customer_id', customerIds.toList())
            .order('created_at', ascending: false);
        for (final raw in (docRows as List<dynamic>)) {
          final row = Map<String, dynamic>.from(raw as Map);
          final q = SubVendorCustomerReceivablesSummary.parseQuotationDocumentRow(
            row,
            fallbackCustomerName: custNameMap[row['customer_id']?.toString() ?? ''],
          );
          if (q != null) addUnique(q);
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchQuotationsForSites customer_documents ($e)');
    }

    final merged = SubVendorCustomerReceivablesSummary.withMissingSiteQuotations(
      existing: results,
      assignments: activeSites,
    );
    merged.sort((a, b) => b.quotationDate.compareTo(a.quotationDate));
    return merged;
  }

  /// Fetch Margin Receipts scoped strictly to the vendor's active assigned / PM customers.
  static Future<List<CustomerMarginReceipt>> fetchMarginReceiptsForSites({
    required List<VendorSiteAssignment> assignments,
    String? subVendorId,
  }) async {
    final client = SupabaseService.client;
    final activeSites = SubVendorFinancialEngine.filterActiveAssignments(assignments);
    final customerIds = activeSites
        .map((a) => a.customerId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final consumerNos = activeSites
        .map((a) => (a.consumerNo ?? '').trim())
        .where((c) => c.isNotEmpty)
        .toSet();
    final custNameMap = <String, String>{
      for (final a in activeSites)
        if (a.customerId.isNotEmpty && (a.customerName?.isNotEmpty ?? false))
          a.customerId: a.customerName!,
    };

    if (subVendorId != null && subVendorId.isNotEmpty) {
      try {
        final pmRows = await client
            .from('pm_surya_ghar_registrations')
            .select('customer_id, consumer_no, consumer_records(name)')
            .eq('sub_vendor_id', subVendorId)
            .eq('is_active', true);
        for (final raw in (pmRows as List<dynamic>)) {
          final m = Map<String, dynamic>.from(raw as Map);
          final cid = m['customer_id']?.toString() ?? '';
          final cno = m['consumer_no']?.toString().trim() ?? '';
          final crMap = m['consumer_records'] is Map ? m['consumer_records'] as Map : null;
          final cname = crMap?['name']?.toString().trim() ?? '';
          if (cid.isNotEmpty) {
            customerIds.add(cid);
            if (cname.isNotEmpty) custNameMap.putIfAbsent(cid, () => cname);
          }
          if (cno.isNotEmpty) consumerNos.add(cno);
        }
      } catch (_) {}
    }

    if (customerIds.isEmpty && consumerNos.isEmpty) return const [];

    final List<CustomerMarginReceipt> receipts = [];
    final seen = <String>{};

    void addRow(Map<String, dynamic> row) {
      final parsed = SubVendorCustomerReceivablesSummary.parseMarginReceiptDocumentRow(
        row,
        fallbackCustomerName: custNameMap[row['customer_id']?.toString() ?? ''],
      );
      if (parsed == null) return;
      final key = '${parsed.receiptNo.trim().toUpperCase()}_${ConsumerNoNormalizer.normalize(parsed.consumerNo)}';
      if (seen.add(key)) {
        receipts.add(parsed);
      }
    }

    try {
      if (customerIds.isNotEmpty) {
        final rows = await client
            .from('customer_documents')
            .select('id, customer_id, consumer_no, document_name, file_url, extracted_data, created_at')
            .eq('document_type', 'Customer Margin Money Receipt')
            .inFilter('customer_id', customerIds.toList())
            .order('created_at', ascending: false);
        for (final raw in (rows as List<dynamic>)) {
          addRow(Map<String, dynamic>.from(raw as Map));
        }
      }
      if (consumerNos.isNotEmpty) {
        final rows = await client
            .from('customer_documents')
            .select('id, customer_id, consumer_no, document_name, file_url, extracted_data, created_at')
            .eq('document_type', 'Customer Margin Money Receipt')
            .inFilter('consumer_no', consumerNos.toList())
            .order('created_at', ascending: false);
        for (final raw in (rows as List<dynamic>)) {
          addRow(Map<String, dynamic>.from(raw as Map));
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchMarginReceiptsForSites ($e)');
    }

    final merged = SubVendorCustomerReceivablesSummary.withMissingSiteMarginReceipts(
      existing: receipts,
      assignments: activeSites,
    );
    merged.sort((a, b) => b.receiptDate.compareTo(a.receiptDate));
    return merged;
  }

  /// Fetch MSEDCL Change of Name applications visible to the logged-in Sub Vendor.
  static Future<List<MsedclChangeOfNameApplication>> fetchSubVendorNameChangeApplications() async {
    try {
      final res = await SupabaseService.client
          .from('msedcl_name_change_applications')
          .select('*')
          .order('application_date', ascending: false);
      return (res as List<dynamic>)
          .map((raw) => MsedclChangeOfNameApplication.fromJson(Map<String, dynamic>.from(raw as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchSubVendorNameChangeApplications ($e)');
      return const [];
    }
  }

  /// Upload supporting PDF/image file for a Change of Name application to `customer-documents` bucket.
  static Future<MsedclDocumentItem> uploadNameChangeDocument({
    required String consumerNo,
    required String docType,
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/pdf',
  }) async {
    final cleanName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final cleanCons = ConsumerNoNormalizer.normalize(consumerNo);
    final path = 'msedcl_change_of_name/${cleanCons.isEmpty ? 'general' : cleanCons}/${DateTime.now().millisecondsSinceEpoch}_$cleanName';
    final storage = SupabaseService.client.storage.from('customer-documents');
    await storage.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: true),
    );
    final publicUrl = storage.getPublicUrl(path);
    return MsedclDocumentItem(
      docType: docType,
      status: 'Received',
      fileName: fileName,
      fileUrl: publicUrl,
      uploadedAt: DateTime.now(),
    );
  }
}
