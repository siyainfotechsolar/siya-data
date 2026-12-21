import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/office_task.dart';
import 'supabase_service.dart';

class OfficeTaskService {
  static SupabaseClient get _client => SupabaseService.client;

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
        // Allow office_staff, staff, and admin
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

  /// Upload a file attachment for an office task to Supabase storage
  static Future<String> uploadTaskAttachment({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final cleanName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final storagePath = 'office_tasks/${DateTime.now().millisecondsSinceEpoch}_$cleanName';
    await _client.storage.from('customer-documents').uploadBinary(
      storagePath,
      bytes,
    );
    return _client.storage.from('customer-documents').getPublicUrl(storagePath);
  }

  /// Synchronize pending work from all SIYA ONE modules into `public.tasks`
  static Future<Map<String, dynamic>> syncCentralTasks() async {
    try {
      final res = await _client.rpc('sync_central_tasks');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {};
    } catch (e, stack) {
      debugPrint('Error syncing central tasks: $e\n$stack');
      return {};
    }
  }

  /// Trigger idempotent daily due-date / overdue notifications
  static Future<int> notifyDueAndOverdueTasks() async {
    try {
      final res = await _client.rpc('notify_due_and_overdue_tasks');
      return (res as num?)?.toInt() ?? 0;
    } catch (e, stack) {
      debugPrint('Error sending due/overdue alerts: $e\n$stack');
      return 0;
    }
  }

  /// Fetch full aggregated KPI, Module-wise, and Staff-wise summary (uncapped)
  static Future<CentralTaskDashboardSummary> fetchDashboardSummary({
    String? staffId,
  }) async {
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
      debugPrint('Error fetching central task summary RPC: $e\n$stack');
    }
    final all = await fetchTasks(limit: 1000);
    return CentralTaskDashboardSummary.fromTasks(all);
  }

  /// Create a new Office Task and assign to an Office Staff member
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
    try {
      final currentUser = SupabaseService.currentUser;
      final createdByName = currentUser?.email?.split('@').first ?? 'Admin';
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
        'assigned_to_id':
            (assignedToId != null && assignedToId.trim().isNotEmpty) ? assignedToId : null,
        'assigned_to_name': assignedToName.trim(),
        'created_by': currentUser?.id,
        'created_by_name': createdByName,
        if (attachmentUrl != null && attachmentUrl.isNotEmpty)
          'attachment_url': attachmentUrl,
      };

      final response = await _client
          .from('tasks')
          .insert(taskData)
          .select()
          .single();

      final createdTask = OfficeTask.fromMap(response);

      // Create initial assignment record for audit history
      await _client.from('task_assignments').insert({
        'task_id': createdTask.id,
        'staff_id': assignedToId,
        'staff_name': assignedToName.trim(),
        'assigned_by': currentUser?.id,
        'assigned_by_name': createdByName,
        'status': 'Assigned',
        'remarks': 'Initial task assignment by $createdByName',
      });

