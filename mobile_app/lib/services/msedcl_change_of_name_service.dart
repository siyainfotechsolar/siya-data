import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_service.dart';

/// Mobile client service for MSEDCL Change of Name applications (reuses `msedcl_name_change_applications` & `customer-documents` bucket).
class MobileMsedclChangeOfNameService {
  static SupabaseClient? get _client {
    try {
      return SupabaseService.client;
    } catch (_) {
      return null;
    }
  }

  /// Fetch Change of Name applications scoped by DB RLS (Sub Vendor sees own/assigned; Admin/Staff see all).
  static Future<List<MsedclChangeOfNameApplication>> fetchApplications({
    String? subVendorId,
  }) async {
    final client = _client;
    if (client == null) return const [];
    try {
      var query = client.from('msedcl_name_change_applications').select('*');
      if (subVendorId != null && subVendorId.isNotEmpty) {
        // RLS also enforces scoping; no narrow equality filter needed if assigned by consumerNo
      }
      final res = await query.order('application_date', ascending: false);
      return (res as List<dynamic>)
          .map((e) => MsedclChangeOfNameApplication.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: MobileMsedclChangeOfNameService.fetchApplications ($e)');
      rethrow;
    }
  }

  /// Generates unique application number for Change of Name submissions.
  static String generateApplicationNo() {
    final now = DateTime.now();
    final ym = '${now.year}${now.month.toString().padLeft(2, '0')}';
    final suffix = (now.millisecondsSinceEpoch % 10000).toString().padLeft(4, '0');
    return 'MSEDCL-CN-$ym-$suffix';
  }

  /// Upload multiple PDF/image files safely to `customer-documents` Storage bucket.
  static Future<MsedclDocumentItem> uploadDocumentFile({
    required String consumerNo,
    required String docType,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase not initialized.');
    }
    final cleanName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final normCons = ConsumerNoNormalizer.normalize(consumerNo);
    final ext = fileName.split('.').last.toLowerCase();
    final mime = switch (ext) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'application/octet-stream',
    };
    final path =
        'msedcl_change_of_name/${normCons.isEmpty ? 'general' : normCons}/${DateTime.now().millisecondsSinceEpoch}_$cleanName';

    final storage = client.storage.from('customer-documents');
    await storage.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mime, upsert: true),
    );
    final url = storage.getPublicUrl(path);

    return MsedclDocumentItem(
      docType: docType,
      status: 'Received',
      fileName: fileName,
      fileUrl: url,
      uploadedAt: DateTime.now(),
    );
  }

  /// Submit a new Change of Name application from Sub Vendor.
  static Future<MsedclChangeOfNameApplication> submitSubVendorApplication({
    required String subVendorId,
    required String subVendorName,
    required String customerName,
    required String consumerNo,
    required String mobileNo,
    required String village,
    String oldConsumerName = '',
    int newAge = 35,
    String propertyAddress = '',
    String reasonForChange = MsedclReasonForChange.purchaseOfProperty,
    String remarks = '',
    String? newConsumerSignatureBase64,
    String? oldConsumerSignatureBase64,
    required List<MsedclDocumentItem> documents,
  }) async {
    final client = _client;
    if (client == null) throw StateError('Supabase not initialized.');

    final now = DateTime.now();
    final appNo = generateApplicationNo();
    final cleanCustomer = customerName.trim();
    final parts = cleanCustomer.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final newFirst = parts.isNotEmpty ? parts.first : cleanCustomer;
    final newFather = parts.length >= 3 ? parts.sublist(1, parts.length - 1).join(' ') : '';
    final newSurname = parts.length >= 2 ? parts.last : '';
    final cleanOld = oldConsumerName.trim().isNotEmpty ? oldConsumerName.trim() : cleanCustomer;
    final oldParts = cleanOld.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final oldFirst = oldParts.isNotEmpty ? oldParts.first : cleanOld;
    final oldFather = oldParts.length >= 3 ? oldParts.sublist(1, oldParts.length - 1).join(' ') : '';
    final oldSurname = oldParts.length >= 2 ? oldParts.last : '';
    final uid = client.auth.currentUser?.id;

    final payload = MsedclChangeOfNameApplication(
      id: '',
      applicationNo: appNo,
      applicationDate: now,
      village: village.trim(),
      reasonForChange: reasonForChange,
      assignedEmployee: 'Office Team',
      remarks: remarks.trim(),
      status: MsedclApplicationStatus.newEntry,
      statusHistory: [
        MsedclStatusHistoryEntry(
          status: MsedclApplicationStatus.newEntry,
          timestamp: now,
          updatedBy: subVendorName.isNotEmpty ? subVendorName : 'Sub Vendor',
          remarks: 'Submitted via Sub Vendor portal (${documents.where((d) => d.hasFile).length} files)',
        ),
      ],
      subVendorId: subVendorId,
      subVendorName: subVendorName,
      submittedBy: uid,
      submittedRole: 'sub_vendor',
      oldFirstName: oldFirst,
      oldFatherOrHusbandName: oldFather,
      oldSurname: oldSurname,
      oldConsumerFullName: cleanOld,
      consumerNo: consumerNo.trim(),
      newFirstName: newFirst,
      newFatherOrHusbandName: newFather,
      newSurname: newSurname,
      newConsumerFullName: cleanCustomer,
      newAge: newAge > 0 ? newAge : 35,
      newMobileNo: mobileNo.trim(),
      propertyAddress: propertyAddress.trim().isNotEmpty ? propertyAddress.trim() : village.trim(),
      documents: documents,
      newConsumerSignatureBase64: newConsumerSignatureBase64,
      oldConsumerSignatureBase64: oldConsumerSignatureBase64,
      createdAt: now,
      updatedAt: now,
    ).toJson();

    payload.remove('id');
    final res = await client
        .from('msedcl_name_change_applications')
        .insert(payload)
        .select()
        .single();
    return MsedclChangeOfNameApplication.fromJson(Map<String, dynamic>.from(res));
  }

  /// Upload corrected documents onto an existing application without altering official status.
  static Future<MsedclChangeOfNameApplication> uploadCorrectedDocuments({
    required MsedclChangeOfNameApplication existing,
    required List<MsedclDocumentItem> additionalDocs,
    String? updatedRemarks,
    required String subVendorName,
  }) async {
    final client = _client;
    if (client == null) throw StateError('Supabase not initialized.');

    final mergedDocs = List<MsedclDocumentItem>.from(existing.documents)..addAll(additionalDocs);
    final updatedHistory = List<MsedclStatusHistoryEntry>.from(existing.statusHistory)
      ..add(
        MsedclStatusHistoryEntry(
          status: existing.status,
          timestamp: DateTime.now(),
          updatedBy: subVendorName.isNotEmpty ? subVendorName : 'Sub Vendor',
          remarks: 'Uploaded ${additionalDocs.length} corrected document(s)',
        ),
      );

    final res = await client
        .from('msedcl_name_change_applications')
        .update({
          'documents': mergedDocs.map((d) => d.toJson()).toList(),
          'status_history': updatedHistory.map((h) => h.toJson()).toList(),
          if (updatedRemarks != null && updatedRemarks.trim().isNotEmpty)
            'remarks': updatedRemarks.trim(),
        })
        .eq('id', existing.id)
        .select()
        .single();

    return MsedclChangeOfNameApplication.fromJson(Map<String, dynamic>.from(res));
  }
}
