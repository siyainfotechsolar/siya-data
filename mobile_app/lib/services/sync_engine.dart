import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_database.dart';
import 'connectivity_service.dart';
import 'offline_task_sync_service.dart';
import 'supabase_service.dart';
import '../models/consumer_record.dart';
import '../models/lead_record.dart';
import '../models/office_task.dart';

class SyncResult {
  final bool success;
  final int pushedCount;
  final int pulledCount;
  final int conflictCount;
  final String? errorMessage;

  const SyncResult({
    required this.success,
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.conflictCount = 0,
    this.errorMessage,
  });
}

/// Deterministic 2-Way Synchronization Engine
class SyncEngine {
  static SupabaseClient get _client => SupabaseService.client;
  static bool _isSyncing = false;
  static Timer? _periodicSyncTimer;

  static bool get isSyncing => _isSyncing;

  /// Initialize sync engine, reconnect hook, and periodic background sync
  static void initialize() {
    // Trigger sync immediately when network reconnects after being offline
    ConnectivityService.onReconnected = () {
      debugPrint('[SyncEngine] Automatic background sync triggered on network reconnection.');
      syncNow();
    };

    // Periodic background sync every 8 minutes while app is alive.
    // Ensures the local cache stays fresh even when no reconnection event fires
    // (e.g. admin makes changes from web panel while staff is already online).
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(const Duration(minutes: 8), (_) {
      if (ConnectivityService.isOnline && !_isSyncing) {
        debugPrint('[SyncEngine] Periodic background sync triggered (8-min interval).');
        syncNow();
      }
    });
    debugPrint('[SyncEngine] Initialized. Periodic sync active (every 8 min).');
  }