      return createdTask;
    } catch (e, stack) {
      debugPrint('Error creating office task: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch tasks with filters
  static Future<List<OfficeTask>> fetchTasks({
    String? staffName,
    String? staffId,
    String? sourceModule,
    String? status,
    bool excludeCompleted = false,
    String? taskType,
    String? searchQuery,
    String? village,
    DateTime? date,
    int limit = 500,
  }) async {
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
      } else if (excludeCompleted) {
        query = query.neq('status', OfficeTaskStatus.completed);
      }
      if (taskType != null && taskType != 'ALL' && taskType.isNotEmpty) {
        query = query.eq('task_type', taskType);
      }
      if (staffId != null && staffId.isNotEmpty && staffName != null && staffName != 'ALL' && staffName.isNotEmpty) {
        query = query.or('assigned_to_id.eq.$staffId,assigned_to_name.ilike.$staffName');
      } else if (staffName != null && staffName != 'ALL' && staffName.isNotEmpty) {
        query = query.ilike('assigned_to_name', staffName);
      }
      if (village != null && village != 'ALL' && village.isNotEmpty) {
        query = query.eq('village', village);
      }
      if (date != null) {
        final dateStr = date.toIso8601String().split('T').first;
        query = query.eq('due_date', dateStr);
      }

      final res = await query
          .order('is_auto_synced', ascending: true)
          .order('updated_at', ascending: false)
          .limit(limit);
      var list = (res as List).map((m) => OfficeTask.fromMap(m)).toList();

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final q = searchQuery.toLowerCase().trim();
        list = list.where((t) {
          return t.title.toLowerCase().contains(q) ||
              t.customerName.toLowerCase().contains(q) ||
              t.consumerNo.toLowerCase().contains(q) ||
              (t.customerMobile?.toLowerCase().contains(q) ?? false) ||
              (t.village?.toLowerCase().contains(q) ?? false) ||
              t.sourceModule.toLowerCase().contains(q) ||
              t.assignedToName.toLowerCase().contains(q);
        }).toList();
      }

      return list;
    } catch (e, stack) {
      debugPrint('Error fetching office tasks: $e\n$stack');
      return [];
    }
  }

  /// Update task status (Start, Hold, Complete, Add Note) and log work entry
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
    try {
      final now = DateTime.now();
      final updates = <String, dynamic>{
        'status': newStatus,
        'updated_at': now.toIso8601String(),
      };

      if (newStatus == OfficeTaskStatus.inProgress && task.startedAt == null) {
        updates['started_at'] = now.toIso8601String();
      } else if (newStatus == OfficeTaskStatus.completed) {
        updates['completed_at'] = now.toIso8601String();
        updates['completed_by'] = SupabaseService.currentUser?.id;
        updates['completed_by_name'] = staffName;
        if (completionNote != null) updates['completion_note'] = completionNote;
        if (attachmentUrl != null) updates['attachment_url'] = attachmentUrl;
      } else if (OfficeTaskStatus.isHoldStatus(newStatus)) {
        if (holdReason != null) updates['hold_reason'] = holdReason;
      }
      if (task.isUnassigned && (staffId != null || SupabaseService.currentUser?.id != null)) {
        updates['assigned_to_id'] = staffId ?? SupabaseService.currentUser?.id;
        updates['assigned_to_name'] = staffName;
      }

      final res = await _client
          .from('tasks')
          .update(updates)
          .eq('id', task.id)
          .select()
          .single();

      final updatedTask = OfficeTask.fromMap(res);

      // Record work log entry
      await _client.from('task_assignments').insert({
        'task_id': task.id,
        'staff_id': staffId ?? task.assignedToId,
        'staff_name': staffName,
        'status': newStatus,
        'started_at': newStatus == OfficeTaskStatus.inProgress ? now.toIso8601String() : null,
        'completed_at': newStatus == OfficeTaskStatus.completed ? now.toIso8601String() : null,
        'remarks': remarks ?? completionNote ?? holdReason ?? 'Status changed to $newStatus',
      });

      return updatedTask;
    } catch (e, stack) {
      debugPrint('Error updating task status: $e\n$stack');
      rethrow;
    }
  }

  /// Atomically claim and start a task (`FOR UPDATE` row lock prevents double-claim)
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
    return OfficeTask.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// Reassign task from one office staff member to another with complete audit logging
  static Future<OfficeTask> reassignTask({
    required OfficeTask task,
    required String newStaffId,
    required String newStaffName,
    String? reason,
  }) async {
    try {
      final currentUser = SupabaseService.currentUser;
      final assignedByName = currentUser?.email?.split('@').first ?? 'Admin';
      final now = DateTime.now();

      final res = await _client
          .from('tasks')
          .update({
            'assigned_to_id': newStaffId,
            'assigned_to_name': newStaffName.trim(),
            'updated_at': now.toIso8601String(),
          })
          .eq('id', task.id)
          .select()
          .single();

      final reassignedTask = OfficeTask.fromMap(res);

      // Insert reassignment log in task_assignments
      await _client.from('task_assignments').insert({
        'task_id': task.id,
        'staff_id': newStaffId,
        'staff_name': newStaffName.trim(),
        'assigned_by': currentUser?.id,
        'assigned_by_name': assignedByName,
        'status': 'Reassigned',
        'remarks': 'Reassigned from ${task.assignedToName} to $newStaffName. Reason: ${reason ?? "Staff reassignment"}',
      });

      return reassignedTask;
    } catch (e, stack) {
      debugPrint('Error reassigning task: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch work log history for audit ("Who worked on which customer/task?")
  static Future<List<TaskAssignment>> fetchWorkLog({String? taskId}) async {
    try {
      var query = _client.from('task_assignments').select();
      if (taskId != null && taskId.isNotEmpty) {
        query = query.eq('task_id', taskId);
      }
      final res = await query.order('created_at', ascending: false).limit(100);
      return (res as List).map((m) => TaskAssignment.fromMap(m)).toList();
    } catch (e, stack) {
      debugPrint('Error fetching work log: $e\n$stack');
      return [];
    }
  }
}
