import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:siya_shared/siya_shared.dart'
    show SiteGpsHelper, SubVendorQuotationSyncHelper;
import '../models/consumer_record.dart';
import '../models/customer_misc_action.dart';
import '../models/customer_issue.dart';
import '../models/customer_payment.dart';
import '../models/record_diff.dart';
import '../models/import_log.dart';
import 'audit_service.dart';
import 'activity_log_service.dart';
import 'supabase_service.dart';
import 'workflow_engine.dart';
import '../utils/consumer_no_utils.dart';

class PaginatedResult<T> {
  final List<T> items;
  final int totalCount;
  final int page;
  final int pageSize;

  PaginatedResult({
    required this.items,
    required this.totalCount,
    required this.page,
    required this.pageSize,
  });

  int get totalPages => (totalCount / pageSize).ceil();
  bool get hasNextPage => page < totalPages;
  bool get hasPreviousPage => page > 1;
}

class DashboardMetrics {
  final int totalRecords;
  final int activeUsers;
  final int recentlyUpdated;
  final int totalImportBatches;
  final Map<String, int> statusCounts;
  final List<ConsumerRecord> recentRecords;

  // Action Center Counts
  final int agreementPendingCount;
  final int loanPendingCount;
  final int installationPendingCount;
  final int rtsPendingCount;
  final int subsidyPendingCount;
  final int completedCount;
  final int noActionCount;

  // Site Type Counts
  final int subsidySitesCount;
  final int nonSubsidySitesCount;

  // Non-Subsidy Payment Aggregates
  final double totalPaymentAmount;
  final double paidPaymentAmount;
  final double pendingPaymentAmount;
  final int pendingPaymentsCount;

  // Non-Subsidy Task Aggregates
  final int pendingTasksCount;
  final int completedTasksCount;

  // Today's Work Counts
  int get loanFollowupsCount => loanPendingCount;
  int get installationsCount => installationPendingCount;
  int get rtsWorkCount => rtsPendingCount;
  int get agreementsCount => agreementPendingCount;
  int get subsidyProcessingCount => subsidyPendingCount;

  DashboardMetrics({
    required this.totalRecords,
    required this.activeUsers,
    required this.recentlyUpdated,
    this.totalImportBatches = 0,
    required this.statusCounts,
    required this.recentRecords,
    this.agreementPendingCount = 0,
    this.loanPendingCount = 0,
    this.installationPendingCount = 0,
    this.rtsPendingCount = 0,
    this.subsidyPendingCount = 0,
    this.completedCount = 0,
    this.noActionCount = 0,
    this.subsidySitesCount = 0,
    this.nonSubsidySitesCount = 0,
    this.totalPaymentAmount = 0.0,
    this.paidPaymentAmount = 0.0,
    this.pendingPaymentAmount = 0.0,
    this.pendingPaymentsCount = 0,
    this.pendingTasksCount = 0,
    this.completedTasksCount = 0,
  });
}

class RecordService {
  static SupabaseClient get _client => SupabaseService.client;

  /// Check if the currently authenticated user is an Admin
  static Future<bool> isCurrentUserAdmin() async {
    try {
      final user = SupabaseService.currentUser;
      if (user == null) return false;
      final res = await _client
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      if (res == null) return false;
      return res['role'] == 'admin';
    } catch (_) {
      return false;
    }
  }