  /// Cancel timers — call when the app is fully disposed.
  static void dispose() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
  }

  /// Trigger full synchronization (Push pending local ops -> Pull remote deltas)
  static Future<SyncResult> syncNow() async {
    if (_isSyncing) {
      debugPrint('[SyncEngine] Sync already in progress, skipping duplicate call.');
      return const SyncResult(success: true);
    }

    final isConnected = await ConnectivityService.checkConnectivity();
    if (!isConnected) {
      debugPrint('[SyncEngine] Cannot sync: Device is currently offline.');
      return const SyncResult(
        success: false,
        errorMessage: 'Cannot synchronize while offline.',
      );
    }

    _isSyncing = true;
    ConnectivityService.setSyncing(true);

    int pushed = 0;
    int pulled = 0;
    int conflicts = 0;
    int failedOps = 0;
    String? error;

    try {
      // 1. PUSH PHASE: Process pending local mutations in deterministic FIFO order
      final pendingOps = await AppDatabase.getPendingOperations();
      for (final op in pendingOps) {
        try {
          await AppDatabase.updateOperationStatus(
            operationId: op.operationId,
            syncStatus: 'SYNCING',
          );

          final opResult = await _processOperation(op);
          if (opResult == 'SUCCESS') {
            await AppDatabase.deleteOperation(op.operationId);
            pushed++;
          } else if (opResult == 'CONFLICT') {
            await AppDatabase.updateOperationStatus(
              operationId: op.operationId,
              syncStatus: 'CONFLICT',
            );
            conflicts++;
          }
        } catch (e) {
          failedOps++;
          final newRetryCount = op.retryCount + 1;
          debugPrint('[SyncEngine] Error processing operation ${op.operationId} (attempt $newRetryCount): $e');

          if (newRetryCount >= 10) {
            // Dead-letter: operation has exceeded max retries. Mark ABANDONED
            // so it never blocks the sync queue again.
            await AppDatabase.updateOperationStatus(
              operationId: op.operationId,
              syncStatus: 'ABANDONED',
              retryCount: newRetryCount,
              errorMessage: 'Max retries exceeded. Last error: ${e.toString()}',
            );
            debugPrint('[SyncEngine] Operation ${op.operationId} ABANDONED after $newRetryCount attempts.');
          } else {
            await AppDatabase.updateOperationStatus(
              operationId: op.operationId,
              syncStatus: 'FAILED',
              retryCount: newRetryCount,
              errorMessage: e.toString(),
            );
          }
        }

      }

      // 1B. PUSH OFFLINE CUSTOMER TASKS (OfflineTaskSyncService JSON queue)
      try {
        final pendingCustomerTasks = await OfflineTaskSyncService.getPendingTasks();
        for (final ct in pendingCustomerTasks) {
          try {
            final ctPayload = ct.toMap();
            ctPayload['id'] = ct.id;
            final res = await _client
                .from('customer_tasks')
                .upsert(ctPayload)
                .select()
                .single();
            await OfflineTaskSyncService.dequeueTask(ct.id);
            await AppDatabase.upsertCustomerTask(
              ct.copyWith(id: res['id']?.toString() ?? ct.id, syncStatus: 'Synced'),
            );
            pushed++;
          } catch (e) {
            debugPrint('[SyncEngine] Failed pushing offline customer_task ${ct.id}: $e');
          }
        }
      } catch (e) {
        debugPrint('[SyncEngine] OfflineTaskSyncService sync failed: $e');
      }

      // 2. PUSH OFFLINE ACTIVITY LOGS
      await _syncPendingActivityLogs();

      // 3. PULL PHASE: Download remote delta changes scoped to staff permissions
      pulled = await _pullRemoteChanges();

      // 4. Update sync timestamps safely (with 5-second skew safety margin)
      final safeAnchorIso = DateTime.now()
          .toUtc()
          .subtract(const Duration(seconds: 5))
          .toIso8601String();
      await AppDatabase.setMetadata('last_successful_sync', safeAnchorIso);
      await AppDatabase.setMetadata('last_pull_timestamp', safeAnchorIso);

      final hasIssues = failedOps > 0 || conflicts > 0;
      if (hasIssues) {
        ConnectivityService.setSyncError();
      } else {
        ConnectivityService.setSyncing(false);
      }
      debugPrint(
        '[SyncEngine] Sync finished. Pushed: $pushed, Pulled: $pulled, Conflicts: $conflicts, Failed: $failedOps',
      );
      return SyncResult(
        success: !hasIssues,
        pushedCount: pushed,
        pulledCount: pulled,
        conflictCount: conflicts,
        errorMessage: hasIssues
            ? '$failedOps operation(s) failed, $conflicts conflict(s) detected.'
            : null,
      );
    } catch (e) {
      debugPrint('[SyncEngine] Fatal sync failure: $e');
      ConnectivityService.setSyncError();
      error = e.toString();
      return SyncResult(
        success: false,
        pushedCount: pushed,
        pulledCount: pulled,
        conflictCount: conflicts,
        errorMessage: error,
      );
    } finally {
      _isSyncing = false;
    }
  }

  /// Process individual offline operation idempotently
  static Future<String> _processOperation(OfflineOperation op) async {
    switch (op.entityType) {
      case 'consumer_record':
        return await _processConsumerRecordOp(op);
      case 'task':
        return await _processTaskOp(op);
      case 'payment':
        return await _processPaymentOp(op);
      case 'payment_verification':
        return await _processPaymentVerificationOp(op);
      case 'lead':
        return await _processLeadOp(op);
      case 'misc_action':
        return await _processMiscOp(op);
      case 'issue':
        return await _processIssueOp(op);
      case 'customer_followup':
        return await _processFollowupOp(op);
      case 'office_task':
        return await _processOfficeTaskOp(op);
      default:
        return 'SUCCESS';
    }
  }

  static Future<String> _processConsumerRecordOp(OfflineOperation op) async {
    final recordId = op.entityId;
    final payload = Map<String, dynamic>.from(op.payload);
    final forceOverwrite = payload.remove('_force_overwrite') == true;

    // Fetch current server state to detect conflicts (unless user chose Keep Local)
    if (!forceOverwrite) {
      final remoteRecord = await _client
          .from('consumer_records')
          .select()
          .eq('id', recordId)
          .maybeSingle();

      if (remoteRecord != null) {
        final remoteUpdatedAtStr = remoteRecord['updated_at']?.toString();
        final remoteUpdatedAt = remoteUpdatedAtStr != null ? DateTime.tryParse(remoteUpdatedAtStr) : null;

        // Conflict condition: server updated after operation was queued and data differs
        if (remoteUpdatedAt != null && remoteUpdatedAt.isAfter(op.createdAt)) {
          bool hasConflict = false;
          for (final key in payload.keys) {
            if (key == 'updated_at' || key == 'updated_by') continue;
            if (remoteRecord[key]?.toString() != payload[key]?.toString()) {
              hasConflict = true;
              break;
            }
          }

          if (hasConflict) {
            await AppDatabase.recordConflict(
              SyncConflict(
                conflictId: 'conf_${op.operationId}',
                operationId: op.operationId,
                entityType: 'consumer_record',
                entityId: recordId,
                localPayload: payload,
                serverPayload: remoteRecord,
                detectedAt: DateTime.now(),
              ),
            );
            return 'CONFLICT';
          }
        }
      }
    }

    // Apply idempotent update to Supabase
    final updatedResponse = await _client
        .from('consumer_records')
        .update(payload)
        .eq('id', recordId)
        .select()
        .single();

    // Reconcile local SQLite record
    final confirmed = ConsumerRecord.fromJson(updatedResponse);
    await AppDatabase.upsertConsumerRecord(confirmed, syncStatus: 'SYNCED');

    // Post audit log with client_operation_id for duplicate protection
    try {
      final user = SupabaseService.currentUser;
      await _client.from('audit_logs').insert({
        'record_id': recordId,
        'consumer_no': confirmed.consumerNo,
        'action': op.action,
        'changed_by': user?.id,
        'client_operation_id': op.operationId,
        'source': 'Mobile App (Offline-Sync)',
        'created_at': op.createdAt.toIso8601String(),
      });
    } catch (_) {}

    return 'SUCCESS';
  }

  static Future<String> _processTaskOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    String? localFilePath = payload['local_file_path']?.toString();
    String? remoteDocUrl = payload['document_url']?.toString();

    // If document is local and not yet uploaded, upload to Supabase Storage
    if (localFilePath != null && localFilePath.isNotEmpty && (remoteDocUrl == null || remoteDocUrl.isEmpty)) {
      final file = File(localFilePath);
      if (await file.exists()) {
        final fileName = '${DateTime.now().millisecondsSinceEpoch}_${file.uri.pathSegments.last}';
        final storagePath = 'tasks/$fileName';
        await _client.storage.from('customer-documents').upload(storagePath, file);
        remoteDocUrl = _client.storage.from('customer-documents').getPublicUrl(storagePath);
        payload['document_url'] = remoteDocUrl;
      }
    }

    payload['sync_status'] = 'Synced';
    payload['client_operation_id'] = op.operationId;

    try {
      await _client.from('customer_tasks').upsert(payload);
    } catch (_) {
      // Fallback to customer_issues if customer_tasks is not in schema cache
      await _client.from('customer_issues').upsert({
        'id': payload['id'],
        'customer_id': payload['customer_id'],
        'consumer_no': payload['consumer_no'] ?? '',
        'customer_name': payload['customer_name'] ?? '',
        'title': payload['title'] ?? 'Customer Document Update',
        'issue_type': 'Customer Document',
        'priority': payload['priority'] ?? 'Normal',
        'status': payload['status'] == 'Complete' ? 'Resolved' : 'Open',
        'description': '${payload['document_name']} (${payload['source']})',
        'attachment_url': remoteDocUrl,
      });
    }

    return 'SUCCESS';
  }

  static Future<String> _processPaymentOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    payload['client_tx_id'] = payload['client_tx_id'] ?? op.operationId;
    payload['idempotency_key'] = payload['idempotency_key'] ?? 'tx_${op.operationId}';

    // If payment has a local attachment and no remote url, upload to customer-documents bucket
    final localPath = payload['local_attachment_path'] as String?;
    String? attachmentUrl = payload['attachment_url'] as String?;
    if (localPath != null && localPath.isNotEmpty && (attachmentUrl == null || attachmentUrl.isEmpty)) {
      final file = File(localPath);
      if (await file.exists()) {
        try {
          final fileName = 'proof_${DateTime.now().millisecondsSinceEpoch}_${file.uri.pathSegments.last}';
          final storagePath = 'payments/$fileName';
          await _client.storage.from('customer-documents').upload(storagePath, file);
          attachmentUrl = _client.storage.from('customer-documents').getPublicUrl(storagePath);
          payload['attachment_url'] = attachmentUrl;
        } catch (_) {}
      }
    }

    payload['sync_status'] = 'Synced';

    await _client.from('customer_payment_transactions').upsert(
      payload,
      onConflict: 'client_tx_id',
    );

    return 'SUCCESS';
  }

  static Future<String> _processPaymentVerificationOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    final paymentId = payload['payment_id']?.toString() ?? op.entityId;

    await _client.from('customer_payment_transactions').update({
      'verification_status': payload['verification_status'],
      'verification_remarks': payload['verification_remarks'],
      'verified_by': payload['verified_by'],
      'verified_by_name': payload['verified_by_name'],
      'verified_at': payload['verified_at'] ?? DateTime.now().toUtc().toIso8601String(),
    }).or('id.eq.$paymentId,client_tx_id.eq.$paymentId');

    return 'SUCCESS';
  }

  static Future<String> _processLeadOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    await _client.from('leads').upsert(payload);
    return 'SUCCESS';
  }

  static Future<String> _processMiscOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    if (op.action == 'CREATE_MISC') {
      await _client.from('customer_misc_actions').upsert(payload);
    } else {
      await _client.from('customer_misc_actions').update(payload).eq('id', op.entityId);
    }
    return 'SUCCESS';
  }

  static Future<String> _processIssueOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    if (op.action == 'CREATE_ISSUE') {
      await _client.from('customer_issues').upsert(payload);
    } else {
      await _client.from('customer_issues').update(payload).eq('id', op.entityId);
    }
    return 'SUCCESS';
  }

  static Future<String> _processFollowupOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    if (op.action == 'MARK_FOLLOWUP') {
      await _client.from('customer_followups').insert(payload);
    } else if (op.action == 'COMPLETE_FOLLOWUP') {
      await _client
          .from('customer_followups')
          .update(payload)
          .eq('record_id', op.entityId)
          .eq('status', 'PENDING');
    }
    return 'SUCCESS';
  }

  static Future<String> _processOfficeTaskOp(OfflineOperation op) async {
    final payload = Map<String, dynamic>.from(op.payload);
    if (op.action == 'CREATE_TASK') {
      final taskData = Map<String, dynamic>.from(
        payload['task_data'] is Map ? payload['task_data'] as Map : payload,
      );
      final res = await _client.from('tasks').insert(taskData).select().single();
      final createdTask = OfficeTask.fromMap(res);
      await AppDatabase.deleteCachedOfficeTask(op.entityId);
      await AppDatabase.upsertOfficeTask(createdTask);

      try {
        final staffId = taskData['assigned_to_id']?.toString();
        final staffName = taskData['assigned_to_name']?.toString() ?? 'Staff';
        await _client.from('task_assignments').insert({
          'task_id': createdTask.id,
          'staff_id': staffId,
          'staff_name': staffName,
          'assigned_by': taskData['created_by'],
          'assigned_by_name': taskData['created_by_name'],
          'status': 'Assigned',
          'remarks': 'Offline task synced and assigned to $staffName',
        });
      } catch (_) {}
      return 'SUCCESS';
    }
    final taskId = payload['task_id']?.toString() ?? op.entityId;
    final status = payload['status']?.toString() ?? 'Pending';
    final staffId = payload['staff_id']?.toString();
    final staffName = payload['staff_name']?.toString() ?? 'Staff';
    final remarks = payload['remarks']?.toString();
    final completionNote = payload['completion_note']?.toString();
    final holdReason = payload['hold_reason']?.toString();
    final attachmentUrl = payload['attachment_url']?.toString();
    final completedAt = payload['completed_at']?.toString();
    final completedBy = payload['completed_by']?.toString();
    final completedByName = payload['completed_by_name']?.toString();
    final startedAt = payload['started_at']?.toString();
    final updatedAt = payload['updated_at']?.toString() ?? DateTime.now().toUtc().toIso8601String();

    final updates = <String, dynamic>{
      'status': status,
      'updated_at': updatedAt,
    };
    if (startedAt != null) updates['started_at'] = startedAt;
    if (completedAt != null) updates['completed_at'] = completedAt;
    if (completedBy != null) updates['completed_by'] = completedBy;
    if (completedByName != null) updates['completed_by_name'] = completedByName;
    if (completionNote != null) updates['completion_note'] = completionNote;
    if (holdReason != null) updates['hold_reason'] = holdReason;
    if (attachmentUrl != null) updates['attachment_url'] = attachmentUrl;

    await _client.from('tasks').update(updates).eq('id', taskId);

    try {
      await _client.from('task_assignments').insert({
        'task_id': taskId,
        'staff_id': staffId,
        'staff_name': staffName,
        'status': status,
        'started_at': startedAt,
        'completed_at': completedAt,
        'remarks': remarks ?? completionNote ?? holdReason ?? 'Status changed to $status',
      });
    } catch (_) {}

    return 'SUCCESS';
  }

  static Future<void> _syncPendingActivityLogs() async {
    final pendingLogs = await AppDatabase.getPendingActivityLogs();
    for (final log in pendingLogs) {
      try {
        await _client.from('activity_logs').insert(log.toJson());
        await AppDatabase.markActivityLogSynced(log.id);
      } catch (_) {}
    }
  }

  /// Pull delta changes from server since last sync
  static Future<int> _pullRemoteChanges() async {
    final lastSyncStr = await AppDatabase.getMetadata('last_pull_timestamp');
    final user = SupabaseService.currentUser;

    dynamic query = _client
        .from('consumer_records')
        .select()
        .eq('deleted', false)
        .eq('is_merged', false);

    if (lastSyncStr != null && lastSyncStr.isNotEmpty) {
      query = query.gt('updated_at', lastSyncStr);
    } else {
      // First sync: pull latest active records
      query = query.order('updated_at', ascending: false).limit(500);
    }

    // Pull all active company customer records so all staff & admin see the exact same database
    final List<dynamic> recordsData = await query;
    final List<ConsumerRecord> records = recordsData
        .map((json) => ConsumerRecord.fromJson(json as Map<String, dynamic>))
        .toList();

    if (records.isNotEmpty) {
      await AppDatabase.batchUpsertConsumerRecords(records, syncStatus: 'SYNCED');
    }

    // Evict records that were soft-deleted or merged on server since last sync
    if (lastSyncStr != null && lastSyncStr.isNotEmpty) {
      try {
        final deletedData = await _client
            .from('consumer_records')
            .select('id')
            .or('deleted.eq.true,is_merged.eq.true')
            .gt('updated_at', lastSyncStr);
        final delIds = (deletedData as List)
            .map((e) => (e as Map)['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
        await AppDatabase.deleteCachedConsumerRecordsByIds(delIds);
      } catch (_) {}
    }

    // Also pull latest leads & evict deleted leads
    try {
      dynamic leadQuery = _client.from('leads').select().eq('deleted', false);
      if (lastSyncStr != null && lastSyncStr.isNotEmpty) {
        leadQuery = leadQuery.gt('updated_at', lastSyncStr);
      } else {
        leadQuery = leadQuery.order('updated_at', ascending: false).limit(200);
      }
      final List<dynamic> leadsData = await leadQuery;
      for (final l in leadsData) {
        final lead = LeadRecord.fromJson(l as Map<String, dynamic>);
        await AppDatabase.upsertLead(lead, syncStatus: 'SYNCED');
      }
      if (lastSyncStr != null && lastSyncStr.isNotEmpty) {
        final delLeads = await _client
            .from('leads')
            .select('id')
            .eq('deleted', true)
            .gt('updated_at', lastSyncStr);
        final delLeadIds = (delLeads as List)
            .map((e) => (e as Map)['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
        await AppDatabase.deleteCachedLeadsByIds(delLeadIds);
      }
    } catch (_) {}

    return records.length;
  }

  /// Retry failed operations specifically
  static Future<SyncResult> retryFailed() async {
    final db = await AppDatabase.database;
    await db.update(
      'offline_operations_queue',
      {'sync_status': 'PENDING'},
      where: "sync_status = 'FAILED'",
    );
    return await syncNow();
  }
}
