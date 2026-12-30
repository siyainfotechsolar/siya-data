import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/office_task.dart';
import 'supabase_service.dart';
import 'app_database.dart';
import 'connectivity_service.dart';

class MobileOfficeTaskService {
  static SupabaseClient get _client => SupabaseService.client;

  /// Upload an attachment for an office task
  static Future<String?> uploadTaskFile(File file) async {
    try {
      final fileName = 'office_task_${DateTime.now().millisecondsSinceEpoch}_${file.uri.pathSegments.last}';
      final path = 'office_tasks/$fileName';
      await _client.storage.from('customer-documents').upload(path, file);
      return _client.storage.from('customer-documents').getPublicUrl(path);
    } catch (e) {
      debugPrint('Error uploading task file: $e');
      return null;
    }
  }

  /// Fetch active office staff members specifically eligible for task assignment
  static Future<List<Map<String, String>>> fetchActiveOfficeStaff() async {
    try {
      final res = await _client
          .from('profiles')
          .select('id, full_name, email, role, status, is_active')
          .eq('status', 'Active')
          .order('role', ascending: false)
          .order('full_name', ascending: true);

      final List<Map<String, String>> staffList = [];
      for (final row in res) {
        final isActive = row['is_active'] as bool? ?? true;
        if (!isActive) continue;

        final role = (row['role'] as String? ?? 'staff').toLowerCase();
        if (role != 'office_staff' && role != 'staff' && role != 'admin') continue;

        final fullName = (row['full_name'] as String?)?.trim();
        final email = (row['email'] as String?)?.trim() ?? '';
        final displayName = (fullName != null && fullName.isNotEmpty)
            ? fullName
            : (email.isNotEmpty ? email.split('@').first : 'Staff');

        staffList.add({
          'id': row['id']?.toString() ?? '',
          'name': displayName,
          'email': email,
          'role': role,
        });
      }
      return staffList;
    } catch (e, stack) {
      debugPrint('Error fetching active office staff: $e\n$stack');
      return [];
    }
  }

  /// Synchronize pending module work into Central Task Manager
  static Future<Map<String, dynamic>> syncCentralTasks() async {
    if (!ConnectivityService.isOnline) return {};
    try {
      final res = await _client.rpc('sync_central_tasks');
      if (res is Map) return Map<String, dynamic>.from(res);
      return {};
    } catch (e, stack) {
      debugPrint('Error syncing central tasks: $e\n$stack');
      return {};
    }
  }

  /// Fetch full role-aware Central Task summary (offline fallback computes from SQLite)
  static Future<CentralTaskDashboardSummary> fetchDashboardSummary({
    String? staffId,
  }) async {
    if (ConnectivityService.isOnline) {
      try {
        final res = await _client.rpc(
          'get_central_task_dashboard_summary',
          params: {if (staffId != null && staffId.isNotEmpty) 'p_staff_id': staffId},
        );
        if (res is Map) {
          return CentralTaskDashboardSummary.fromMap(
            Map<String, dynamic>.from(res),
          );
        }
      } catch (e, stack) {
        debugPrint('Central summary RPC failed, computing locally: $e\n$stack');
      }
    }
    final cached = await AppDatabase.getCachedOfficeTasks(staffId: staffId);
    return CentralTaskDashboardSummary.fromTasks(cached);
  }