  /// Check if current user has delete permission (either admin or staff with can_delete)
  static Future<bool> canCurrentUserDelete() async {
    try {
      final user = SupabaseService.currentUser;
      if (user == null) return false;
      final res = await _client
          .from('profiles')
          .select('role, can_delete')
          .eq('id', user.id)
          .maybeSingle();
      if (res == null) return false;
      return res['role'] == 'admin' || res['can_delete'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Fetch paginated, filtered, searched and sorted records (excluding soft-deleted)
  static Future<PaginatedResult<ConsumerRecord>> fetchRecords({
    int page = 1,
    int pageSize = 15,
    String? searchQuery,
    String? statusFilter,
    String? siteTypeFilter,
    String? financingTypeFilter, // 'All', 'Cash', 'Bank Loan'
    String? workflowQueueFilter, // 'Agreement Pending', 'Loan Pending', 'Installation Pending', 'RTS Pending', 'Subsidy Pending', 'Subsidy Processing', 'Completed'
    String workQueueScope = 'All', // 'All', 'Active', 'Completed', 'Old Applications'
    String sortBy = 'updated_at',
    bool ascending = false,
  }) async {
    try {
      final from = (page - 1) * pageSize;
      final to = from + pageSize - 1;

      var filterBuilder = _client
          .from('consumer_records')
          .select('*')
          .eq('deleted', false)
          .eq('is_merged', false);

      if (workQueueScope == 'Active') {
        filterBuilder = filterBuilder
            .neq('customer_work_state', 'COMPLETED')
            .neq('customer_work_state', 'NO_ACTION_REQUIRED')
            .neq('subsidy_status', 'Received')
            .neq('status', 'Completed');
      } else if (workQueueScope == 'Completed') {
        filterBuilder = filterBuilder.or('customer_work_state.eq.COMPLETED,subsidy_status.ilike.Received,status.ilike.Completed');
      } else if (workQueueScope == 'No Action Required' || workQueueScope == 'Hold' || workQueueScope == 'No Action') {
        filterBuilder = filterBuilder.eq('customer_work_state', 'NO_ACTION_REQUIRED');
      } else if (workQueueScope == 'Old Applications') {
        final sixtyDaysAgo = DateTime.now().subtract(const Duration(days: 60)).toIso8601String();
        filterBuilder = filterBuilder.lte('submit_date', sixtyDaysAgo);
      }

      if (statusFilter != null && statusFilter.isNotEmpty && statusFilter != 'All') {
        filterBuilder = filterBuilder.eq('status', statusFilter);
      }

      if (siteTypeFilter != null && siteTypeFilter.isNotEmpty && siteTypeFilter != 'All') {
        filterBuilder = filterBuilder.eq('site_type', siteTypeFilter);
      }

      if (financingTypeFilter != null && financingTypeFilter.isNotEmpty && financingTypeFilter != 'All') {
        if (financingTypeFilter == 'Cash' || financingTypeFilter == 'Cash Customer') {
          filterBuilder = filterBuilder.or('loan_required.eq.No,loan_required.eq.no,loan_required.is.null');
        } else if (financingTypeFilter == 'Bank Loan' || financingTypeFilter == 'Loan') {
          filterBuilder = filterBuilder.or('loan_required.eq.Yes,loan_required.eq.yes');
        }
      }

      // Workflow Queue filter
      if (workflowQueueFilter != null && workflowQueueFilter.isNotEmpty && workflowQueueFilter != 'All') {
        switch (workflowQueueFilter) {
          case 'Agreement Pending':
            filterBuilder = filterBuilder
                .neq('customer_work_state', 'NO_ACTION_REQUIRED')
                .neq('customer_work_state', 'COMPLETED')
                .eq('agreement_status', 'Pending');
            break;
          case 'Loan Pending':
            filterBuilder = filterBuilder
                .neq('customer_work_state', 'NO_ACTION_REQUIRED')
                .neq('customer_work_state', 'COMPLETED')
                .eq('loan_required', 'Yes')
                .neq('loan_status', 'Approved');
            break;
          case 'Installation Pending':
            filterBuilder = filterBuilder
                .neq('customer_work_state', 'NO_ACTION_REQUIRED')
                .neq('customer_work_state', 'COMPLETED')
                .neq('installation_status', 'Installation Completed');
            break;
          case 'RTS Pending':
            filterBuilder = filterBuilder
                .neq('customer_work_state', 'NO_ACTION_REQUIRED')
                .neq('customer_work_state', 'COMPLETED')
                .eq('installation_status', 'Installation Completed')
                .neq('rts_status', 'Completed');
            break;
          case 'Subsidy Pending':
          case 'Subsidy Processing':
            filterBuilder = filterBuilder
                .neq('customer_work_state', 'NO_ACTION_REQUIRED')
                .neq('customer_work_state', 'COMPLETED')
                .eq('rts_status', 'Completed')
                .neq('subsidy_status', 'Received');
            break;
          case 'No Action Required':
          case 'Hold':
            filterBuilder = filterBuilder.eq('customer_work_state', 'NO_ACTION_REQUIRED');
            break;
          case 'Completed':
            filterBuilder = filterBuilder.or('customer_work_state.eq.COMPLETED,subsidy_status.ilike.Received,status.ilike.Completed');
            break;
        }
      }

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final rawTerm = '%${searchQuery.trim()}%';
        final normTerm = '%${ConsumerNoNormalizer.normalize(searchQuery)}%';
        filterBuilder = filterBuilder.or(
          'consumer_no.ilike.$rawTerm,consumer_no.ilike.$normTerm,name.ilike.$rawTerm,mobile.ilike.$rawTerm,application_id.ilike.$rawTerm,address.ilike.$rawTerm',
        );
      }

      final response = await filterBuilder
          .order(sortBy, ascending: ascending)
          .range(from, to)
          .count(CountOption.exact);

      final List<dynamic> data = response.data;
      final int totalCount = response.count;

      final records = data.map((json) => ConsumerRecord.fromJson(json as Map<String, dynamic>)).toList();

      return PaginatedResult<ConsumerRecord>(
        items: records,
        totalCount: totalCount,
        page: page,
        pageSize: pageSize,
      );
    } catch (e, stack) {
      // ignore: avoid_print
      print('Error in RecordService.fetchRecords: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch paginated deleted records (Recycle Bin, admin only)
  static Future<PaginatedResult<ConsumerRecord>> fetchDeletedRecords({
    int page = 1,
    int pageSize = 15,
    String? searchQuery,
  }) async {
    try {
      final from = (page - 1) * pageSize;
      final to = from + pageSize - 1;

      var filterBuilder = _client
          .from('consumer_records')
          .select('*')
          .eq('deleted', true);

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final term = '%${searchQuery.trim()}%';
        filterBuilder = filterBuilder.or(
          'consumer_no.ilike.$term,name.ilike.$term,mobile.ilike.$term,application_id.ilike.$term',
        );
      }

      final response = await filterBuilder
          .order('deleted_at', ascending: false)
          .range(from, to)
          .count(CountOption.exact);

      final List<dynamic> data = response.data;
      final int totalCount = response.count;

      final records = data.map((json) => ConsumerRecord.fromJson(json as Map<String, dynamic>)).toList();

      return PaginatedResult<ConsumerRecord>(
        items: records,
        totalCount: totalCount,
        page: page,
        pageSize: pageSize,
      );
    } catch (e, stack) {
      // ignore: avoid_print
      print('Error in RecordService.fetchDeletedRecords: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch a single consumer record by id
  static Future<ConsumerRecord?> fetchRecordById(String id) async {
    try {
      final response = await _client.from('consumer_records').select().eq('id', id).maybeSingle();
      if (response == null) return null;
      return ConsumerRecord.fromJson(response);
    } catch (e) {
      // ignore: avoid_print
      print('Error fetching record by id: $e');
      return null;
    }
  }

  /// Strips out fields that do not exist as direct columns in consumer_records table
  /// or are trigger-computed fields that should never be sent raw.
  static Map<String, dynamic> _sanitizePayload(Map<String, dynamic> payload) {
    // Columns from pending migrations not yet present in consumer_records table
    payload.remove('additional_paid_amount');
    payload.remove('total_received_amount');
    payload.remove('first_payment_amount');
    payload.remove('second_payment_amount');
    payload.remove('first_payment_received');
    payload.remove('second_payment_received');
    return payload;
  }

  /// Create a new consumer record
  static Future<ConsumerRecord> createRecord(ConsumerRecord record) async {
    final user = SupabaseService.currentUser;
    final payload = _sanitizePayload(record.toJson());
    if (user != null) {
      payload['created_by'] = user.id;
      payload['updated_by'] = user.id;
    }

    final response = await _client
        .from('consumer_records')
        .insert(payload)
        .select()
        .single();

    return ConsumerRecord.fromJson(response);
  }

  /// Update customer site GPS coordinates on Admin Web Panel (with audit log)
  static Future<ConsumerRecord> updateCustomerGpsLocation({
    required ConsumerRecord record,
    required double latitude,
    required double longitude,
    double? accuracyMeters,
    required String source, // 'gps' | 'manual'
  }) async {
    if (record.id == null || record.id!.isEmpty) {
      throw Exception('Cannot update GPS location without a customer record ID.');
    }

    final isManual = source.toLowerCase() == 'manual';
    final err = SiteGpsHelper.validateCoordinates(
      latitude: latitude,
      longitude: longitude,
      accuracyMeters: accuracyMeters,
      isManual: isManual,
    );
    if (err != null) {
      throw Exception(err);
    }

    final user = SupabaseService.currentUser;
    final actorName = (user?.userMetadata?['full_name']?.toString().trim().isNotEmpty == true)
        ? user!.userMetadata!['full_name'].toString().trim()
        : (user?.email?.split('@').first ?? 'Admin');
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final updatePayload = <String, dynamic>{
      'site_latitude': latitude,
      'site_longitude': longitude,
      'site_gps_accuracy_meters': accuracyMeters,
      'site_gps_source': isManual ? 'manual' : 'gps',
      'site_gps_captured_at': nowIso,
      'site_gps_captured_by': user?.id,
      'site_gps_captured_by_name': actorName,
      'updated_at': nowIso,
    };
    if (user != null) {
      updatePayload['updated_by'] = user.id;
    }

    Map<String, dynamic> response;
    bool usedRpc = false;
    try {
      final rpcResult = await _client.rpc(
        'save_customer_site_gps',
        params: {
          'p_customer_id': record.id!,
          'p_latitude': latitude,
          'p_longitude': longitude,
          'p_accuracy_meters': accuracyMeters,
          'p_source': isManual ? 'manual' : 'gps',
        },
      );
      if (rpcResult is Map<String, dynamic>) {
        response = rpcResult;
        usedRpc = true;
      } else if (rpcResult is Map) {
        response = Map<String, dynamic>.from(rpcResult);
        usedRpc = true;
      } else {
        throw Exception('Unexpected GPS save RPC response.');
      }
    } on PostgrestException catch (rpcErr) {
      if (rpcErr.code == 'PGRST202' || rpcErr.code == '42883') {
        response = await _client
            .from('consumer_records')
            .update(updatePayload)
            .eq('id', record.id!)
            .select()
            .single();
      } else {
        rethrow;
      }
    }

    var updated = ConsumerRecord.fromJson(response);
    if ((updated.villageCity == null || updated.villageCity!.trim().isEmpty) &&
        (record.villageCity != null && record.villageCity!.trim().isNotEmpty)) {
      updated = updated.copyWith(villageCity: record.villageCity);
    }

    if (!usedRpc) {
      try {
        await _client.from('audit_logs').insert({
          'record_id': record.id!,
          'consumer_no': record.consumerNo,
          'action': 'UPDATE',
          'field_name': 'Site GPS Location',
          'old_value': record.hasSiteGps
              ? SiteGpsHelper.formatCoordinates(record.siteLatitude!, record.siteLongitude!)
              : null,
          'new_value':
              '${SiteGpsHelper.formatCoordinates(latitude, longitude)} (${isManual ? "manual" : "gps"})',
          'changed_by': user?.id,
          'source': 'Admin Panel',
          'created_at': nowIso,
        });
      } catch (_) {}
    }

    return updated;
  }

  /// Update an existing record
  static Future<ConsumerRecord> updateRecord(ConsumerRecord record) async {
    if (record.id == null) {
      throw Exception('Cannot update record without an ID');
    }

    final user = SupabaseService.currentUser;
    final payload = _sanitizePayload(record.toJson());

    // BUG-8 fix: Ensure updated_at is always set to current time
    payload['updated_at'] = DateTime.now().toUtc().toIso8601String();

    if (user != null) {
      payload['updated_by'] = user.id;
    }

    // BUG-11 fix: Remove trigger-managed / computed fields that should not
    // be overwritten by a generic update (these are managed by DB triggers
    // or dedicated service methods)
    payload.remove('paid_amount');
    payload.remove('pending_amount');
    payload.remove('payment_status');

    final response = await _client
        .from('consumer_records')
        .update(payload)
        .eq('id', record.id!)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    // Sync total_amount / loan_required / system_capacity across Sub-Vendor & Quotations
    if (updated.totalAmount > 0) {
      try {
        final capKw = SubVendorQuotationSyncHelper.parseCapacityKw(updated.systemCapacity);
        final isLoanFromRecord = updated.loanRequired.trim().toLowerCase() == 'yes';
        final assignments = await _client
            .from('vendor_site_assignments')
            .select('id, payment_type, customer_paid_amount, site_capacity_kw, rate_per_kw, vendor_charges, ref_quotation_no, loan_bank_name, loan_sanctioned_amount')
            .eq('customer_id', updated.id!);
        for (final row in (assignments as List)) {
          final assignId = row['id']?.toString();
          if (assignId == null || assignId.isEmpty) continue;
          final existingType = row['payment_type']?.toString() ?? (isLoanFromRecord ? 'bank_loan' : 'cash');
          final sync = SubVendorQuotationSyncHelper.compute(
            quotationTotalAmount: updated.totalAmount,
            paymentType: existingType,
            siteCapacityKw: capKw ?? (row['site_capacity_kw'] as num?)?.toDouble(),
            ratePerKw: (row['rate_per_kw'] as num?)?.toDouble(),
            vendorCharges: (row['vendor_charges'] as num?)?.toDouble(),
            customerPaidAmount: (row['customer_paid_amount'] as num?)?.toDouble() ?? 0.0,
            refQuotationNo: row['ref_quotation_no']?.toString(),
            loanBankName: row['loan_bank_name']?.toString(),
            loanSanctionedAmount: updated.loanSanctionedAmount > 0
                ? updated.loanSanctionedAmount
                : (row['loan_sanctioned_amount'] as num?)?.toDouble(),
          );
          await _client
              .from('vendor_site_assignments')
              .update(sync.toAssignmentUpdateMap())
              .eq('id', assignId);
          await _client
              .from('vendor_settlements')
              .update(sync.toUnapprovedSettlementUpdateMap())
              .eq('assignment_id', assignId)
              .eq('is_approved', false);
        }

        final qSync = SubVendorQuotationSyncHelper.compute(
          quotationTotalAmount: updated.totalAmount,
          paymentType: isLoanFromRecord ? 'bank_loan' : 'cash',
          siteCapacityKw: capKw,
        );
        await _client
            .from('customer_quotations')
            .update(qSync.toCustomerQuotationUpdateMap())
            .eq('customer_id', updated.id!);
      } catch (e) {
        debugPrint('App-wide quotation sync in RecordService.updateRecord error: $e');
      }
    }

    return updated;
  }

  /// Admin Customer Name correction (Prompt Requirement 12 & Test 6)
  /// Updates name on the SAME Customer ID and logs to audit_logs
  static Future<ConsumerRecord> updateCustomerName({
    required String recordId,
    required String newName,
  }) async {
    final cleanNewName = newName.trim();
    if (cleanNewName.isEmpty) {
      throw Exception('Customer Name cannot be empty.');
    }

    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    // 1. Fetch existing record to verify and read old name
    final existingData = await _client
        .from('consumer_records')
        .select('id, name, consumer_no')
        .eq('id', recordId)
        .single();

    final oldName = existingData['name'] as String? ?? '';
    final consumerNo = existingData['consumer_no'] as String? ?? '';

    // 2. Update the SAME customer record
    final updatePayload = <String, dynamic>{
      'name': cleanNewName,
      'updated_at': nowIso,
    };
    if (user != null) {
      updatePayload['updated_by'] = user.id;
    }

    final response = await _client
        .from('consumer_records')
        .update(updatePayload)
        .eq('id', recordId)
        .select()
        .single();

    // 3. Record in audit_logs: Old Name, New Name, Changed By, Date/Time
    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': consumerNo,
        'action': 'NAME_CORRECTION',
        'field_name': 'Customer Name',
        'old_value': oldName,
        'new_value': cleanNewName,
        'changed_by': user?.id,
        'source': 'Admin Name Correction',
        'created_at': nowIso,
      });

      await ActivityLogService.logActivity(
        recordId: recordId,
        consumerNo: consumerNo,
        customerName: cleanNewName,
        module: 'Customer',
        action: 'Customer Edited',
        oldValue: oldName,
        newValue: cleanNewName,
        remarks: 'Manual Customer Name Edit by Admin',
        source: 'Admin Web',
      );
    } catch (_) {
      // Non-blocking audit log
    }

    return ConsumerRecord.fromJson(response);
  }

  /// Soft delete a single record
  static Future<void> deleteRecord(String id, {String? consumerNo}) async {
    await softDeleteMultipleRecords([id]);
  }

  /// Soft delete multiple records (moves to Recycle Bin)
  static Future<int> softDeleteMultipleRecords(List<String> recordIds) async {
    if (recordIds.isEmpty) {
      throw Exception('No records selected for deletion.');
    }

    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    // 1. Fetch consumer_nos for audit logs
    final fetched = await _client
        .from('consumer_records')
        .select('id, consumer_no')
        .inFilter('id', recordIds);

    // 2. Perform soft delete update
    await _client.from('consumer_records').update({
      'deleted': true,
      'deleted_at': nowIso,
      'deleted_by': user?.id,
    }).inFilter('id', recordIds);

    // 3. Insert audit log entries
    final auditLogs = (fetched as List<dynamic>).map((row) {
      return {
        'record_id': row['id'],
        'consumer_no': row['consumer_no'],
        'action': recordIds.length > 1 ? 'BULK_DELETE' : 'DELETE',
        'field_name': 'deleted',
        'old_value': 'false',
        'new_value': 'true',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      };
    }).toList();

    if (auditLogs.isNotEmpty) {
      try {
        await _client.from('audit_logs').insert(auditLogs);
      } catch (_) {
        // Non-blocking audit log insert
      }
    }

    return recordIds.length;
  }

  /// Restore soft-deleted records from Recycle Bin (Admin only)
  static Future<int> restoreRecords(List<String> recordIds) async {
    if (recordIds.isEmpty) {
      throw Exception('No records selected to restore.');
    }

    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    // 1. Fetch consumer_nos for audit logs
    final fetched = await _client
        .from('consumer_records')
        .select('id, consumer_no')
        .inFilter('id', recordIds);

    // 2. Clear soft delete flags
    await _client.from('consumer_records').update({
      'deleted': false,
      'deleted_at': null,
      'deleted_by': null,
      'updated_at': nowIso,
      'updated_by': user?.id,
    }).inFilter('id', recordIds);

    // 3. Insert audit logs
    final auditLogs = (fetched as List<dynamic>).map((row) {
      return {
        'record_id': row['id'],
        'consumer_no': row['consumer_no'],
        'action': 'RESTORE',
        'field_name': 'deleted',
        'old_value': 'true',
        'new_value': 'false',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      };
    }).toList();

    if (auditLogs.isNotEmpty) {
      try {
        await _client.from('audit_logs').insert(auditLogs);
      } catch (_) {}
    }

    return recordIds.length;
  }

  /// Permanently delete records from database (Admin only)
  static Future<int> permanentDeleteRecords(List<String> recordIds) async {
    if (recordIds.isEmpty) {
      throw Exception('No records selected for permanent deletion.');
    }

    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    // 1. Fetch consumer_nos for audit logs before hard delete
    final fetched = await _client
        .from('consumer_records')
        .select('id, consumer_no')
        .inFilter('id', recordIds);

    // 2. Hard delete records
    await _client.from('consumer_records').delete().inFilter('id', recordIds);

    // 3. Insert audit logs
    final auditLogs = (fetched as List<dynamic>).map((row) {
      return {
        'record_id': row['id'],
        'consumer_no': row['consumer_no'],
        'action': 'PERMANENT_DELETE',
        'field_name': 'all_fields',
        'old_value': 'Record Existed',
        'new_value': 'Permanently Removed',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      };
    }).toList();

    if (auditLogs.isNotEmpty) {
      try {
        await _client.from('audit_logs').insert(auditLogs);
      } catch (_) {}
    }

    return recordIds.length;
  }

  /// Bulk import records in batches of 50 with real-time progress callbacks
  static Future<Map<String, int>> bulkImportRecords({
    required List<ConsumerRecord> records,
    Function(int current, int total)? onProgress,
  }) async {
    final user = SupabaseService.currentUser;
    int successCount = 0;
    int errorCount = 0;
    Object? firstError;
    const batchSize = 50;

    for (int i = 0; i < records.length; i += batchSize) {
      final end = (i + batchSize < records.length) ? i + batchSize : records.length;
      final batch = records.sublist(i, end);

      final payloads = batch.map((r) {
        final map = _sanitizePayload(r.toJson());
        if (user != null) {
          map['created_by'] = user.id;
          map['updated_by'] = user.id;
        }
        return map;
      }).toList();

      try {
        await _client
            .from('consumer_records')
            .upsert(payloads, onConflict: 'consumer_no');
        successCount += batch.length;
      } catch (e) {
        firstError ??= e;
        // Batch failed — fallback to individual inserts.
        // Do NOT add batch.length to successCount here; only count
        // individual successes to avoid double-counting on partial failures.
        for (final payload in payloads) {
          try {
            await _client
                .from('consumer_records')
                .upsert(payload, onConflict: 'consumer_no');
            successCount++;
          } catch (individualError) {
            firstError ??= individualError;
            errorCount++;
          }
        }
      }

      if (onProgress != null) {
        onProgress(end, records.length);
      }
    }

    // If every single record failed, surface the error instead of silently succeeding
    if (successCount == 0 && errorCount > 0 && firstError != null) {
      throw Exception(
        'All $errorCount records failed to import. Check your permissions or database connection. Error: $firstError',
      );
    }

    return {
      'total': records.length,
      'success': successCount,
      'errors': errorCount,
    };
  }

  /// Execute smart import with duplicate resolution strategy, sparse field updates, and audit trail logging
  static Future<Map<String, int>> executeSmartImport({
    required List<ConsumerRecord> newRecords,
    required List<RecordDiff> conflictRecords,
    required ConflictStrategy strategy,
    Set<String>? allowedFieldKeys,
    bool ignoreBlankValues = true,
    String? fileName,
    int? fileSizeBytes,
    Function(int current, int total)? onProgress,
  }) async {
    final user = SupabaseService.currentUser;
    int insertedCount = 0;
    int updatedCount = 0;
    int skippedCount = 0;
    int errorCount = 0;

    final totalItems = newRecords.length + conflictRecords.length;
    int processedItems = 0;

    // 1. Insert brand new records
    if (newRecords.isNotEmpty) {
      final insertResult = await bulkImportRecords(
        records: newRecords,
        onProgress: (current, total) {
          processedItems = current;
          if (onProgress != null) {
            onProgress(processedItems, totalItems);
          }
        },
      );
      insertedCount = insertResult['success'] ?? 0;
      errorCount += insertResult['errors'] ?? 0;
    }

    // 2. Process modified records strictly with sparse payloads
    final auditLogs = <Map<String, dynamic>>[];

    for (final diff in conflictRecords) {
      if (strategy == ConflictStrategy.skipExisting || !diff.shouldUpdate) {
        skippedCount++;
        processedItems++;
        if (onProgress != null) onProgress(processedItems, totalItems);
        continue;
      }

      // Build strictly sparse payload containing ONLY allowed, changed fields
      final sparsePayload = diff.buildUpdatePayload(
        allowedFieldKeys: allowedFieldKeys,
        ignoreBlankValues: ignoreBlankValues,
      );

      // If no allowed fields changed (e.g. blank ignored or skipped), skip DB update
      if (sparsePayload.isEmpty) {
        skippedCount++;
        processedItems++;
        if (onProgress != null) onProgress(processedItems, totalItems);
        continue;
      }

      if (user != null) {
        sparsePayload['updated_by'] = user.id;
      }
      sparsePayload['updated_at'] = DateTime.now().toUtc().toIso8601String();

      try {
        if (diff.existingRecord.id != null) {
          await _client
              .from('consumer_records')
              .update(sparsePayload)
              .eq('id', diff.existingRecord.id!);
        } else {
          await _client
              .from('consumer_records')
              .update(sparsePayload)
              .eq('consumer_no', diff.existingRecord.consumerNo);
        }
        updatedCount++;

        // Prepare audit log entries ONLY for fields that were actually updated in DB
        for (final entry in sparsePayload.entries) {
          if (entry.key == 'updated_by' || entry.key == 'updated_at') continue;

          // Find human-readable label
          final matchingDiff = diff.changedFields.firstWhere(
            (f) => f.fieldKey == entry.key,
            orElse: () => FieldDiff(fieldKey: entry.key, fieldLabel: entry.key),
          );

          auditLogs.add({
            'record_id': diff.existingRecord.id,
            'consumer_no': diff.existingRecord.consumerNo,
            'action': 'UPDATE',
            'field_name': matchingDiff.fieldLabel,
            'old_value': matchingDiff.oldValue,
            'new_value': entry.value?.toString(),
            'changed_by': user?.id,
            'source': 'Excel / CSV Import',
            'created_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      } catch (e) {
        errorCount++;
      }

      processedItems++;
      if (onProgress != null) onProgress(processedItems, totalItems);
    }

    // 3. Batch insert audit logs
    if (auditLogs.isNotEmpty) {
      try {
        const auditBatchSize = 100;
        for (int i = 0; i < auditLogs.length; i += auditBatchSize) {
          final end = (i + auditBatchSize < auditLogs.length) ? i + auditBatchSize : auditLogs.length;
          final batch = auditLogs.sublist(i, end);
          await _client.from('audit_logs').insert(batch);
        }
      } catch (_) {
        // Audit log insert failure doesn't block the main flow
      }
    }

    // 4. Log overall import batch run in import_logs
    if (fileName != null) {
      await AuditService.logImportRun(
        ImportLog(
          fileName: fileName,
          fileSizeBytes: fileSizeBytes ?? 0,
          totalRows: totalItems,
          insertedCount: insertedCount,
          updatedCount: updatedCount,
          skippedCount: skippedCount,
          failedCount: errorCount,
          strategy: strategy.name,
          createdAt: DateTime.now(),
        ),
      );
    }

    return {
      'total': totalItems,
      'inserted': insertedCount,
      'updated': updatedCount,
      'skipped': skippedCount,
      'errors': errorCount,
    };
  }

  /// Fetch dashboard metrics for either Non-Subsidy or Subsidy Sites
  static Future<DashboardMetrics> fetchDashboardMetrics({String siteType = 'Subsidy'}) async {
    try {
      final isSubsidy = siteType.toLowerCase() == 'subsidy';
      final targetSiteType = isSubsidy ? 'Subsidy' : 'Non-Subsidy';

      final recordsCountResponse = await _client
          .from('consumer_records')
          .select('id')
          .eq('deleted', false)
          .eq('is_merged', false)
          .eq('site_type', targetSiteType)
          .count(CountOption.exact);
      final totalRecords = recordsCountResponse.count;

      int totalImportBatches = 0;
      try {
        final importLogsCountResponse = await _client
            .from('import_logs')
            .select('id')
            .count(CountOption.exact);
        totalImportBatches = importLogsCountResponse.count;
      } catch (_) {}

      final recentResponse = await _client
          .from('consumer_records')
          .select('*')
          .eq('deleted', false)
          .eq('is_merged', false)
          .eq('site_type', targetSiteType)
          .order('updated_at', ascending: false)
          .limit(5);

      final List<dynamic> recentData = recentResponse as List<dynamic>;
      final recentRecords = recentData
          .map((json) => ConsumerRecord.fromJson(json as Map<String, dynamic>))
          .toList();

      int agreementPending = 0;
      int loanPending = 0;
      int installationPending = 0;
      int rtsPending = 0;
      int subsidyPending = 0;
      int completedCount = 0;
      int noActionCount = 0;

      try {
        var completedQuery = _client
            .from('consumer_records')
            .select('id')
            .eq('deleted', false)
            .eq('is_merged', false)
            .eq('site_type', targetSiteType);

        completedQuery = completedQuery.or(isSubsidy
            ? 'customer_work_state.eq.COMPLETED,status.ilike.Completed,subsidy_status.ilike.Received'
            : 'customer_work_state.eq.COMPLETED,status.ilike.Completed,installation_status.ilike.%completed%');

        final completedRes = await completedQuery.count(CountOption.exact);
        completedCount = completedRes.count;

        final holdRes = await _client
            .from('consumer_records')
            .select('id')
            .eq('deleted', false)
            .eq('is_merged', false)
            .eq('site_type', targetSiteType)
            .inFilter('customer_work_state', ['NO_ACTION_REQUIRED', 'ON_HOLD'])
            .count(CountOption.exact);
        noActionCount = holdRes.count;

        var activeQuery = _client
            .from('consumer_records')
            .select('id, application_status, application_id, agreement_status, loan_required, loan_status, loan_sub_stage, installation_status, rts_status, subsidy_status, status, customer_work_state, site_type')
            .eq('deleted', false)
            .eq('is_merged', false)
            .eq('site_type', targetSiteType)
            .neq('customer_work_state', 'COMPLETED')
            .neq('customer_work_state', 'NO_ACTION_REQUIRED')
            .neq('customer_work_state', 'ON_HOLD')
            .neq('status', 'Completed');

        if (isSubsidy) {
          activeQuery = activeQuery.neq('subsidy_status', 'Received');
        }

        final List<dynamic> activeData = await activeQuery as List<dynamic>;
        for (final row in activeData) {
          final rec = ConsumerRecord.fromJson(row as Map<String, dynamic>);
          final stage = WorkflowEngine.getCurrentWorkStage(rec);
          switch (stage) {
            case 'Agreement':
              agreementPending++;
              break;
            case 'Loan':
              loanPending++;
              break;
            case 'Installation':
              installationPending++;
              break;
            case 'RTS':
              rtsPending++;
              break;
            case 'Subsidy':
              subsidyPending++;
              break;
          }
        }
      } catch (e) {
        debugPrint('fetchDashboardMetrics stage calculation error: $e');
      }

      // Status counts
      final statusCounts = <String, int>{
        'Pending': 0,
        'Approved': 0,
        'In Progress': 0,
        'Completed': 0,
        'Rejected': 0,
      };

      try {
        for (final statusKey in statusCounts.keys.toList()) {
          final sRes = await _client
              .from('consumer_records')
              .select('id')
              .eq('deleted', false)
              .eq('is_merged', false)
              .eq('site_type', targetSiteType)
              .eq('status', statusKey)
              .count(CountOption.exact);
          statusCounts[statusKey] = sRes.count;
        }
      } catch (e) {
        debugPrint('fetchDashboardMetrics status counts error: $e');
      }

      // Payment Aggregates
      double totalPaymentAmount = 0.0;
      double paidPaymentAmount = 0.0;
      double pendingPaymentAmount = 0.0;
      int pendingPaymentsCount = 0;
      final Set<String> targetConsumerNos = {};
      final Set<String> targetCustomerIds = {};

      try {
        final payRes = await _client
            .from('consumer_records')
            .select('id, consumer_no, total_amount, paid_amount, pending_amount')
            .eq('deleted', false)
            .eq('is_merged', false)
            .eq('site_type', targetSiteType);

        for (final row in payRes as List<dynamic>) {
          final id = row['id']?.toString() ?? '';
          final cNo = row['consumer_no']?.toString() ?? '';
          if (id.isNotEmpty) targetCustomerIds.add(id);
          if (cNo.isNotEmpty) targetConsumerNos.add(cNo);

          final t = (row['total_amount'] as num?)?.toDouble() ?? 0.0;
          final p = (row['paid_amount'] as num?)?.toDouble() ?? 0.0;
          final pend = (row['pending_amount'] as num?)?.toDouble() ?? (t - p).clamp(0.0, double.infinity);

          totalPaymentAmount += t;
          paidPaymentAmount += p;
          pendingPaymentAmount += pend;
          if (pend > 0) pendingPaymentsCount++;
        }
      } catch (e) {
        debugPrint('fetchDashboardMetrics payments error: $e');
      }

      // Task Counts
      int pendingTasksCount = 0;
      int completedTasksCount = 0;
      try {
        final tasksRes = await _client
            .from('tasks')
            .select('id, status, consumer_no, customer_id');

        for (final t in tasksRes as List<dynamic>) {
          final cNo = t['consumer_no']?.toString() ?? '';
          final cId = t['customer_id']?.toString() ?? '';
          if (targetConsumerNos.contains(cNo) || targetCustomerIds.contains(cId)) {
            final st = (t['status'] as String? ?? '').toLowerCase();
            if (st == 'completed' || st == 'complete') {
              completedTasksCount++;
            } else {
              pendingTasksCount++;
            }
          }
        }
      } catch (e) {
        debugPrint('fetchDashboardMetrics task counts error: $e');
      }

      return DashboardMetrics(
        totalRecords: totalRecords,
        activeUsers: 1,
        recentlyUpdated: recentRecords.length,
        totalImportBatches: totalImportBatches,
        statusCounts: statusCounts,
        recentRecords: recentRecords,
        agreementPendingCount: agreementPending,
        loanPendingCount: loanPending,
        installationPendingCount: installationPending,
        rtsPendingCount: rtsPending,
        subsidyPendingCount: subsidyPending,
        completedCount: completedCount,
        noActionCount: noActionCount,
        subsidySitesCount: isSubsidy ? totalRecords : 0,
        nonSubsidySitesCount: isSubsidy ? 0 : totalRecords,
        totalPaymentAmount: totalPaymentAmount,
        paidPaymentAmount: paidPaymentAmount,
        pendingPaymentAmount: pendingPaymentAmount,
        pendingPaymentsCount: pendingPaymentsCount,
        pendingTasksCount: pendingTasksCount,
        completedTasksCount: completedTasksCount,
      );
    } catch (e, stack) {
      debugPrint('fetchDashboardMetrics failed: $e\n$stack');
      return DashboardMetrics(
        totalRecords: 0,
        activeUsers: 1,
        recentlyUpdated: 0,
        totalImportBatches: 0,
        statusCounts: {},
        recentRecords: [],
      );
    }
  }

  /// Fetch records for Smart Action Center module
  static Future<PaginatedResult<ConsumerRecord>> fetchActionCenterRecords({
    int page = 1,
    int pageSize = 15,
    String? stageFilter, // 'ALL', 'Agreement Pending', 'Loan Pending', 'Installation Pending', 'RTS Pending', 'Subsidy Processing', 'Completed'
    String? assignedStaffFilter,
    String? searchQuery,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      final from = (page - 1) * pageSize;

      var filterBuilder = _client
          .from('consumer_records')
          .select('*')
          .eq('deleted', false)
          .eq('is_merged', false);

      if (assignedStaffFilter != null && assignedStaffFilter.isNotEmpty && assignedStaffFilter != 'All') {
        final st = assignedStaffFilter.trim();
        filterBuilder = filterBuilder.or('assigned_staff.ilike.%$st%,installer_team.ilike.%$st%');
      }

      if (startDate != null) {
        filterBuilder = filterBuilder.gte('submit_date', startDate.toIso8601String());
      }
      if (endDate != null) {
        filterBuilder = filterBuilder.lte('submit_date', endDate.toIso8601String());
      }

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final rawTerm = '%${searchQuery.trim()}%';
        final normTerm = '%${ConsumerNoNormalizer.normalize(searchQuery)}%';
        filterBuilder = filterBuilder.or(
          'consumer_no.ilike.$rawTerm,consumer_no.ilike.$normTerm,name.ilike.$rawTerm,mobile.ilike.$rawTerm,application_id.ilike.$rawTerm',
        );
      }

      final response = await filterBuilder;
      final List<dynamic> data = response as List<dynamic>;
      List<ConsumerRecord> records = data.map((j) => ConsumerRecord.fromJson(j as Map<String, dynamic>)).toList();

      // Stage & Follow-up Filtering
      if (stageFilter != null && stageFilter.isNotEmpty && stageFilter.toUpperCase() != 'ALL') {
        final sf = stageFilter.trim().toLowerCase();
        if (sf == 'today_followup' || sf == "today's follow-up" || sf.contains('today')) {
          records = records.where((r) => r.isFollowupToday).toList();
        } else if (sf == 'overdue_followup' || sf == 'overdue follow-up' || sf.contains('overdue')) {
          records = records.where((r) => r.isFollowupOverdue).toList();
        } else if (sf == 'upcoming_followup' || sf == 'upcoming follow-up' || sf.contains('upcoming')) {
          records = records.where((r) => r.isFollowupUpcoming).toList();
        } else if (sf == 'follow-up' || sf == 'followup' || sf == 'follow up') {
          records = records.where((r) => r.hasActiveFollowup).toList();
        } else if (sf.contains('agreement')) {
          records = records.where((r) => !r.isCompletedState && !r.isNoActionRequired && r.overallStage == 'Agreement').toList();
        } else if (sf.contains('loan')) {
          records = records.where((r) => !r.isCompletedState && !r.isNoActionRequired && r.overallStage == 'Loan').toList();
        } else if (sf.contains('installation')) {
          records = records.where((r) => !r.isCompletedState && !r.isNoActionRequired && r.overallStage == 'Installation').toList();
        } else if (sf.contains('rts')) {
          records = records.where((r) => !r.isCompletedState && !r.isNoActionRequired && r.overallStage == 'RTS').toList();
        } else if (sf.contains('subsidy')) {
          records = records.where((r) => !r.isCompletedState && !r.isNoActionRequired && r.overallStage == 'Subsidy').toList();
        } else if (sf.contains('completed')) {
          records = records.where((r) => r.isCompletedState || r.overallStage == 'Completed').toList();
        } else if (sf.contains('hold') || sf.contains('no action') || sf.contains('no_action')) {
          records = records.where((r) => r.isNoActionRequired).toList();
        }
      } else {
        // By default, Action Center shows only active actionable records (excludes Completed & Hold)
        records = records.where((r) => !r.isCompletedState && !r.isNoActionRequired && r.overallStage != 'Completed').toList();
      }

      // Sort Action Center: 1) Days in Stage DESC, 2) Application Days DESC, 3) Application Date ASC
      WorkflowEngine.sortRecordsForActionCenter(records);

      final totalCount = records.length;
      final pagedItems = records.skip(from).take(pageSize).toList();

      return PaginatedResult<ConsumerRecord>(
        items: pagedItems,
        totalCount: totalCount,
        page: page,
        pageSize: pageSize,
      );
    } catch (e, stack) {
      // ignore: avoid_print
      print('Error in RecordService.fetchActionCenterRecords: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch real database counts for all 10 Action Center operational queues
  static Future<Map<String, int>> fetchActionCenterQueueCounts() async {
    try {
      final response = await _client
          .from('consumer_records')
          .select('id, name, customer_work_state, status, agreement_status, loan_status, loan_sub_stage, installation_status, rts_status, subsidy_status, loan_required, followup_date, has_active_followup')
          .eq('deleted', false)
          .eq('is_merged', false);

      final List<dynamic> data = response as List<dynamic>;
      final records = data.map((j) => ConsumerRecord.fromJson(j as Map<String, dynamic>)).toList();

      int agreementPending = 0;
      int loanPending = 0;
      int installationPending = 0;
      int rtsPending = 0;
      int subsidyProcessing = 0;
      int todayFollowup = 0;
      int overdueFollowup = 0;
      int upcomingFollowup = 0;
      int onHold = 0;
      int completed = 0;

      for (final r in records) {
        if (r.isCompletedState || r.overallStage == 'Completed') {
          completed++;
        } else if (r.isHold || r.isNoActionRequired) {
          onHold++;
        } else {
          switch (r.overallStage) {
            case 'Agreement':
              agreementPending++;
              break;
            case 'Loan':
              loanPending++;
              break;
            case 'Installation':
              installationPending++;
              break;
            case 'RTS':
              rtsPending++;
              break;
            case 'Subsidy':
              subsidyProcessing++;
              break;
          }
        }

        // Follow-up views on active records
        if (!r.isCompletedState) {
          if (r.isFollowupToday) todayFollowup++;
          if (r.isFollowupOverdue) overdueFollowup++;
          if (r.isFollowupUpcoming) upcomingFollowup++;
        }
      }

      int miscCount = 0;
      try {
        final miscRes = await _client
            .from('customer_misc_actions')
            .select('id')
            .inFilter('status', ['Pending', 'In Progress'])
            .count(CountOption.exact);
        miscCount = miscRes.count;
      } catch (_) {}

      int issueCount = 0;
      try {
        final issueRes = await _client
            .from('customer_issues')
            .select('id')
            .inFilter('status', ['New', 'Assigned', 'In Progress', 'Hold'])
            .count(CountOption.exact);
        issueCount = issueRes.count;
      } catch (_) {}

      int paymentPendingCount = 0;
      try {
        final payRes = await _client
            .from('consumer_records')
            .select('id')
            .eq('deleted', false)
            .eq('is_merged', false)
            .not('customer_work_state', 'eq', 'ON_HOLD')
            .gt('pending_amount', 0)
            .count(CountOption.exact);
        paymentPendingCount = payRes.count;
      } catch (_) {}

      return {
        'Agreement Pending': agreementPending,
        'Loan Pending': loanPending,
        'Installation Pending': installationPending,
        'RTS Pending': rtsPending,
        'Subsidy Processing': subsidyProcessing,
        "Today's Follow-up": todayFollowup,
        "Overdue Follow-up": overdueFollowup,
        "Upcoming Follow-up": upcomingFollowup,
        'Hold': onHold,
        'Completed': completed,
        'MISC': miscCount,
        'General Issue': issueCount,
        'Payment Pending': paymentPendingCount,
      };
    } catch (e) {
      return {
        'Agreement Pending': 0,
        'Loan Pending': 0,
        'Installation Pending': 0,
        'RTS Pending': 0,
        'Subsidy Processing': 0,
        "Today's Follow-up": 0,
        "Overdue Follow-up": 0,
        "Upcoming Follow-up": 0,
        'Hold': 0,
        'Completed': 0,
        'MISC': 0,
        'General Issue': 0,
        'Payment Pending': 0,
      };
    }
  }

  /// Check whether customer has an active pending follow-up in customer_followups
  static Future<Map<String, dynamic>?> getActiveFollowupForRecord(String recordId) async {
    try {
      final response = await _client
          .from('customer_followups')
          .select('*')
          .eq('record_id', recordId)
          .eq('status', 'PENDING')
          .order('followup_date', ascending: true)
          .limit(1)
          .maybeSingle();
      return response as Map<String, dynamic>?;
    } catch (_) {
      return null;
    }
  }

  /// Update an existing pending follow-up in customer_followups and sync consumer_records
  static Future<ConsumerRecord> updateCustomerFollowup({
    required String followupId,
    required String recordId,
    required DateTime followupDate,
    required String followupReason,
    String? remarks,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toIso8601String();
    final dateStr = followupDate.toIso8601String().split('T')[0];

    // 1. Update customer_followups
    await _client.from('customer_followups').update({
      'followup_date': dateStr,
      'followup_reason': followupReason.trim(),
      'remarks': remarks?.trim(),
    }).eq('id', followupId);

    // 2. Update consumer_records
    final response = await _client.from('consumer_records').update({
      'has_active_followup': true,
      'followup_date': dateStr,
      'followup_reason': followupReason.trim(),
      'followup_remarks': remarks?.trim(),
      'updated_at': nowIso,
      'updated_by': user?.id,
    }).eq('id', recordId).select().single();

    return ConsumerRecord.fromJson(response);
  }

  /// Backward-compatible alias for fetchActionCenterRecords
  static Future<PaginatedResult<ConsumerRecord>> fetchPriorityRecords({
    int page = 1,
    int pageSize = 15,
    String? priorityFilter,
    String? applicationStatusFilter,
    String? assignedStaffFilter,
    String? searchQuery,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    return fetchActionCenterRecords(
      page: page,
      pageSize: pageSize,
      stageFilter: priorityFilter,
      assignedStaffFilter: assignedStaffFilter,
      searchQuery: searchQuery,
      startDate: startDate,
      endDate: endDate,
    );
  }

  // ==========================================================================
  // ACTION CENTER: 3 QUICK ACTIONS (MARK COMPLETE, MARK HOLD, MARK FOLLOW-UP)
  // ==========================================================================

  /// 1. MARK COMPLETE
  /// customer_work_state = COMPLETED
  /// Removes immediately from active Action Center. Kept available in Completed, History, Reports, Search, Customer Master.
  static Future<ConsumerRecord> markCustomerAsComplete(String recordId) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    String previousState = 'ACTIVE';
    String? consumerNo;
    try {
      final prev = await _client.from('consumer_records').select('customer_work_state, consumer_no').eq('id', recordId).maybeSingle();
      if (prev != null) {
        previousState = prev['customer_work_state'] as String? ?? 'ACTIVE';
        consumerNo = prev['consumer_no'] as String?;
      }
    } catch (_) {}

    final response = await _client
        .from('consumer_records')
        .update({
          'customer_work_state': 'COMPLETED',
          'updated_at': nowIso,
          'updated_by': user?.id,
        })
        .eq('id', recordId)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': consumerNo ?? updated.consumerNo,
        'action': 'MARK_COMPLETE',
        'field_name': 'customer_work_state',
        'old_value': previousState,
        'new_value': 'COMPLETED',
        'remarks': 'Marked Complete',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// 2. MARK HOLD
  /// customer_work_state = ON_HOLD
  /// Requires Hold Reason. Optional: Hold Remarks, Expected Follow-up Date.
  /// Removes immediately from active Action Center. Kept available in On Hold, History, Reports, Search.
  static Future<ConsumerRecord> markCustomerAsHold({
    required String recordId,
    required String reason,
    String? remarks,
    DateTime? expectedFollowupDate,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    String previousState = 'ACTIVE';
    String? consumerNo;
    try {
      final prev = await _client.from('consumer_records').select('customer_work_state, consumer_no').eq('id', recordId).maybeSingle();
      if (prev != null) {
        previousState = prev['customer_work_state'] as String? ?? 'ACTIVE';
        consumerNo = prev['consumer_no'] as String?;
      }
    } catch (_) {}

    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Admin';
    final expectedDateStr = expectedFollowupDate?.toIso8601String().split('T')[0];

    final response = await _client
        .from('consumer_records')
        .update({
          'customer_work_state': 'ON_HOLD',
          'hold_reason': reason.trim(),
          'hold_remarks': remarks?.trim(),
          'expected_followup_date': expectedDateStr,
          'hold_date': nowIso,
          'no_action_reason': reason.trim(),
          'no_action_date': nowIso,
          'no_action_by': user?.id,
          'no_action_by_name': userName,
          'updated_at': nowIso,
          'updated_by': user?.id,
        })
        .eq('id', recordId)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': consumerNo ?? updated.consumerNo,
        'action': 'MARK_HOLD',
        'field_name': 'customer_work_state',
        'old_value': previousState,
        'new_value': 'ON_HOLD',
        'reason': reason.trim(),
        'remarks': remarks?.trim(),
        'metadata': {
          if (expectedDateStr != null) 'expected_followup_date': expectedDateStr,
        },
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Backward-compatible alias for markCustomerAsHold
  static Future<ConsumerRecord> markCustomerAsNoActionRequired({
    required String recordId,
    required String reason,
    String? freeTextDetails,
  }) async {
    return markCustomerAsHold(
      recordId: recordId,
      reason: reason,
      remarks: freeTextDetails,
    );
  }

  /// REOPEN CUSTOMER
  /// customer_work_state = ACTIVE
  /// Recalculates current stage and returns customer to correct Action Center queue.
  static Future<ConsumerRecord> reopenCustomer(String recordId) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    String previousState = 'ON_HOLD';
    String? consumerNo;
    try {
      final prev = await _client.from('consumer_records').select('customer_work_state, consumer_no').eq('id', recordId).maybeSingle();
      if (prev != null) {
        previousState = prev['customer_work_state'] as String? ?? 'ON_HOLD';
        consumerNo = prev['consumer_no'] as String?;
      }
    } catch (_) {}

    final response = await _client
        .from('consumer_records')
        .update({
          'customer_work_state': 'ACTIVE',
          'no_action_reason': null,
          'no_action_date': null,
          'no_action_by': null,
          'no_action_by_name': null,
          'hold_reason': null,
          'hold_date': null,
          'hold_remarks': null,
          'expected_followup_date': null,
          'updated_at': nowIso,
          'updated_by': user?.id,
        })
        .eq('id', recordId)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': consumerNo ?? updated.consumerNo,
        'action': 'REOPEN_CUSTOMER',
        'field_name': 'customer_work_state',
        'old_value': previousState,
        'new_value': 'ACTIVE',
        'remarks': 'Reopened and returned to active Action Center',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// 3. MARK FOLLOW-UP
  /// Schedules follow-up: Follow-up Date, Follow-up Reason, Remarks.
  /// Categorized as: Today's Follow-up, Overdue Follow-up, Upcoming Follow-up.
  static Future<ConsumerRecord> markCustomerFollowup({
    required String recordId,
    required DateTime followupDate,
    required String followupReason,
    String? remarks,
    String? relatedType,
    String? relatedId,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final dateStr = followupDate.toIso8601String().split('T')[0];
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';

    String? consumerNo;
    try {
      final prev = await _client.from('consumer_records').select('consumer_no').eq('id', recordId).maybeSingle();
      if (prev != null) {
        consumerNo = prev['consumer_no'] as String?;
      }
    } catch (_) {}

    // 1. Update consumer_records with current active follow-up
    final response = await _client
        .from('consumer_records')
        .update({
          'has_active_followup': true,
          'followup_date': dateStr,
          'followup_reason': followupReason.trim(),
          'followup_remarks': remarks?.trim(),
          'updated_at': nowIso,
          'updated_by': user?.id,
        })
        .eq('id', recordId)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    // 2. Insert into customer_followups history table
    try {
      final payload = <String, dynamic>{
        'record_id': recordId,
        'consumer_no': consumerNo ?? updated.consumerNo,
        'followup_date': dateStr,
        'followup_reason': followupReason.trim(),
        'remarks': remarks?.trim(),
        'status': 'PENDING',
        'created_at': nowIso,
        'created_by': user?.id,
        'created_by_name': userName,
      };
      if (relatedType != null) payload['related_type'] = relatedType;
      if (relatedId != null) payload['related_id'] = relatedId;

      await _client.from('customer_followups').insert(payload);
    } catch (e) {
      // ignore: avoid_print
      print('Failed to insert customer_followups: $e');
    }

    // 3. Write to audit_logs
    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': consumerNo ?? updated.consumerNo,
        'action': 'MARK_FOLLOWUP',
        'field_name': 'has_active_followup',
        'old_value': 'false',
        'new_value': 'true',
        'reason': followupReason.trim(),
        'remarks': remarks?.trim(),
        'metadata': {
          'followup_date': dateStr,
          'followup_reason': followupReason.trim(),
        },
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });

      await ActivityLogService.logActivity(
        recordId: recordId,
        consumerNo: consumerNo ?? updated.consumerNo,
        customerName: updated.name,
        village: updated.address ?? '-',
        module: 'Follow-up',
        action: 'Follow-up Created',
        oldValue: 'None',
        newValue: followupReason.trim(),
        remarks: remarks?.trim(),
        source: 'Admin Web',
      );
    } catch (_) {}

    return updated;
  }

  /// FOLLOW-UP DONE
  /// Records Follow-up Result, Remarks, and Optional Next Follow-up Date.
  /// Saves every follow-up in history. Does NOT automatically change Work Stage or Sub-Stage.
  static Future<ConsumerRecord> completeCustomerFollowup({
    required String recordId,
    required String followupResult,
    String? remarks,
    DateTime? nextFollowupDate,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final nextDateStr = nextFollowupDate?.toIso8601String().split('T')[0];
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';

    String? consumerNo;
    try {
      final prev = await _client.from('consumer_records').select('consumer_no').eq('id', recordId).maybeSingle();
      if (prev != null) {
        consumerNo = prev['consumer_no'] as String?;
      }
    } catch (_) {}

    // 1. Find the single most recent pending followup and mark only that one as COMPLETED
    try {
      final pendingFollowup = await _client
          .from('customer_followups')
          .select('id')
          .eq('record_id', recordId)
          .eq('status', 'PENDING')
          .order('followup_date', ascending: true)
          .limit(1)
          .maybeSingle();

      if (pendingFollowup != null) {
        await _client
            .from('customer_followups')
            .update({
              'status': 'COMPLETED',
              'followup_result': followupResult.trim(),
              'result_remarks': remarks?.trim(),
              'next_followup_date': nextDateStr,
              'completed_at': nowIso,
              'completed_by': user?.id,
              'completed_by_name': userName,
            })
            .eq('id', pendingFollowup['id']);
      }
    } catch (e) {
      // ignore: avoid_print
      print('Failed to complete pending customer_followup: $e');
    }

    // 2. If nextFollowupDate is given, create new pending follow-up and keep active
    final updatePayload = <String, dynamic>{
      'last_followup_result': followupResult.trim(),
      'updated_at': nowIso,
      'updated_by': user?.id,
    };

    if (nextFollowupDate != null) {
      updatePayload['has_active_followup'] = true;
      updatePayload['followup_date'] = nextDateStr;
      updatePayload['followup_reason'] = 'Follow-up Call';
      updatePayload['followup_remarks'] = remarks?.trim();

      try {
        await _client.from('customer_followups').insert({
          'record_id': recordId,
          'consumer_no': consumerNo ?? '',
          'followup_date': nextDateStr,
          'followup_reason': 'Follow-up Call',
          'remarks': remarks?.trim(),
          'status': 'PENDING',
          'created_at': nowIso,
          'created_by': user?.id,
          'created_by_name': userName,
        });
      } catch (_) {}
    } else {
      updatePayload['has_active_followup'] = false;
    }

    final response = await _client
        .from('consumer_records')
        .update(updatePayload)
        .eq('id', recordId)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    // 3. Write to audit_logs
    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': consumerNo ?? updated.consumerNo,
        'action': 'FOLLOWUP_DONE',
        'field_name': 'followup_result',
        'old_value': 'PENDING',
        'new_value': followupResult.trim(),
        'reason': followupResult.trim(),
        'remarks': remarks?.trim(),
        'metadata': {
          'followup_result': followupResult.trim(),
          if (nextDateStr != null) 'next_followup_date': nextDateStr,
        },
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });

      await ActivityLogService.logActivity(
        recordId: recordId,
        consumerNo: consumerNo ?? updated.consumerNo,
        customerName: updated.name,
        village: updated.address ?? '-',
        module: 'Follow-up',
        action: 'Follow-up Completed',
        oldValue: 'PENDING',
        newValue: followupResult.trim(),
        nextAction: nextDateStr != null ? 'Next Follow-up: $nextDateStr' : null,
        remarks: remarks?.trim(),
        source: 'Admin Web',
      );
    } catch (_) {}

    return updated;
  }

  /// Fetch follow-up history for a customer
  static Future<List<Map<String, dynamic>>> fetchCustomerFollowupHistory(String recordId) async {
    try {
      final res = await _client
          .from('customer_followups')
          .select('*')
          .eq('record_id', recordId)
          .order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(res as List);
    } catch (_) {
      return [];
    }
  }

  /// Mark loan as Rejected with reason, bank remarks, correction required, and log audit entry
  static Future<ConsumerRecord> markLoanRejected({
    required String recordId,
    required String rejectionReason,
    String? bankRemarks,
    required String correctionRequired,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('consumer_records')
        .update({
          'loan_status': 'Rejected',
          'loan_sub_stage': 'Loan Rejected',
          'rejection_reason': rejectionReason,
          'bank_remarks': bankRemarks,
          'correction_required': correctionRequired,
          'rejection_date': nowIso,
          'customer_work_state': 'ACTIVE',
          'updated_at': nowIso,
          'updated_by': user?.id,
        })
        .eq('id', recordId)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': updated.consumerNo,
        'action': 'LOAN_REJECTED',
        'field_name': 'loan_sub_stage',
        'old_value': 'File at Bank',
        'new_value': 'Loan Rejected',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Create new Loan Attempt, increment reapply count, set loan_sub_stage = 'Loan Applied', update history log
  static Future<ConsumerRecord> reapplyLoan({
    required ConsumerRecord currentRecord,
    String? remarks,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final nextAttemptNo = currentRecord.loanReapplyCount + 1;
    final newAttempt = {
      'attempt_number': nextAttemptNo,
      'reapply_date': nowIso,
      'previous_rejection_reason': currentRecord.rejectionReason,
      'previous_bank_remarks': currentRecord.bankRemarks,
      'previous_rejection_date': currentRecord.rejectionDate?.toUtc().toIso8601String(),
      'remarks': remarks ?? 'Re-applied by staff',
    };

    final updatedAttempts = List<Map<String, dynamic>>.from(currentRecord.loanAttempts)..add(newAttempt);

    final response = await _client
        .from('consumer_records')
        .update({
          'loan_status': 'Applied',
          'loan_sub_stage': 'Loan Applied',
          'loan_reapply_count': nextAttemptNo,
          'last_reapply_date': nowIso,
          'loan_applied_date': nowIso,
          'loan_attempts': updatedAttempts,
          'customer_work_state': 'ACTIVE',
          'updated_at': nowIso,
          'updated_by': user?.id,
        })
        .eq('id', currentRecord.id!)
        .select()
        .single();

    final updated = ConsumerRecord.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': currentRecord.id!,
        'consumer_no': updated.consumerNo,
        'action': 'LOAN_REAPPLY',
        'field_name': 'loan_sub_stage',
        'old_value': currentRecord.loanSubStage,
        'new_value': 'Loan Applied (Attempt #$nextAttemptNo)',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  // ===========================================================================
  // MISC (MISCELLANEOUS CUSTOMER ACTIONS) SERVICES
  // Architecture Rule: MISC is an action, NOT a workflow stage.
  // ===========================================================================

  /// Fetch paginated MISC actions with filtering and search
  static Future<PaginatedResult<CustomerMiscAction>> fetchMiscActions({
    int page = 1,
    int pageSize = 15,
    String? statusFilter, // 'Active' (default), 'All', 'Pending', 'In Progress', 'Hold', 'Completed', 'Cancelled'
    String? assignedStaffFilter,
    String? searchQuery,
    String? priorityFilter,
    String? reasonFilter,
  }) async {
    try {
      final from = (page - 1) * pageSize;
      final to = from + pageSize - 1;

      var filterBuilder = _client.from('customer_misc_actions').select('*');

      // Status filter
      final s = statusFilter ?? 'Active';
      if (s == 'Active') {
        filterBuilder = filterBuilder.inFilter('status', ['Pending', 'In Progress']);
      } else if (s != 'All' && s.isNotEmpty) {
        filterBuilder = filterBuilder.eq('status', s);
      }

      // Staff filter
      if (assignedStaffFilter != null && assignedStaffFilter != 'All' && assignedStaffFilter.isNotEmpty) {
        filterBuilder = filterBuilder.eq('assigned_staff_name', assignedStaffFilter);
      }

      // Priority filter
      if (priorityFilter != null && priorityFilter != 'All' && priorityFilter.isNotEmpty) {
        filterBuilder = filterBuilder.eq('priority', priorityFilter);
      }

      // Reason filter
      if (reasonFilter != null && reasonFilter != 'All' && reasonFilter.isNotEmpty) {
        filterBuilder = filterBuilder.eq('reason', reasonFilter);
      }

      // Search Query
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final term = '%${searchQuery.trim()}%';
        filterBuilder = filterBuilder.or(
          'customer_name.ilike.$term,consumer_no.ilike.$term,mobile.ilike.$term,reason.ilike.$term,description.ilike.$term',
        );
      }

      final response = await filterBuilder
          .order('created_at', ascending: false)
          .range(from, to)
          .count(CountOption.exact);

      final List<dynamic> data = response.data;
      final int totalCount = response.count;

      final items = data
          .map((json) => CustomerMiscAction.fromJson(json as Map<String, dynamic>))
          .toList();

      return PaginatedResult<CustomerMiscAction>(
        items: items,
        totalCount: totalCount,
        page: page,
        pageSize: pageSize,
      );
    } catch (e, stack) {
      // ignore: avoid_print
      print('RecordService.fetchMiscActions error: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch all MISC actions for a specific customer record
  static Future<List<CustomerMiscAction>> fetchMiscActionsForCustomer(String recordId) async {
    try {
      final response = await _client
          .from('customer_misc_actions')
          .select('*')
          .eq('record_id', recordId)
          .order('created_at', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((j) => CustomerMiscAction.fromJson(j as Map<String, dynamic>)).toList();
    } catch (e) {
      // ignore: avoid_print
      print('RecordService.fetchMiscActionsForCustomer error: $e');
      return [];
    }
  }

  /// Check whether an active MISC action already exists for this customer with the same reason
  static Future<CustomerMiscAction?> checkDuplicateMiscAction({
    required String recordId,
    required String reason,
  }) async {
    try {
      final response = await _client
          .from('customer_misc_actions')
          .select('*')
          .eq('record_id', recordId)
          .eq('reason', reason.trim())
          .inFilter('status', ['Pending', 'In Progress'])
          .maybeSingle();

      if (response == null) return null;
      return CustomerMiscAction.fromJson(response);
    } catch (e) {
      return null;
    }
  }

  /// Create a new MISC action with duplicate protection audit logging
  static Future<CustomerMiscAction> createMiscAction(CustomerMiscAction action) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final payload = action.toJson();
    if (user != null) {
      payload['created_by'] = user.id;
      payload['created_by_name'] = user.email?.split('@')[0] ?? 'Staff';
    }

    final response = await _client
        .from('customer_misc_actions')
        .insert(payload)
        .select()
        .single();

    final created = CustomerMiscAction.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': created.recordId,
        'consumer_no': created.consumerNo,
        'action': 'MISC_ACTION_CREATED',
        'field_name': 'misc_reason',
        'old_value': null,
        'new_value': '${created.reason} (${created.priority})',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'remarks': created.description ?? created.remarks,
        'created_at': nowIso,
      });
    } catch (_) {}

    return created;
  }

  /// Update an existing MISC action
  static Future<CustomerMiscAction> updateMiscAction(CustomerMiscAction action) async {
    if (action.id == null) throw Exception('Cannot update MISC action without ID');

    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final payload = action.toJson();

    final response = await _client
        .from('customer_misc_actions')
        .update(payload)
        .eq('id', action.id!)
        .select()
        .single();

    final updated = CustomerMiscAction.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': updated.recordId,
        'consumer_no': updated.consumerNo,
        'action': 'MISC_ACTION_UPDATED',
        'field_name': 'misc_action',
        'old_value': null,
        'new_value': '${updated.reason} - ${updated.status}',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Complete a MISC action: sets status='Completed', stamps completed_at and completed_by
  /// Note: Does NOT modify the customer's workflow state or main customer record.
  static Future<CustomerMiscAction> completeMiscAction({
    required String id,
    String? remarks,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final updatePayload = <String, dynamic>{
      'status': 'Completed',
      'completed_at': nowIso,
      'completed_by': user?.id,
      'completed_by_name': user?.email?.split('@')[0] ?? 'Staff',
    };
    if (remarks != null && remarks.trim().isNotEmpty) {
      updatePayload['remarks'] = remarks.trim();
    }

    final response = await _client
        .from('customer_misc_actions')
        .update(updatePayload)
        .eq('id', id)
        .select()
        .single();

    final completed = CustomerMiscAction.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': completed.recordId,
        'consumer_no': completed.consumerNo,
        'action': 'MISC_ACTION_COMPLETED',
        'field_name': 'misc_status',
        'old_value': 'Pending',
        'new_value': 'Completed',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'remarks': remarks,
        'created_at': nowIso,
      });
    } catch (_) {}

    return completed;
  }

  /// Hold a MISC action: requires hold reason, sets status='Hold'
  /// Note: Does NOT modify the customer's workflow state or main customer record.
  static Future<CustomerMiscAction> holdMiscAction({
    required String id,
    required String holdReason,
    String? remarks,
  }) async {
    final cleanReason = holdReason.trim();
    if (cleanReason.isEmpty) {
      throw Exception('Hold Reason is required to put a MISC action on hold.');
    }

    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final updatePayload = <String, dynamic>{
      'status': 'Hold',
      'hold_reason': cleanReason,
    };
    if (remarks != null && remarks.trim().isNotEmpty) {
      updatePayload['remarks'] = remarks.trim();
    }

    final response = await _client
        .from('customer_misc_actions')
        .update(updatePayload)
        .eq('id', id)
        .select()
        .single();

    final onHold = CustomerMiscAction.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': onHold.recordId,
        'consumer_no': onHold.consumerNo,
        'action': 'MISC_ACTION_HOLD',
        'field_name': 'misc_status',
        'old_value': 'Pending',
        'new_value': 'Hold ($cleanReason)',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'remarks': remarks,
        'created_at': nowIso,
      });
    } catch (_) {}

    return onHold;
  }

  /// Reopen a held or completed MISC action: sets status='Pending'
  static Future<CustomerMiscAction> reopenMiscAction(String id) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('customer_misc_actions')
        .update({
          'status': 'Pending',
          'hold_reason': null,
        })
        .eq('id', id)
        .select()
        .single();

    final reopened = CustomerMiscAction.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': reopened.recordId,
        'consumer_no': reopened.consumerNo,
        'action': 'MISC_ACTION_REOPENED',
        'field_name': 'misc_status',
        'old_value': 'Hold',
        'new_value': 'Pending',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return reopened;
  }

  /// Fetch metrics summary for MISC actions (Daily Workbook & Reports)
  static Future<Map<String, int>> fetchMiscMetrics() async {
    try {
      final response = await _client
          .from('customer_misc_actions')
          .select('id, status, due_date, completed_at');

      final List<dynamic> data = response as List<dynamic>;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      int active = 0;
      int todaysDue = 0;
      int overdue = 0;
      int completedToday = 0;
      int totalCompleted = 0;
      int onHold = 0;

      for (final item in data) {
        final status = item['status'] as String? ?? 'Pending';
        final dueDateStr = item['due_date'] as String?;
        final completedAtStr = item['completed_at'] as String?;

        final isPendingOrInProg = status == 'Pending' || status == 'In Progress';

        if (isPendingOrInProg) {
          active++;
          if (dueDateStr != null) {
            final d = DateTime.tryParse(dueDateStr);
            if (d != null) {
              final due = DateTime(d.year, d.month, d.day);
              if (due.isAtSameMomentAs(today)) {
                todaysDue++;
              } else if (due.isBefore(today)) {
                overdue++;
              }
            }
          }
        } else if (status == 'Hold') {
          onHold++;
        } else if (status == 'Completed') {
          totalCompleted++;
          if (completedAtStr != null) {
            final c = DateTime.tryParse(completedAtStr);
            if (c != null) {
              final compDate = DateTime(c.year, c.month, c.day);
              if (compDate.isAtSameMomentAs(today)) {
                completedToday++;
              }
            }
          }
        }
      }

      return {
        'active': active,
        'today': todaysDue,
        'overdue': overdue,
        'completed_today': completedToday,
        'total_completed': totalCompleted,
        'hold': onHold,
      };
    } catch (e) {
      return {
        'active': 0,
        'today': 0,
        'overdue': 0,
        'completed_today': 0,
        'total_completed': 0,
        'hold': 0,
      };
    }
  }

  // ============================================================================
  // MODULE 6: GENERAL ISSUE SERVICE METHODS
  // ============================================================================

  /// Fetch paginated General Issues with smart filters
  static Future<PaginatedResult<CustomerIssue>> fetchIssues({
    int page = 1,
    int pageSize = 25,
    String? statusFilter,
    String? typeFilter,
    String? priorityFilter,
    String? assignedStaffFilter,
    String? searchQuery,
    bool onlyStuck = false,
  }) async {
    try {
      final from = (page - 1) * pageSize;
      final to = from + pageSize - 1;

      var query = _client.from('customer_issues').select();

      if (statusFilter != null && statusFilter.isNotEmpty && statusFilter != 'All') {
        if (statusFilter == 'Active') {
          query = query.inFilter('status', ['New', 'Assigned', 'In Progress', 'Hold']);
        } else if (statusFilter == 'Closed/Resolved') {
          query = query.inFilter('status', ['Resolved', 'Closed', 'Cancelled']);
        } else {
          query = query.eq('status', statusFilter);
        }
      }

      if (typeFilter != null && typeFilter.isNotEmpty && typeFilter != 'All') {
        query = query.eq('issue_type', typeFilter);
      }

      if (priorityFilter != null && priorityFilter.isNotEmpty && priorityFilter != 'All') {
        query = query.eq('priority', priorityFilter);
      }

      if (assignedStaffFilter != null && assignedStaffFilter.isNotEmpty && assignedStaffFilter != 'All') {
        query = query.eq('assigned_staff', assignedStaffFilter);
      }

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final term = '%${searchQuery.trim()}%';
        query = query.or('customer_name.ilike.$term,consumer_no.ilike.$term,title.ilike.$term,mobile_number.ilike.$term');
      }

      final response = await query
          .order('created_at', ascending: false)
          .range(from, to)
          .count(CountOption.exact);

      final List<dynamic> data = response.data;
      final int totalCount = response.count;
      var items = data.map((json) => CustomerIssue.fromJson(json as Map<String, dynamic>)).toList();

      if (onlyStuck) {
        items = items.where((i) => i.isStuck).toList();
      }

      return PaginatedResult(
        items: items,
        totalCount: onlyStuck ? items.length : totalCount,
        page: page,
        pageSize: pageSize,
      );
    } catch (e) {
      return PaginatedResult(items: [], totalCount: 0, page: page, pageSize: pageSize);
    }
  }

  /// Fetch all issues for a specific customer
  static Future<List<CustomerIssue>> fetchCustomerIssues(String customerId) async {
    try {
      final response = await _client
          .from('customer_issues')
          .select()
          .eq('customer_id', customerId)
          .order('created_at', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) => CustomerIssue.fromJson(json as Map<String, dynamic>)).toList();
    } catch (e) {
      return [];
    }
  }

  /// Check for an existing active duplicate issue for same customer + issue type
  static Future<CustomerIssue?> checkDuplicateIssue({
    required String customerId,
    required String issueType,
  }) async {
    try {
      final response = await _client
          .from('customer_issues')
          .select()
          .eq('customer_id', customerId)
          .eq('issue_type', issueType)
          .inFilter('status', ['New', 'Assigned', 'In Progress', 'Hold'])
          .maybeSingle();

      if (response != null) {
        return CustomerIssue.fromJson(response);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Create a new General Issue
  static Future<CustomerIssue> createIssue(CustomerIssue issue) async {
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final payload = issue.toJson();
    payload['created_by'] = user?.id;
    payload['created_by_name'] = userName;
    payload['created_at'] = nowIso;
    payload['updated_at'] = nowIso;

    final response = await _client.from('customer_issues').insert(payload).select().single();
    final created = CustomerIssue.fromJson(response);

    // Record in issue history
    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': created.id,
        'action_type': 'CREATED',
        'old_value': null,
        'new_value': created.status,
        'remarks': 'Issue reported: ${created.title}',
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });

      await _client.from('audit_logs').insert({
        'record_id': created.customerId,
        'consumer_no': created.consumerNo,
        'action': 'ISSUE_CREATED',
        'field_name': 'issue',
        'old_value': null,
        'new_value': '${created.issueType}: ${created.title}',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return created;
  }

  /// Update an existing General Issue
  static Future<CustomerIssue> updateIssue(CustomerIssue issue) async {
    if (issue.id == null) throw Exception('Issue ID cannot be null for update');
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final payload = issue.toJson();
    payload['updated_by'] = user?.id;
    payload['updated_by_name'] = userName;
    payload['updated_at'] = nowIso;

    final response = await _client
        .from('customer_issues')
        .update(payload)
        .eq('id', issue.id!)
        .select()
        .single();

    final updated = CustomerIssue.fromJson(response);

    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': updated.id,
        'action_type': 'UPDATE',
        'remarks': 'Issue updated by $userName',
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Assign or reassign an issue to staff
  static Future<CustomerIssue> assignIssue({
    required String issueId,
    String? staffName,
    String? assignedStaff,
  }) async {
    final staff = staffName ?? assignedStaff ?? '';
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final prev = await _client.from('customer_issues').select('assigned_staff, status').eq('id', issueId).single();
    final oldStaff = prev['assigned_staff'] as String?;
    final currentStatus = prev['status'] as String? ?? 'New';
    final newStatus = currentStatus == 'New' ? 'Assigned' : currentStatus;

    final response = await _client
        .from('customer_issues')
        .update({
          'assigned_staff': staff,
          'assigned_date': nowIso,
          'status': newStatus,
          'updated_by': user?.id,
          'updated_by_name': userName,
          'updated_at': nowIso,
        })
        .eq('id', issueId)
        .select()
        .single();

    final updated = CustomerIssue.fromJson(response);

    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': issueId,
        'action_type': oldStaff == null ? 'ASSIGNED' : 'REASSIGNED',
        'old_value': oldStaff ?? 'None',
        'new_value': staff,
        'remarks': 'Assigned to $staff',
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Mark issue On Hold
  static Future<CustomerIssue> holdIssue({
    required String issueId,
    String? holdReason,
    String? remarks,
  }) async {
    final reason = holdReason ?? remarks ?? 'On Hold';
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('customer_issues')
        .update({
          'status': 'Hold',
          'hold_reason': reason.trim(),
          'updated_by': user?.id,
          'updated_by_name': userName,
          'updated_at': nowIso,
        })
        .eq('id', issueId)
        .select()
        .single();

    final updated = CustomerIssue.fromJson(response);

    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': issueId,
        'action_type': 'HOLD',
        'new_value': 'Hold: $reason',
        'remarks': reason.trim(),
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Resolve an issue
  static Future<CustomerIssue> resolveIssue({
    required String issueId,
    String? resolutionRemarks,
    String? remarks,
  }) async {
    final resRemarks = resolutionRemarks ?? remarks ?? 'Resolved';
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('customer_issues')
        .update({
          'status': 'Resolved',
          'resolution_remarks': resRemarks.trim(),
          'resolved_by': user?.id,
          'resolved_by_name': userName,
          'resolved_at': nowIso,
          'updated_by': user?.id,
          'updated_by_name': userName,
          'updated_at': nowIso,
        })
        .eq('id', issueId)
        .select()
        .single();

    final updated = CustomerIssue.fromJson(response);

    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': issueId,
        'action_type': 'RESOLVED',
        'new_value': 'Resolved',
        'remarks': resRemarks.trim(),
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Close an issue
  static Future<CustomerIssue> closeIssue({
    required String issueId,
    String? remarks,
  }) async {
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('customer_issues')
        .update({
          'status': 'Closed',
          'remarks': remarks?.trim(),
          'closed_by': user?.id,
          'closed_by_name': userName,
          'closed_at': nowIso,
          'updated_by': user?.id,
          'updated_by_name': userName,
          'updated_at': nowIso,
        })
        .eq('id', issueId)
        .select()
        .single();

    final updated = CustomerIssue.fromJson(response);

    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': issueId,
        'action_type': 'CLOSED',
        'new_value': 'Closed',
        'remarks': remarks?.trim(),
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Reopen an issue
  static Future<CustomerIssue> reopenIssue({
    required String issueId,
    String? remarks,
  }) async {
    final targetId = issueId;
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('customer_issues')
        .update({
          'status': 'In Progress',
          'hold_reason': null,
          'resolution_remarks': null,
          'resolved_at': null,
          'resolved_by': null,
          'closed_at': null,
          'closed_by': null,
          'updated_by': user?.id,
          'updated_by_name': userName,
          'updated_at': nowIso,
        })
        .eq('id', targetId)
        .select()
        .single();

    final updated = CustomerIssue.fromJson(response);

    try {
      await _client.from('customer_issue_history').insert({
        'issue_id': targetId,
        'action_type': 'REOPENED',
        'new_value': 'In Progress',
        'remarks': remarks?.trim() ?? 'Issue reopened by $userName',
        'changed_by': user?.id,
        'changed_by_name': userName,
        'created_at': nowIso,
      });
    } catch (_) {}

    return updated;
  }

  /// Fetch history for an issue
  static Future<List<CustomerIssueHistory>> fetchIssueHistory(String issueId) async {
    try {
      final response = await _client
          .from('customer_issue_history')
          .select()
          .eq('issue_id', issueId)
          .order('created_at', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((j) => CustomerIssueHistory.fromJson(j as Map<String, dynamic>)).toList();
    } catch (e) {
      return [];
    }
  }

  // ============================================================================
  // MODULE 7: PAYMENT SERVICE METHODS
  // ============================================================================

  /// Fetch all payment transactions for a customer
  static Future<List<PaymentTransaction>> fetchPaymentTransactions(String customerId) async {
    try {
      final response = await _client
          .from('customer_payment_transactions')
          .select()
          .eq('customer_id', customerId)
          .order('payment_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) => PaymentTransaction.fromJson(json as Map<String, dynamic>)).toList();
    } catch (e) {
      return [];
    }
  }

  /// Check duplicate payment before submission
  static Future<PaymentTransaction?> checkDuplicatePayment({
    required String customerId,
    required double amount,
    required DateTime paymentDate,
    String? referenceNumber,
  }) async {
    try {
      final dateStr = paymentDate.toIso8601String().split('T')[0];
      var query = _client
          .from('customer_payment_transactions')
          .select()
          .eq('customer_id', customerId)
          .eq('amount', amount)
          .eq('payment_date', dateStr)
          .eq('status', 'Valid');

      if (referenceNumber != null && referenceNumber.trim().isNotEmpty) {
        query = query.eq('reference_number', referenceNumber.trim());
      }

      final response = await query.maybeSingle();
      if (response != null) {
        return PaymentTransaction.fromJson(response);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Add a new payment transaction with live balance update
  static Future<PaymentTransaction> addPaymentTransaction(
    PaymentTransaction transaction, {
    double? customerTotalAmount,
    DateTime? paymentDueDate,
  }) async {
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    // 1. If totalAmount or dueDate is passed and changed, update consumer_records first
    if (customerTotalAmount != null || paymentDueDate != null) {
      final updateMap = <String, dynamic>{};
      if (customerTotalAmount != null) updateMap['total_amount'] = customerTotalAmount;
      if (paymentDueDate != null) {
        updateMap['payment_due_date'] = paymentDueDate.toIso8601String().split('T')[0];
      }
      if (updateMap.isNotEmpty) {
        await _client.from('consumer_records').update(updateMap).eq('id', transaction.customerId);
      }
    }

    // 2. Insert transaction (Trigger automatically recalculates paid_amount, pending_amount, payment_status)
    final payload = transaction.toJson();
    payload['created_by'] = user?.id;
    payload['created_by_name'] = userName;
    payload['created_at'] = nowIso;
    payload['updated_at'] = nowIso;

    final response = await _client
        .from('customer_payment_transactions')
        .insert(payload)
        .select()
        .single();

    final created = PaymentTransaction.fromJson(response);

    // 3. Audit log
    try {
      await _client.from('audit_logs').insert({
        'record_id': created.customerId,
        'consumer_no': created.consumerNo,
        'action': 'PAYMENT_RECEIVED',
        'field_name': 'paid_amount',
        'old_value': null,
        'new_value': '₹${created.amount} via ${created.paymentMode} (Ref: ${created.referenceNumber ?? "N/A"})',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return created;
  }

  /// Reverse a payment transaction
  static Future<PaymentTransaction> reversePaymentTransaction({
    required String transactionId,
    required String reason,
  }) async {
    final user = SupabaseService.currentUser;
    final userName = user?.userMetadata?['name'] as String? ?? user?.email ?? 'Staff';
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final response = await _client
        .from('customer_payment_transactions')
        .update({
          'status': 'Reversed',
          'reversal_reason': reason.trim(),
          'updated_by': user?.id,
          'updated_by_name': userName,
          'updated_at': nowIso,
        })
        .eq('id', transactionId)
        .select()
        .single();

    final reversed = PaymentTransaction.fromJson(response);

    try {
      await _client.from('audit_logs').insert({
        'record_id': reversed.customerId,
        'consumer_no': reversed.consumerNo,
        'action': 'PAYMENT_REVERSED',
        'field_name': 'payment_transaction',
        'old_value': '₹${reversed.amount}',
        'new_value': 'Reversed: $reason',
        'changed_by': user?.id,
        'source': 'Admin Web',
        'created_at': nowIso,
      });
    } catch (_) {}

    return reversed;
  }

  /// Update a payment transaction (amount, date, mode, remarks, payment_type)
  static Future<void> updatePaymentTransaction(PaymentTransaction transaction) async {
    if (transaction.id == null) return;
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    await _client.from('customer_payment_transactions').update({
      'amount': transaction.amount,
      'payment_date': transaction.paymentDate.toIso8601String().split('T')[0],
      'payment_mode': transaction.paymentMode,
      'payment_type': transaction.paymentType,
      'remarks': transaction.remarks,
      'updated_by': user?.id,
      'updated_at': nowIso,
    }).eq('id', transaction.id!);
  }

  /// Delete (or soft delete) a payment transaction
  static Future<void> deletePaymentTransaction(String transactionId) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    await _client.from('customer_payment_transactions').update({
      'deleted': true,
      'status': 'Cancelled',
      'updated_by': user?.id,
      'updated_at': nowIso,
    }).eq('id', transactionId);
  }

  /// Update customer total contract amount, loan approved amount & payment due date
  static Future<void> updateCustomerPaymentProfile({
    required String customerId,
    required double totalAmount,
    double? loanSanctionedAmount,
    DateTime? paymentDueDate,
  }) async {
    final user = SupabaseService.currentUser;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final updateMap = <String, dynamic>{
      'total_amount': totalAmount,
      'updated_at': nowIso,
    };
    if (loanSanctionedAmount != null) {
      updateMap['loan_sanctioned_amount'] = loanSanctionedAmount;
    }
    if (paymentDueDate != null) {
      updateMap['payment_due_date'] = paymentDueDate.toIso8601String().split('T')[0];
    }

    await _client.from('consumer_records').update(updateMap).eq('id', customerId);

    // Trigger recalculation by touching any transaction or running update
    try {
      final txs = await fetchPaymentTransactions(customerId);
      double validPaid = 0;
      for (final tx in txs) {
        if (tx.isValid) validPaid += tx.amount;
      }
      final pending = (totalAmount - validPaid).clamp(0.0, double.infinity);
      String status;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      if (totalAmount > 0 && validPaid >= totalAmount) {
        status = 'Paid';
      } else if (paymentDueDate != null &&
          DateTime(paymentDueDate.year, paymentDueDate.month, paymentDueDate.day).isBefore(today) &&
          pending > 0) {
        status = 'Overdue';
      } else if (validPaid > 0 && pending > 0) {
        status = 'Partially Paid';
      } else {
        status = 'Pending';
      }

      await _client.from('consumer_records').update({
        'paid_amount': validPaid,
        'pending_amount': pending,
        'payment_status': status,
      }).eq('id', customerId);
    } catch (_) {}
  }

  /// Fetch customers with pending payment for Action Center
  static Future<PaginatedResult<ConsumerRecord>> fetchPaymentPendingRecords({
    int page = 1,
    int pageSize = 25,
    String? statusFilter,
    String? assignedStaffFilter,
    String? searchQuery,
    bool onlyOverdue = false,
  }) async {
    try {
      final from = (page - 1) * pageSize;
      final to = from + pageSize - 1;

      var query = _client
          .from('consumer_records')
          .select()
          .eq('deleted', false)
          .eq('is_merged', false)
          .not('customer_work_state', 'eq', 'ON_HOLD')
          .gt('pending_amount', 0);

      if (onlyOverdue) {
        final todayStr = DateTime.now().toIso8601String().split('T')[0];
        query = query.lt('payment_due_date', todayStr);
      }

      if (statusFilter != null && statusFilter.isNotEmpty && statusFilter != 'All') {
        query = query.eq('payment_status', statusFilter);
      }

      if (assignedStaffFilter != null && assignedStaffFilter.isNotEmpty && assignedStaffFilter != 'All') {
        query = query.eq('assigned_staff', assignedStaffFilter);
      }

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final term = '%${searchQuery.trim()}%';
        query = query.or('name.ilike.$term,consumer_no.ilike.$term,mobile.ilike.$term');
      }

      final response = await query
          .order('pending_amount', ascending: false)
          .range(from, to)
          .count(CountOption.exact);

      final List<dynamic> data = response.data;
      final int totalCount = response.count;
      final items = data.map((json) => ConsumerRecord.fromJson(json as Map<String, dynamic>)).toList();

      return PaginatedResult(
        items: items,
        totalCount: totalCount,
        page: page,
        pageSize: pageSize,
      );
    } catch (e) {
      return PaginatedResult(items: [], totalCount: 0, page: page, pageSize: pageSize);
    }
  }

  /// Fetch today's collection total (for Daily Workbook)
  static Future<double> fetchTodayCollection() async {
    try {
      final todayStr = DateTime.now().toIso8601String().split('T')[0];
      final response = await _client
          .from('customer_payment_transactions')
          .select('amount')
          .eq('payment_date', todayStr)
          .eq('status', 'Valid');

      final List<dynamic> data = response as List<dynamic>;
      double total = 0;
      for (final item in data) {
        final amt = item['amount'];
        if (amt is num) {
          total += amt.toDouble();
        }
      }
      return total;
    } catch (e) {
      return 0.0;
    }
  }
}

