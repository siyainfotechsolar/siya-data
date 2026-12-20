import 'package:flutter/material.dart';

/// Canonical 10 modules aggregated by the SIYA ONE Central Task Manager.
class CentralTaskModule {
  static const String pmSuryaGharRegistrationPending =
      'PM Surya Ghar Registration Pending';
  static const String customerDocumentsPending = 'Customer Documents Pending';
  static const String loanApplicationPending = 'Loan Application Pending';
  static const String msedclApplicationPending = 'MSEDCL Application Pending';
  static const String netMeterWorkPending = 'Net Meter Work Pending';
  static const String customerFollowUp = 'Customer Follow-up';
  static const String paymentPending = 'Payment Pending';
  static const String materialPending = 'Material Pending';
  static const String installationPending = 'Installation-related Pending Work';
  static const String otherOfficeTasks = 'Other Office Tasks';

  static const List<String> all = [
    pmSuryaGharRegistrationPending,
    customerDocumentsPending,
    loanApplicationPending,
    msedclApplicationPending,
    netMeterWorkPending,
    customerFollowUp,
    paymentPending,
    materialPending,
    installationPending,
    otherOfficeTasks,
  ];

  static String inferFromTaskType(String taskType) {
    switch (taskType) {
      case OfficeTaskType.pmSuryaGhar:
      case OfficeTaskType.subsidyFollowUp:
        return pmSuryaGharRegistrationPending;
      case OfficeTaskType.documentCollection:
      case OfficeTaskType.agreement:
        return customerDocumentsPending;
      case OfficeTaskType.loanDocument:
        return loanApplicationPending;
      case OfficeTaskType.billingIssue:
        return msedclApplicationPending;
      case OfficeTaskType.rtsFollowUp:
        return netMeterWorkPending;
      case OfficeTaskType.customerCall:
      case OfficeTaskType.followUp:
        return customerFollowUp;
      case OfficeTaskType.paymentFollowUp:
        return paymentPending;
      default:
        return otherOfficeTasks;
    }
  }

  static IconData getIcon(String module) {
    switch (module) {
      case pmSuryaGharRegistrationPending:
        return Icons.wb_sunny_rounded;
      case customerDocumentsPending:
        return Icons.folder_shared_rounded;
      case loanApplicationPending:
        return Icons.account_balance_rounded;
      case msedclApplicationPending:
        return Icons.electrical_services_rounded;
      case netMeterWorkPending:
        return Icons.electric_meter_rounded;
      case customerFollowUp:
        return Icons.phone_callback_rounded;
      case paymentPending:
        return Icons.payments_rounded;
      case materialPending:
        return Icons.inventory_2_rounded;
      case installationPending:
        return Icons.solar_power_rounded;
      case otherOfficeTasks:
      default:
        return Icons.assignment_rounded;
    }
  }

  static Color getColor(String module) {
    switch (module) {
      case pmSuryaGharRegistrationPending:
        return const Color(0xFFD97706);
      case customerDocumentsPending:
        return const Color(0xFF0284C7);
      case loanApplicationPending:
        return const Color(0xFF7C3AED);
      case msedclApplicationPending:
        return const Color(0xFF0D9488);
      case netMeterWorkPending:
        return const Color(0xFF2563EB);
      case customerFollowUp:
        return const Color(0xFFEA580C);
      case paymentPending:
        return const Color(0xFFDC2626);
      case materialPending:
        return const Color(0xFF4F46E5);
      case installationPending:
        return const Color(0xFF059669);
      case otherOfficeTasks:
      default:
        return const Color(0xFF475569);
    }
  }
}

class OfficeTaskType {
  static const String customerCall = 'Customer Call';
  static const String followUp = 'Follow-up';
  static const String documentCollection = 'Document Collection';
  static const String agreement = 'Agreement';
  static const String paymentFollowUp = 'Payment Follow-up';
  static const String loanDocument = 'Loan Document';
  static const String pmSuryaGhar = 'PM Surya Ghar Document';
  static const String subsidyFollowUp = 'Subsidy Follow-up';
  static const String rtsFollowUp = 'RTS Follow-up';
  static const String customerInfoUpdate = 'Customer Information Update';
  static const String billingIssue = 'Billing Issue';
  static const String customerComplaint = 'Customer Complaint';
  static const String generalOfficeWork = 'General Office Work';
  static const String other = 'Other';