  /// Create a new Office Task (online with offline cache)
  static Future<OfficeTask> createTask({
    String? customerId,
    required String customerName,
    required String consumerNo,
    String? village,
    String? customerMobile,
    required String title,
    required String taskType,
    String? sourceModule,
    String? description,
    String priority = OfficeTaskPriority.normal,
    DateTime? dueDate,
    String? assignedToId,
    required String assignedToName,
    String? attachmentUrl,
  }) async {
    final currentUser = SupabaseService.currentUser;
    final createdByName = currentUser?.email?.split('@').first ?? 'Staff';
    final now = DateTime.now();
    final effectiveModule = (sourceModule != null && sourceModule.trim().isNotEmpty)
        ? sourceModule.trim()
        : CentralTaskModule.inferFromTaskType(taskType);

    final taskData = {
      'customer_id': customerId,
      'customer_name': customerName.trim(),
      'consumer_no': consumerNo.trim(),
      'village': village?.trim(),
      if (customerMobile != null && customerMobile.trim().isNotEmpty)
        'customer_mobile': customerMobile.trim(),
      'title': title.trim(),
      'task_type': taskType,
      'source_module': effectiveModule,
      'source_table': 'manual',
      'is_auto_synced': false,
      'description': description?.trim(),
      'priority': priority,
      'status': OfficeTaskStatus.pending,
      'due_date': dueDate?.toIso8601String().split('T').first,
      'assigned_to_id': assignedToId,
      'assigned_to_name': assignedToName.trim(),
      'created_by': currentUser?.id,
      'created_by_name': createdByName,
      if (attachmentUrl != null && attachmentUrl.isNotEmpty)
        'attachment_url': attachmentUrl,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };

    if (ConnectivityService.isOnline) {
      try {
        final response = await _client
            .from('tasks')
            .insert(taskData)
            .select()
            .single();

        final createdTask = OfficeTask.fromMap(response);

        // Cache locally for offline availability
        await AppDatabase.upsertOfficeTask(createdTask);

        // Initial assignment record
        await _client.from('task_assignments').insert({
          'task_id': createdTask.id,
          'staff_id': assignedToId,
          'staff_name': assignedToName.trim(),
          'assigned_by': currentUser?.id,
          'assigned_by_name': createdByName,
          'status': 'Assigned',
          'remarks': 'Task created and assigned to ${assignedToName.trim()}',
        });

        return createdTask;
      } catch (e) {
        debugPrint('Failed to create task online, saving locally: $e');
      }
    }

    // Offline creation fallback: store locally AND enqueue for SyncEngine upload
    final localId = 'task_local_${now.millisecondsSinceEpoch}';
    final offlineTask = OfficeTask.fromMap({
      ...taskData,
      'id': localId,
    });
    await AppDatabase.upsertOfficeTask(offlineTask);
    await AppDatabase.enqueueOperation(
      OfflineOperation(
        operationId: 'op_$localId',
        entityType: 'office_task',
        entityId: localId,
        action: 'CREATE_TASK',
        payload: {'task_data': taskData},
        userId: currentUser?.id,
        createdAt: now.toUtc(),
      ),
    );
    return offlineTask;
  }

  /// Fetch tasks assigned to the current logged-in office staff member
  static Future<List<OfficeTask>> fetchMyTasks() async {
    final user = SupabaseService.currentUser;
    final email = user?.email?.toLowerCase();
    String? staffName;

    // Try finding user's profile display name
    try {
      if (user != null) {
        final profile = await _client
            .from('profiles')
            .select('full_name')
            .eq('id', user.id)
            .maybeSingle();
        staffName = profile?['full_name'] as String?;
      }
    } catch (_) {}

    final effectiveName = (staffName != null && staffName.trim().isNotEmpty)
        ? staffName.trim()
        : (email?.split('@').first ?? 'Staff');

    return await fetchTasks(staffName: effectiveName, staffId: user?.id);
  }

  /// Fetch all tasks with optional filters (Supabase with SQLite caching)
  static Future<List<OfficeTask>> fetchTasks({
    String? staffName,
    String? staffId,
    String? sourceModule,
    String? status,
    String? taskType,
    String? searchQuery,
    int limit = 500,
  }) async {
    if (ConnectivityService.isOnline) {
      try {
        dynamic query = _client.from('tasks').select();

        if (sourceModule != null && sourceModule != 'ALL' && sourceModule.isNotEmpty) {
          query = query.eq('source_module', sourceModule);
        }

        if (status != null && status != 'ALL' && status.isNotEmpty) {
          if (OfficeTaskStatus.isHoldStatus(status)) {
            query = query.inFilter('status', ['Hold', 'On Hold']);
          } else if (status == OfficeTaskStatus.overdue) {
            final todayStr = DateTime.now().toIso8601String().split('T').first;
            query = query.neq('status', OfficeTaskStatus.completed).lt('due_date', todayStr);
          } else {
            query = query.eq('status', status);
          }
        }
        if (taskType != null && taskType != 'ALL' && taskType.isNotEmpty) {
          query = query.eq('task_type', taskType);
        }
        if (staffId != null && staffId.isNotEmpty && staffName != null && staffName != 'ALL' && staffName.isNotEmpty) {
          query = query.or('assigned_to_id.eq.$staffId,assigned_to_name.ilike.$staffName');
        } else if (staffName != null && staffName != 'ALL' && staffName.isNotEmpty) {
          query = query.ilike('assigned_to_name', staffName);
        }

        final res = await query
            .order('is_auto_synced', ascending: true)
            .order('updated_at', ascending: false)
            .limit(limit);
        final list = (res as List).map((m) => OfficeTask.fromMap(m)).toList();

        // Update local SQLite cache
        await AppDatabase.upsertOfficeTasks(list);

        return _filterTasksLocally(list, searchQuery);
      } catch (e) {
        debugPrint('Failed to fetch tasks online, using SQLite cache: $e');
      }
    }

    // Offline: load from SQLite cache
    final cached = await AppDatabase.getCachedOfficeTasks(
      staffName: staffName,
      staffId: staffId,
      status: status,
    );
    return _filterTasksLocally(cached, searchQuery, sourceModule: sourceModule);
  }