  static const List<String> all = [
    customerCall,
    followUp,
    documentCollection,
    agreement,
    paymentFollowUp,
    loanDocument,
    pmSuryaGhar,
    subsidyFollowUp,
    rtsFollowUp,
    customerInfoUpdate,
    billingIssue,
    customerComplaint,
    generalOfficeWork,
    other,
  ];

  static const List<String> allTypes = all;

  static IconData getIcon(String type) {
    switch (type) {
      case customerCall:
        return Icons.phone_in_talk_rounded;
      case followUp:
        return Icons.phone_callback_rounded;
      case documentCollection:
        return Icons.folder_shared_rounded;
      case agreement:
        return Icons.handshake_rounded;
      case paymentFollowUp:
        return Icons.payments_rounded;
      case loanDocument:
        return Icons.account_balance_rounded;
      case pmSuryaGhar:
        return Icons.wb_sunny_rounded;
      case subsidyFollowUp:
        return Icons.currency_rupee_rounded;
      case rtsFollowUp:
        return Icons.electric_bolt_rounded;
      case customerInfoUpdate:
        return Icons.manage_accounts_rounded;
      case billingIssue:
        return Icons.receipt_long_rounded;
      case customerComplaint:
        return Icons.report_problem_rounded;
      case generalOfficeWork:
        return Icons.business_center_rounded;
      default:
        return Icons.assignment_rounded;
    }
  }
}

class OfficeTaskPriority {
  static const String low = 'Low';
  static const String normal = 'Normal';
  static const String high = 'High';
  static const String urgent = 'Urgent';

  static const List<String> all = [low, normal, high, urgent];
  static const List<String> allPriorities = all;

  static Color getColor(String priority) {
    switch (priority) {
      case urgent:
        return const Color(0xFFDC2626); // Crimson Red
      case high:
        return const Color(0xFFEA580C); // Vibrant Orange
      case normal:
        return const Color(0xFF2563EB); // Royal Blue
      case low:
      default:
        return const Color(0xFF64748B); // Slate Grey
    }
  }
}

class OfficeTaskStatus {
  static const String pending = 'Pending';
  static const String inProgress = 'In Progress';
  static const String hold = 'Hold';
  static const String onHold = 'On Hold';
  static const String overdue = 'Overdue';
  static const String completed = 'Completed';

  static const List<String> all = [pending, inProgress, onHold, completed];
  static const List<String> filterStatuses = [
    pending,
    inProgress,
    onHold,
    overdue,
    completed,
  ];

  static bool isHoldStatus(String status) {
    final s = status.trim().toLowerCase();
    return s == 'hold' || s == 'on hold';
  }

  static String normalize(String status) {
    if (isHoldStatus(status)) return onHold;
    switch (status.trim().toLowerCase()) {
      case 'in progress':
        return inProgress;
      case 'completed':
      case 'complete':
        return completed;
      case 'overdue':
        return overdue;
      default:
        return pending;
    }
  }

  static Color getColor(String status) {
    if (isHoldStatus(status)) {
      return const Color(0xFFD97706); // Amber
    }
    switch (status.trim()) {
      case completed:
        return const Color(0xFF059669); // Emerald Green
      case inProgress:
        return const Color(0xFF2563EB); // Royal Blue
      case overdue:
        return const Color(0xFFDC2626); // Crimson Red
      case pending:
      default:
        return const Color(0xFF475569); // Slate
    }
  }
}