  static List<OfficeTask> _filterTasksLocally(
    List<OfficeTask> list,
    String? query, {
    String? sourceModule,
  }) {
    var result = list;
    if (sourceModule != null && sourceModule != 'ALL' && sourceModule.isNotEmpty) {
      result = result.where((t) => t.sourceModule == sourceModule).toList();
    }
    if (query == null || query.trim().isEmpty) return result;
    final q = query.toLowerCase().trim();
    return result.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.customerName.toLowerCase().contains(q) ||
          t.consumerNo.toLowerCase().contains(q) ||
          (t.village?.toLowerCase().contains(q) ?? false) ||
          t.sourceModule.toLowerCase().contains(q) ||
          t.assignedToName.toLowerCase().contains(q);
    }).toList();
  }

  /// Fetch all tasks for a specific customer or consumer number (online + SQLite fallback)
  static Future<List<OfficeTask>> fetchCustomerTasks({
    String? customerId,
    String? consumerNo,
  }) async {
    final cId = customerId?.trim();
    final cNo = consumerNo?.trim();

    if (ConnectivityService.isOnline) {
      try {
        var query = _client.from('tasks').select();
        if (cId != null && cId.isNotEmpty && cNo != null && cNo.isNotEmpty) {
          query = query.or('customer_id.eq.$cId,consumer_no.eq.$cNo');
        } else if (cId != null && cId.isNotEmpty) {
          query = query.eq('customer_id', cId);
        } else if (cNo != null && cNo.isNotEmpty) {
          query = query.eq('consumer_no', cNo);
        }
        final res = await query.order('created_at', ascending: false);
        final list = (res as List).map((m) => OfficeTask.fromMap(m)).toList();
        await AppDatabase.upsertOfficeTasks(list);
        return list;
      } catch (e) {
        debugPrint('Failed to fetch customer tasks online: $e');
      }
    }

    // Offline fallback from SQLite cache
    final cached = await AppDatabase.getCachedOfficeTasks();
    return cached.where((t) {
      if (cId != null && cId.isNotEmpty && t.customerId == cId) return true;
      if (cNo != null && cNo.isNotEmpty && t.consumerNo.trim() == cNo) return true;
      return false;
    }).toList();
  }

  /// Update task status (Start, Hold, Complete, Add Note)
  static Future<OfficeTask> updateTaskStatus({
    required OfficeTask task,
    required String newStatus,
    String? remarks,
    String? completionNote,
    String? holdReason,
    String? attachmentUrl,
    required String staffName,
    String? staffId,
  }) async {
    final now = DateTime.now();
    final effectiveStaffId = staffId ?? SupabaseService.currentUser?.id;

    final updatedTask = task.copyWith(
      status: newStatus,
      startedAt: (newStatus == OfficeTaskStatus.inProgress && task.startedAt == null)
          ? now
          : task.startedAt,
      completedAt: newStatus == OfficeTaskStatus.completed ? now : task.completedAt,
      completedBy: newStatus == OfficeTaskStatus.completed ? effectiveStaffId : task.completedBy,
      completedByName: newStatus == OfficeTaskStatus.completed ? staffName : task.completedByName,
      completionNote: completionNote ?? task.completionNote,
      holdReason: holdReason ?? task.holdReason,
      attachmentUrl: attachmentUrl ?? task.attachmentUrl,
      assignedToId: task.isUnassigned ? (effectiveStaffId ?? task.assignedToId) : task.assignedToId,
      assignedToName: task.isUnassigned ? staffName : task.assignedToName,
    );

    // Save locally immediately for offline persistence
    await AppDatabase.upsertOfficeTask(updatedTask);

    bool serverUpdated = false;
    // Update server if online
    if (ConnectivityService.isOnline) {
      try {
        final updates = <String, dynamic>{
          'status': newStatus,
          'updated_at': now.toIso8601String(),
        };

        if (newStatus == OfficeTaskStatus.inProgress && task.startedAt == null) {
          updates['started_at'] = now.toIso8601String();
        } else if (newStatus == OfficeTaskStatus.completed) {
          updates['completed_at'] = now.toIso8601String();
          if (effectiveStaffId != null) updates['completed_by'] = effectiveStaffId;
          updates['completed_by_name'] = staffName;
          if (completionNote != null) updates['completion_note'] = completionNote;
          if (attachmentUrl != null) updates['attachment_url'] = attachmentUrl;
        } else if (OfficeTaskStatus.isHoldStatus(newStatus)) {
          if (holdReason != null) updates['hold_reason'] = holdReason;
        }
        if (task.isUnassigned && (effectiveStaffId != null || SupabaseService.currentUser?.id != null)) {
          updates['assigned_to_id'] = effectiveStaffId ?? SupabaseService.currentUser?.id;
          updates['assigned_to_name'] = staffName;
        }

        await _client.from('tasks').update(updates).eq('id', task.id);

        // Record assignment/work log entry
        await _client.from('task_assignments').insert({
          'task_id': task.id,
          'staff_id': effectiveStaffId ?? task.assignedToId,
          'staff_name': staffName,
          'status': newStatus,
          'started_at': newStatus == OfficeTaskStatus.inProgress ? now.toIso8601String() : null,
          'completed_at': newStatus == OfficeTaskStatus.completed ? now.toIso8601String() : null,
          'remarks': remarks ?? completionNote ?? holdReason ?? 'Status changed to $newStatus',
        });
        serverUpdated = true;
      } catch (e) {
        debugPrint('Failed to update task on server, queueing offline: $e');
      }
    }

    if (!serverUpdated) {
      // Enqueue offline operation for SyncEngine
      final op = OfflineOperation(
        operationId: 'op_task_${now.millisecondsSinceEpoch}_${task.id}',
        entityType: 'office_task',
        action: 'UPDATE_STATUS',
        entityId: task.id,
        payload: {
          'task_id': task.id,
          'status': newStatus,
          'staff_id': effectiveStaffId ?? task.assignedToId,
          'staff_name': staffName,
          'remarks': remarks ?? completionNote ?? holdReason ?? 'Status changed to $newStatus',
          'completion_note': completionNote,
          'hold_reason': holdReason,
          'attachment_url': attachmentUrl,
          'completed_at': newStatus == OfficeTaskStatus.completed ? now.toIso8601String() : null,
          'completed_by': newStatus == OfficeTaskStatus.completed ? effectiveStaffId : null,
          'completed_by_name': newStatus == OfficeTaskStatus.completed ? staffName : null,
          'started_at': (newStatus == OfficeTaskStatus.inProgress && task.startedAt == null) ? now.toIso8601String() : null,
          'updated_at': now.toIso8601String(),
        },
        createdAt: now,
      );
      await AppDatabase.enqueueOperation(op);
    }

    return updatedTask;
  }

  /// Admin: Assign or reassign a task to another active Office Staff member
  static Future<OfficeTask> reassignTask({
    required OfficeTask task,
    required String newStaffId,
    required String newStaffName,
    String? reason,
  }) async {
    final currentUser = SupabaseService.currentUser;
    final assignedByName = currentUser?.email?.split('@').first ?? 'Admin';
    final now = DateTime.now();

    final res = await _client
        .from('tasks')
        .update({
          'assigned_to_id': newStaffId.trim().isEmpty ? null : newStaffId.trim(),
          'assigned_to_name': newStaffName.trim(),
          'updated_at': now.toIso8601String(),
        })
        .eq('id', task.id)
        .select()
        .single();

    final updated = OfficeTask.fromMap(res);
    await AppDatabase.upsertOfficeTask(updated);

    await _client.from('task_assignments').insert({
      'task_id': task.id,
      'staff_id': newStaffId.trim().isEmpty ? null : newStaffId.trim(),
      'staff_name': newStaffName.trim(),
      'assigned_by': currentUser?.id,
      'assigned_by_name': assignedByName,
      'status': 'Reassigned',
      'remarks': reason?.trim().isNotEmpty == true
          ? reason!.trim()
          : 'Assigned/Reassigned from ${task.assignedToName} to ${newStaffName.trim()}',
    });

    return updated;
  }

  /// Atomically claim and start a task using DB row lock (`FOR UPDATE`)
  static Future<OfficeTask> claimAndStartTask(
    OfficeTask task, {
    String? remarks,
  }) async {
    final res = await _client.rpc(
      'claim_and_start_central_task',
      params: {
        'p_task_id': task.id,
        if (remarks != null && remarks.trim().isNotEmpty) 'p_remarks': remarks.trim(),
      },
    );
    final updated = OfficeTask.fromMap(Map<String, dynamic>.from(res as Map));
    await AppDatabase.upsertOfficeTask(updated);
    return updated;
  }

  /// Fetch work history logs for a task
  static Future<List<TaskAssignment>> fetchTaskHistory(String taskId) async {
    if (!ConnectivityService.isOnline) return [];
    try {
      final res = await _client
          .from('task_assignments')
          .select()
          .eq('task_id', taskId)
          .order('created_at', ascending: false)
          .limit(30);
      return (res as List).map((m) => TaskAssignment.fromMap(m)).toList();
    } catch (e) {
      debugPrint('Error fetching task history: $e');
      return [];
    }
  }
}