class OfficeTask {
  final String id;
  final String? customerId;
  final String customerName;
  final String consumerNo;
  final String? village;
  final String? customerMobile;
  final String title;
  final String taskType;
  final String sourceModule;
  final String? sourceTable;
  final String? sourceRecordId;
  final String? syncKey;
  final bool isAutoSynced;
  final String? moduleStatus;
  final String? description;
  final String priority;
  final String status;
  final DateTime? dueDate;
  final String? assignedToId;
  final String assignedToName;
  final String? createdBy;
  final String? createdByName;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? completedBy;
  final String? completedByName;
  final String? completionNote;
  final String? holdReason;
  final String? attachmentUrl;
  final DateTime? lastSyncedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  OfficeTask({
    required this.id,
    this.customerId,
    required this.customerName,
    required this.consumerNo,
    this.village,
    this.customerMobile,
    required this.title,
    required this.taskType,
    String? sourceModule,
    this.sourceTable,
    this.sourceRecordId,
    this.syncKey,
    this.isAutoSynced = false,
    this.moduleStatus,
    this.description,
    this.priority = OfficeTaskPriority.normal,
    this.status = OfficeTaskStatus.pending,
    this.dueDate,
    this.assignedToId,
    required this.assignedToName,
    this.createdBy,
    this.createdByName,
    this.startedAt,
    this.completedAt,
    this.completedBy,
    this.completedByName,
    this.completionNote,
    this.holdReason,
    this.attachmentUrl,
    this.lastSyncedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : sourceModule = (sourceModule != null && sourceModule.trim().isNotEmpty)
            ? sourceModule.trim()
            : CentralTaskModule.inferFromTaskType(taskType),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  bool get isCompleted => status == OfficeTaskStatus.completed;
  bool get isInProgress => status == OfficeTaskStatus.inProgress;
  bool get isHold => OfficeTaskStatus.isHoldStatus(status);
  bool get isPending => status == OfficeTaskStatus.pending;
  bool get isUnassigned =>
      assignedToId == null &&
      (assignedToName.trim().isEmpty ||
          assignedToName.trim().toLowerCase() == 'unassigned');
  bool get hasAttachment => attachmentUrl != null && attachmentUrl!.trim().isNotEmpty;

  /// Returns true if [userId] / [userName] matches the staff member who holds this task.
  bool isAssignedToUser(String? userId, String? userName) {
    if (isUnassigned) return false;
    if (userId != null && userId.isNotEmpty && assignedToId == userId) {
      return true;
    }
    if (userName != null && userName.trim().isNotEmpty) {
      return assignedToName.trim().toLowerCase() == userName.trim().toLowerCase();
    }
    return false;
  }

  /// True when another staff member has claimed this task (prevents conflicting updates).
  bool isTakenByOther(String? userId, String? userName, {bool isAdmin = false}) {
    if (isAdmin || isUnassigned || isCompleted) return false;
    return !isAssignedToUser(userId, userName);
  }

  String get displayStatus {
    if (isOverdue) return OfficeTaskStatus.overdue;
    return OfficeTaskStatus.normalize(status);
  }

  String get effectiveCompletedByName {
    if (completedByName != null && completedByName!.trim().isNotEmpty) {
      return completedByName!.trim();
    }
    return assignedToName;
  }

  bool get isOverdue {
    if (isCompleted || dueDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(dueDate!.year, dueDate!.month, dueDate!.day);
    return due.isBefore(today);
  }

  bool get isDueToday {
    if (isCompleted || dueDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(dueDate!.year, dueDate!.month, dueDate!.day);
    return due.isAtSameMomentAs(today);
  }

  Color get statusColor => OfficeTaskStatus.getColor(status);
  Color get priorityColor => OfficeTaskPriority.getColor(priority);

  factory OfficeTask.fromMap(Map<String, dynamic> map) {
    final taskType = map['task_type']?.toString() ?? OfficeTaskType.other;
    final rawAuto = map['is_auto_synced'];
    final isAuto = rawAuto == true || rawAuto == 1;
    return OfficeTask(
      id: map['id']?.toString() ?? '',
      customerId: map['customer_id']?.toString(),
      customerName: map['customer_name']?.toString() ?? '',
      consumerNo: map['consumer_no']?.toString() ?? '',
      village: map['village']?.toString(),
      customerMobile: map['customer_mobile']?.toString(),
      title: map['title']?.toString() ?? '',
      taskType: taskType,
      sourceModule: map['source_module']?.toString(),
      sourceTable: map['source_table']?.toString(),
      sourceRecordId: map['source_record_id']?.toString(),
      syncKey: map['sync_key']?.toString(),
      isAutoSynced: isAuto,
      moduleStatus: map['module_status']?.toString(),
      description: map['description']?.toString(),
      priority: map['priority']?.toString() ?? OfficeTaskPriority.normal,
      status: map['status']?.toString() ?? OfficeTaskStatus.pending,
      dueDate: map['due_date'] != null
          ? DateTime.tryParse(map['due_date'].toString())
          : null,
      assignedToId: map['assigned_to_id']?.toString(),
      assignedToName: map['assigned_to_name']?.toString() ?? 'Unassigned',
      createdBy: map['created_by']?.toString(),
      createdByName: map['created_by_name']?.toString(),
      startedAt: map['started_at'] != null
          ? DateTime.tryParse(map['started_at'].toString())
          : null,
      completedAt: map['completed_at'] != null
          ? DateTime.tryParse(map['completed_at'].toString())
          : null,
      completedBy: map['completed_by']?.toString(),
      completedByName: map['completed_by_name']?.toString(),
      completionNote: map['completion_note']?.toString(),
      holdReason: map['hold_reason']?.toString(),
      attachmentUrl: map['attachment_url']?.toString(),
      lastSyncedAt: map['last_synced_at'] != null
          ? DateTime.tryParse(map['last_synced_at'].toString())
          : null,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'].toString())
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'].toString())
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'customer_id': customerId,
      'customer_name': customerName,
      'consumer_no': consumerNo,
      'village': village,
      'customer_mobile': customerMobile,
      'title': title,
      'task_type': taskType,
      'source_module': sourceModule,
      'source_table': sourceTable,
      'source_record_id': sourceRecordId,
      'sync_key': syncKey,
      'is_auto_synced': isAutoSynced,
      'module_status': moduleStatus,
      'description': description,
      'priority': priority,
      'status': status,
      'due_date': dueDate?.toIso8601String().split('T').first,
      'assigned_to_id': assignedToId,
      'assigned_to_name': assignedToName,
      'created_by': createdBy,
      'created_by_name': createdByName,
      'started_at': startedAt?.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
      'completed_by': completedBy,
      'completed_by_name': completedByName,
      'completion_note': completionNote,
      'hold_reason': holdReason,
      'attachment_url': attachmentUrl,
      'last_synced_at': lastSyncedAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  /// SQLite-safe row map (stores booleans as INTEGER 0/1)
  Map<String, dynamic> toSqliteMap() {
    final m = toMap();
    m['is_auto_synced'] = isAutoSynced ? 1 : 0;
    return m;
  }

  OfficeTask copyWith({
    String? customerId,
    String? customerName,
    String? consumerNo,
    String? village,
    String? customerMobile,
    String? title,
    String? taskType,
    String? sourceModule,
    String? sourceTable,
    String? sourceRecordId,
    String? syncKey,
    bool? isAutoSynced,
    String? moduleStatus,
    String? description,
    String? priority,
    String? status,
    DateTime? dueDate,
    String? assignedToId,
    String? assignedToName,
    DateTime? startedAt,
    DateTime? completedAt,
    String? completedBy,
    String? completedByName,
    String? completionNote,
    String? holdReason,
    String? attachmentUrl,
    DateTime? lastSyncedAt,
  }) {
    return OfficeTask(
      id: id,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      consumerNo: consumerNo ?? this.consumerNo,
      village: village ?? this.village,
      customerMobile: customerMobile ?? this.customerMobile,
      title: title ?? this.title,
      taskType: taskType ?? this.taskType,
      sourceModule: sourceModule ?? this.sourceModule,
      sourceTable: sourceTable ?? this.sourceTable,
      sourceRecordId: sourceRecordId ?? this.sourceRecordId,
      syncKey: syncKey ?? this.syncKey,
      isAutoSynced: isAutoSynced ?? this.isAutoSynced,
      moduleStatus: moduleStatus ?? this.moduleStatus,
      description: description ?? this.description,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      dueDate: dueDate ?? this.dueDate,
      assignedToId: assignedToId ?? this.assignedToId,
      assignedToName: assignedToName ?? this.assignedToName,
      createdBy: createdBy,
      createdByName: createdByName,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
      completedByName: completedByName ?? this.completedByName,
      completionNote: completionNote ?? this.completionNote,
      holdReason: holdReason ?? this.holdReason,
      attachmentUrl: attachmentUrl ?? this.attachmentUrl,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }
}

class TaskAssignment {
  final String id;
  final String taskId;
  final String? staffId;
  final String staffName;
  final String? assignedBy;
  final String? assignedByName;
  final DateTime assignedAt;
  final String status;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? remarks;
  final DateTime createdAt;

  TaskAssignment({
    required this.id,
    required this.taskId,
    this.staffId,
    required this.staffName,
    this.assignedBy,
    this.assignedByName,
    DateTime? assignedAt,
    this.status = 'Assigned',
    this.startedAt,
    this.completedAt,
    this.remarks,
    DateTime? createdAt,
  })  : assignedAt = assignedAt ?? DateTime.now(),
        createdAt = createdAt ?? DateTime.now();

  factory TaskAssignment.fromMap(Map<String, dynamic> map) {
    return TaskAssignment(
      id: map['id']?.toString() ?? '',
      taskId: map['task_id']?.toString() ?? '',
      staffId: map['staff_id']?.toString(),
      staffName: map['staff_name']?.toString() ?? '',
      assignedBy: map['assigned_by']?.toString(),
      assignedByName: map['assigned_by_name']?.toString(),
      assignedAt: map['assigned_at'] != null
          ? DateTime.parse(map['assigned_at'].toString())
          : DateTime.now(),
      status: map['status']?.toString() ?? 'Assigned',
      startedAt: map['started_at'] != null
          ? DateTime.tryParse(map['started_at'].toString())
          : null,
      completedAt: map['completed_at'] != null
          ? DateTime.tryParse(map['completed_at'].toString())
          : null,
      remarks: map['remarks']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'].toString())
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'task_id': taskId,
      'staff_id': staffId,
      'staff_name': staffName,
      'assigned_by': assignedBy,
      'assigned_by_name': assignedByName,
      'assigned_at': assignedAt.toIso8601String(),
      'status': status,
      'started_at': startedAt?.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
      'remarks': remarks,
      'created_at': createdAt.toIso8601String(),
    };
  }
}

class CentralTaskModuleStat {
  final String sourceModule;
  final int totalCount;
  final int openCount;
  final int pendingCount;
  final int inProgressCount;
  final int onHoldCount;
  final int completedCount;
  final int overdueCount;

  const CentralTaskModuleStat({
    required this.sourceModule,
    this.totalCount = 0,
    this.openCount = 0,
    this.pendingCount = 0,
    this.inProgressCount = 0,
    this.onHoldCount = 0,
    this.completedCount = 0,
    this.overdueCount = 0,
  });

  factory CentralTaskModuleStat.fromMap(Map<String, dynamic> map) {
    return CentralTaskModuleStat(
      sourceModule: map['source_module']?.toString() ?? CentralTaskModule.otherOfficeTasks,
      totalCount: (map['total_count'] as num?)?.toInt() ?? 0,
      openCount: (map['open_count'] as num?)?.toInt() ?? 0,
      pendingCount: (map['pending_count'] as num?)?.toInt() ?? 0,
      inProgressCount: (map['in_progress_count'] as num?)?.toInt() ?? 0,
      onHoldCount: (map['on_hold_count'] as num?)?.toInt() ?? 0,
      completedCount: (map['completed_count'] as num?)?.toInt() ?? 0,
      overdueCount: (map['overdue_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class CentralTaskStaffStat {
  final String? staffId;
  final String staffName;
  final int totalCount;
  final int openCount;
  final int pendingCount;
  final int inProgressCount;
  final int onHoldCount;
  final int completedCount;
  final int overdueCount;

  const CentralTaskStaffStat({
    this.staffId,
    required this.staffName,
    this.totalCount = 0,
    this.openCount = 0,
    this.pendingCount = 0,
    this.inProgressCount = 0,
    this.onHoldCount = 0,
    this.completedCount = 0,
    this.overdueCount = 0,
  });

  factory CentralTaskStaffStat.fromMap(Map<String, dynamic> map) {
    return CentralTaskStaffStat(
      staffId: map['staff_id']?.toString(),
      staffName: map['staff_name']?.toString() ?? 'Unassigned',
      totalCount: (map['total_count'] as num?)?.toInt() ?? 0,
      openCount: (map['open_count'] as num?)?.toInt() ?? 0,
      pendingCount: (map['pending_count'] as num?)?.toInt() ?? 0,
      inProgressCount: (map['in_progress_count'] as num?)?.toInt() ?? 0,
      onHoldCount: (map['on_hold_count'] as num?)?.toInt() ?? 0,
      completedCount: (map['completed_count'] as num?)?.toInt() ?? 0,
      overdueCount: (map['overdue_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class CentralTaskDashboardSummary {
  final int totalTasks;
  final int pendingTasks;
  final int inProgressTasks;
  final int onHoldTasks;
  final int completedTasks;
  final int openTasks;
  final int overdueTasks;
  final int dueTodayTasks;
  final int unassignedTasks;
  final List<CentralTaskModuleStat> moduleSummary;
  final List<CentralTaskStaffStat> staffSummary;

  const CentralTaskDashboardSummary({
    this.totalTasks = 0,
    this.pendingTasks = 0,
    this.inProgressTasks = 0,
    this.onHoldTasks = 0,
    this.completedTasks = 0,
    this.openTasks = 0,
    this.overdueTasks = 0,
    this.dueTodayTasks = 0,
    this.unassignedTasks = 0,
    this.moduleSummary = const [],
    this.staffSummary = const [],
  });

  factory CentralTaskDashboardSummary.fromMap(Map<String, dynamic> map) {
    final mods = (map['module_summary'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => CentralTaskModuleStat.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    final staff = (map['staff_summary'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((s) => CentralTaskStaffStat.fromMap(Map<String, dynamic>.from(s)))
        .toList();

    return CentralTaskDashboardSummary(
      totalTasks: (map['total_tasks'] as num?)?.toInt() ?? 0,
      pendingTasks: (map['pending_tasks'] as num?)?.toInt() ?? 0,
      inProgressTasks: (map['in_progress_tasks'] as num?)?.toInt() ?? 0,
      onHoldTasks: (map['on_hold_tasks'] as num?)?.toInt() ?? 0,
      completedTasks: (map['completed_tasks'] as num?)?.toInt() ?? 0,
      openTasks: (map['open_tasks'] as num?)?.toInt() ?? 0,
      overdueTasks: (map['overdue_tasks'] as num?)?.toInt() ?? 0,
      dueTodayTasks: (map['due_today_tasks'] as num?)?.toInt() ?? 0,
      unassignedTasks: (map['unassigned_tasks'] as num?)?.toInt() ?? 0,
      moduleSummary: mods,
      staffSummary: staff,
    );
  }

  /// Compute an authoritative summary directly from any list of [OfficeTask]s.
  factory CentralTaskDashboardSummary.fromTasks(List<OfficeTask> tasks) {
    int pending = 0;
    int inProgress = 0;
    int onHold = 0;
    int completed = 0;
    int open = 0;
    int overdue = 0;
    int dueToday = 0;
    int unassigned = 0;

    final Map<String, List<OfficeTask>> byMod = {};
    final Map<String, List<OfficeTask>> byStaff = {};

    for (final t in tasks) {
      if (t.isCompleted) {
        completed++;
      } else {
        open++;
        if (t.isInProgress) {
          inProgress++;
        } else if (t.isHold) {
          onHold++;
        } else {
          pending++;
        }
        if (t.isOverdue) overdue++;
        if (t.isDueToday) dueToday++;
        if (t.isUnassigned) unassigned++;
      }
      byMod.putIfAbsent(t.sourceModule, () => []).add(t);
      final sKey = t.assignedToName.trim().isEmpty ? 'Unassigned' : t.assignedToName.trim();
      byStaff.putIfAbsent(sKey, () => []).add(t);
    }

    final modStats = byMod.entries.map((e) {
      final list = e.value;
      return CentralTaskModuleStat(
        sourceModule: e.key,
        totalCount: list.length,
        openCount: list.where((t) => !t.isCompleted).length,
        pendingCount: list.where((t) => t.isPending).length,
        inProgressCount: list.where((t) => t.isInProgress).length,
        onHoldCount: list.where((t) => t.isHold).length,
        completedCount: list.where((t) => t.isCompleted).length,
        overdueCount: list.where((t) => t.isOverdue).length,
      );
    }).toList()
      ..sort((a, b) => b.openCount.compareTo(a.openCount));

    final staffStats = byStaff.entries.map((e) {
      final list = e.value;
      String? sid;
      for (final item in list) {
        if (item.assignedToId != null && item.assignedToId!.isNotEmpty) {
          sid = item.assignedToId;
          break;
        }
      }
      return CentralTaskStaffStat(
        staffId: sid,
        staffName: e.key,
        totalCount: list.length,
        openCount: list.where((t) => !t.isCompleted).length,
        pendingCount: list.where((t) => t.isPending).length,
        inProgressCount: list.where((t) => t.isInProgress).length,
        onHoldCount: list.where((t) => t.isHold).length,
        completedCount: list.where((t) => t.isCompleted).length,
        overdueCount: list.where((t) => t.isOverdue).length,
      );
    }).toList()
      ..sort((a, b) => b.openCount.compareTo(a.openCount));

    return CentralTaskDashboardSummary(
      totalTasks: tasks.length,
      pendingTasks: pending,
      inProgressTasks: inProgress,
      onHoldTasks: onHold,
      completedTasks: completed,
      openTasks: open,
      overdueTasks: overdue,
      dueTodayTasks: dueToday,
      unassignedTasks: unassigned,
      moduleSummary: modStats,
      staffSummary: staffStats,
    );
  }
}
