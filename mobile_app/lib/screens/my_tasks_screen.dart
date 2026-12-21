import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/office_task.dart';
import '../services/office_task_service.dart';
import '../services/supabase_service.dart';
import '../services/app_database.dart';
import '../widgets/create_office_task_bottom_sheet.dart';
import '../utils/tap_guard.dart';
import 'task_details_screen.dart';

class MyTasksScreen extends StatefulWidget {
  final bool showOnlyMine;
  final String? initialSiteType;
  final int initialTabIndex;

  const MyTasksScreen({
    super.key,
    this.showOnlyMine = true,
    this.initialSiteType,
    this.initialTabIndex = 0,
  });

  @override
  State<MyTasksScreen> createState() => _MyTasksScreenState();
}

class _MyTasksScreenState extends State<MyTasksScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  bool _isSyncing = false;
  bool _isAdmin = false;
  String? _errorMessage;
  List<OfficeTask> _allTasks = [];
  CentralTaskDashboardSummary _summary = const CentralTaskDashboardSummary();
  bool _filterOnlyMine = false;
  String _selectedModule = 'ALL';
  String _selectedStatusFilter = 'ALL';
  String? _currentStaffName;
  String? _currentUserId;
  late String _siteTypeFilter;
  Set<String> _nonSubsidyIds = {};

  @override
  void initState() {
    super.initState();
    _filterOnlyMine = false;
    _siteTypeFilter = widget.initialSiteType ?? 'All';
    // Strictly 2 tabs: [ PENDING ] and [ COMPLETED ]
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() {});
      }
    });
    _loadCurrentUserAndTasks();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentUserAndTasks() async {
    final user = SupabaseService.currentUser;
    _currentUserId = user?.id;
    if (user != null) {
      try {
        final profile = await SupabaseService.client
            .from('profiles')
            .select('full_name, role')
            .eq('id', user.id)
            .maybeSingle();
        final name = profile?['full_name'] as String?;
        final role = (profile?['role']?.toString() ?? 'staff').toLowerCase();
        _isAdmin = role == 'admin' || role == 'super_admin' || role == 'owner';
        _filterOnlyMine = widget.showOnlyMine;
        _currentStaffName = (name != null && name.trim().isNotEmpty)
            ? name.trim()
            : (user.email?.split('@').first ?? 'Staff');
      } catch (_) {
        _currentStaffName = user.email?.split('@').first ?? 'Staff';
      }
    }
    await _loadTasks();
  }

  Future<void> _loadTasks() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      if (_siteTypeFilter == 'Non-Subsidy') {
        _nonSubsidyIds = await AppDatabase.getNonSubsidyConsumerNos();
      }

      final bool onlyMine = _filterOnlyMine;
      final results = await Future.wait([
        onlyMine
            ? MobileOfficeTaskService.fetchMyTasks()
            : MobileOfficeTaskService.fetchTasks(
                sourceModule: _selectedModule,
              ),
        MobileOfficeTaskService.fetchDashboardSummary(
          staffId: onlyMine ? _currentUserId : null,
        ),
      ]);

      final list = results[0] as List<OfficeTask>;
      final summary = results[1] as CentralTaskDashboardSummary;

      if (mounted) {
        setState(() {
          _allTasks = list;
          _summary = summary;
          _isLoading = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _handleSyncModules() async {
    setState(() => _isSyncing = true);
    final res = await MobileOfficeTaskService.syncCentralTasks();
    await _loadTasks();
    if (mounted) {
      setState(() => _isSyncing = false);
      final proc = res['processed'] ?? 0;
      final autoDone = res['auto_completed'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Synced modules: $proc updated, $autoDone auto-completed.'),
          backgroundColor: const Color(0xFF059669),
        ),
      );
    }
  }

  // Filter tasks by search query, module, status, and site type
  List<OfficeTask> _applySearch(List<OfficeTask> tasks) {
    var filtered = tasks;
    if (_siteTypeFilter == 'Non-Subsidy' && _nonSubsidyIds.isNotEmpty) {
      filtered = filtered.where((t) {
        return _nonSubsidyIds.contains(t.consumerNo) ||
            (t.customerId != null && _nonSubsidyIds.contains(t.customerId));
      }).toList();
    }

    if (_selectedModule != 'ALL') {
      filtered = filtered.where((t) => t.sourceModule == _selectedModule).toList();
    }

    if (_selectedStatusFilter == OfficeTaskStatus.overdue) {
      filtered = filtered.where((t) => t.isOverdue).toList();
    } else if (_selectedStatusFilter == OfficeTaskStatus.inProgress) {
      filtered = filtered.where((t) => t.isInProgress).toList();
    } else if (_selectedStatusFilter == OfficeTaskStatus.onHold) {
      filtered = filtered.where((t) => t.isHold).toList();
    } else if (_selectedStatusFilter == OfficeTaskStatus.pending) {
      filtered = filtered.where((t) => t.isPending).toList();
    }

    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return filtered;

    return filtered.where((t) {
      return t.title.toLowerCase().contains(query) ||
          t.customerName.toLowerCase().contains(query) ||
          t.consumerNo.toLowerCase().contains(query) ||
          t.sourceModule.toLowerCase().contains(query) ||
          (t.village?.toLowerCase().contains(query) ?? false) ||
          t.assignedToName.toLowerCase().contains(query);
    }).toList();
  }

  // 1. Pending tasks (active tasks: Pending, In Progress, Hold)
  List<OfficeTask> get _pendingTasks {
    return _applySearch(_allTasks.where((t) => !t.isCompleted).toList());
  }

  // 2. Completed tasks
  List<OfficeTask> get _completedTasks {
    return _applySearch(_allTasks.where((t) => t.isCompleted).toList());
  }

  // Navigate to dedicated Task Details Screen
  Future<void> _openTaskDetails(OfficeTask task) async {
    final updated = await SafeNav.push<OfficeTask>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskDetailsScreen(
          task: task,
          currentStaffName: _currentStaffName,
        ),
      ),
      cooldownKey: 'task_det_${task.id}',
    );

    if (updated != null && mounted) {
      await _loadTasks();
    }
  }

  Future<void> _quickClaimAndStart(OfficeTask task) async {
    try {
      await MobileOfficeTaskService.claimAndStartTask(
        task,
        remarks: 'Started work on task',
      );
      await _loadTasks();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Started "${task.title}" (In Progress).'),
            backgroundColor: const Color(0xFF2563EB),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _quickMarkComplete(OfficeTask task) async {
    final remarkCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Complete Task'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(task.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 10),
            TextField(
              controller: remarkCtrl,
              decoration: const InputDecoration(
                labelText: 'Short Remark (optional)',
                hintText: 'e.g. Done / Verified with customer',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark Complete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final note = remarkCtrl.text.trim();
      await MobileOfficeTaskService.updateTaskStatus(
        task: task,
        newStatus: OfficeTaskStatus.completed,
        completionNote: note.isNotEmpty ? note : null,
        staffName: _currentStaffName ?? 'Staff',
        staffId: _currentUserId,
        remarks: note.isNotEmpty ? 'Completed: $note' : 'Marked completed',
      );
      await _loadTasks();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Task marked Completed & moved to Completed tab.'),
            backgroundColor: Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pendingList = _pendingTasks;
    final completedList = _completedTasks;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _filterOnlyMine ? 'My Tasks' : 'Central Task Manager',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
        ),
        actions: [
          if (_isSyncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              icon: const Icon(Icons.sync_rounded),
              tooltip: 'Sync Modules',
              onPressed: _handleSyncModules,
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _loadTasks,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(102),
          child: Column(
            children: [
              // Search & All Tasks / My Tasks Toggle Row
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Search customer, task, module...',
                            hintStyle: TextStyle(
                                fontSize: 12, color: Colors.grey.shade500),
                            prefixIcon: const Icon(Icons.search, size: 18),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 16),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                            border: InputBorder.none,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 9),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      selected: !_filterOnlyMine,
                      label: Text(
                        _filterOnlyMine ? 'My Tasks' : 'All Tasks',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: !_filterOnlyMine
                              ? const Color(0xFF1E40AF)
                              : Colors.grey.shade700,
                        ),
                      ),
                      avatar: Icon(
                        !_filterOnlyMine ? Icons.hub_outlined : Icons.person,
                        size: 14,
                        color: !_filterOnlyMine
                            ? const Color(0xFF1E40AF)
                            : Colors.grey.shade700,
                      ),
                      backgroundColor: Colors.white,
                      selectedColor: const Color(0xFFDBEAFE),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(
                          color: !_filterOnlyMine
                              ? const Color(0xFF3B82F6)
                              : Colors.grey.shade300,
                        ),
                      ),
                      onSelected: (allSelected) {
                        setState(() => _filterOnlyMine = !allSelected);
                        _loadTasks();
                      },
                    ),
                  ],
                ),
              ),

              // Strictly Two Tabs: [ PENDING ] and [ COMPLETED ]
              TabBar(
                controller: _tabController,
                labelColor: theme.colorScheme.primary,
                unselectedLabelColor: Colors.grey.shade600,
                indicatorWeight: 3,
                indicatorSize: TabBarIndicatorSize.tab,
                tabs: [
                  Tab(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'PENDING',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        if (pendingList.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${pendingList.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Tab(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'COMPLETED',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        if (completedList.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF059669),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${completedList.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),

      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? MobileErrorRetryView(
                  title: 'Could not load tasks',
                  message: _errorMessage!,
                  onRetry: _loadTasks,
                )
              : TabBarView(
              controller: _tabController,
              children: [
                // 1. Pending Tab View
                _buildPendingList(pendingList),

                // 2. Completed Tab View
                _buildCompletedList(completedList),
              ],
            ),

      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF059669),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text(
          'New Task',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        onPressed: () => TapGuard.runGuarded('my_tasks_new', () async {
          final messenger = ScaffoldMessenger.of(context);
          final created = await CreateOfficeTaskBottomSheet.show(context);
          if (!mounted) return;
          if (created != null) {
            messenger.showSnackBar(
              SnackBar(
                content: Text('Task assigned to ${created.assignedToName}!'),
                backgroundColor: const Color(0xFF059669),
              ),
            );
            _loadTasks();
          }
        }),
      ),
    );
  }

  // Scrollable Dashboard Header inside Pending/Completed Lists
  Widget _buildListSummaryHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildMiniStatChip(
                'Pending',
                _summary.openTasks,
                const Color(0xFFD97706),
                selected: _selectedStatusFilter == 'ALL',
                onTap: () => setState(() => _selectedStatusFilter = 'ALL'),
              ),
              _buildMiniStatChip(
                'In Progress',
                _summary.inProgressTasks,
                const Color(0xFF2563EB),
                selected: _selectedStatusFilter == OfficeTaskStatus.inProgress,
                onTap: () => setState(() {
                  _selectedStatusFilter = _selectedStatusFilter == OfficeTaskStatus.inProgress
                      ? 'ALL'
                      : OfficeTaskStatus.inProgress;
                }),
              ),
              _buildMiniStatChip(
                'Overdue',
                _summary.overdueTasks,
                const Color(0xFFDC2626),
                selected: _selectedStatusFilter == OfficeTaskStatus.overdue,
                onTap: () => setState(() {
                  _selectedStatusFilter = _selectedStatusFilter == OfficeTaskStatus.overdue
                      ? 'ALL'
                      : OfficeTaskStatus.overdue;
                }),
              ),
              _buildMiniStatChip(
                'Completed',
                _summary.completedTasks,
                const Color(0xFF059669),
                selected: false,
                onTap: () {
                  setState(() => _selectedStatusFilter = 'ALL');
                  _tabController.animateTo(1);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: const Text('All Modules', style: TextStyle(fontSize: 11)),
                  selected: _selectedModule == 'ALL',
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() => _selectedModule = 'ALL');
                    if (!_filterOnlyMine) _loadTasks();
                  },
                ),
              ),
              ...CentralTaskModule.all.map((mod) {
                final modStat = _summary.moduleSummary
                    .where((m) => m.sourceModule == mod)
                    .firstOrNull;
                final cnt = modStat?.openCount ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(
                      cnt > 0 ? '$mod ($cnt)' : mod,
                      style: const TextStyle(fontSize: 11),
                    ),
                    selected: _selectedModule == mod,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _selectedModule = _selectedModule == mod ? 'ALL' : mod);
                      if (!_filterOnlyMine) _loadTasks();
                    },
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Pending Tasks List
  // ---------------------------------------------------------------------------
  Widget _buildPendingList(List<OfficeTask> tasks) {
    if (tasks.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadTasks,
        child: ListView(
          padding: const EdgeInsets.all(14),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _buildListSummaryHeader(),
            SizedBox(height: MediaQuery.of(context).size.height * 0.14),
            Center(
              child: Column(
                children: [
                  Icon(Icons.task_alt_rounded,
                      size: 56, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text(
                    'No pending tasks!',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'All active tasks have been completed.',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadTasks,
      child: ListView.separated(
        padding: const EdgeInsets.only(
            left: 14, right: 14, top: 12, bottom: 84),
        itemCount: tasks.length + 1,
        separatorBuilder: (context, index) => SizedBox(height: index == 0 ? 4 : 10),
        itemBuilder: (context, index) {
          if (index == 0) return _buildListSummaryHeader();
          return _buildPendingTaskCard(tasks[index - 1]);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Pending Task Card
  // ---------------------------------------------------------------------------
  Widget _buildPendingTaskCard(OfficeTask task) {
    // Priority color
    Color priorityColor = Colors.grey;
    if (task.priority == OfficeTaskPriority.urgent) {
      priorityColor = const Color(0xFFDC2626);
    } else if (task.priority == OfficeTaskPriority.high) {
      priorityColor = const Color(0xFFEA580C);
    } else if (task.priority == OfficeTaskPriority.normal) {
      priorityColor = const Color(0xFF2563EB);
    }

    // Status styling
    Color statusBg = const Color(0xFFFEF3C7);
    Color statusFg = const Color(0xFF92400E);
    if (task.status == OfficeTaskStatus.inProgress) {
      statusBg = const Color(0xFFDBEAFE);
      statusFg = const Color(0xFF1E40AF);
    } else if (task.isHold) {
      statusBg = const Color(0xFFF3E8FF);
      statusFg = const Color(0xFF6B21A8);
    } else if (task.isOverdue) {
      statusBg = const Color(0xFFFEE2E2);
      statusFg = const Color(0xFF991B1B);
    }
    final modColor = CentralTaskModule.getColor(task.sourceModule);

    String dueDateText = 'Due: None';
    if (task.dueDate != null) {
      if (task.isDueToday) {
        dueDateText = 'Due: Today';
      } else {
        dueDateText = 'Due: ${DateFormat("dd MMM").format(task.dueDate!)}';
      }
    }

    return Card(
      elevation: 1.5,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: task.isOverdue ? Colors.red.shade300 : Colors.grey.shade200,
          width: task.isOverdue ? 1.5 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openTaskDetails(task),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Module Chip + Assignee Indicator
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: modColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          task.sourceModule,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: modColor),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: task.isUnassigned
                          ? const Color(0xFFF3E8FF)
                          : (task.isTakenByOther(_currentUserId, _currentStaffName, isAdmin: _isAdmin)
                              ? const Color(0xFFDBEAFE)
                              : const Color(0xFFDCFCE7)),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      task.isUnassigned
                          ? 'Available'
                          : 'Taken: ${task.assignedToName}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: task.isUnassigned
                            ? const Color(0xFF7C3AED)
                            : (task.isTakenByOther(_currentUserId, _currentStaffName, isAdmin: _isAdmin)
                                ? const Color(0xFF1E40AF)
                                : const Color(0xFF166534)),
                      ),
                    ),
                  ),
                ],
              ),
              if (task.startedAt != null) ...[
                const SizedBox(height: 3),
                Text(
                  'Started: ${DateFormat("dd MMM, hh:mm a").format(task.startedAt!.toLocal())}',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, fontWeight: FontWeight.w500),
                ),
              ],
              const SizedBox(height: 6),
              // Customer Name + Arrow
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      task.customerName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1E3A8A),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.grey, size: 20),
                ],
              ),
              const SizedBox(height: 4),

              // Task Title
              Text(
                task.title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1F2937),
                ),
              ),
              const SizedBox(height: 10),

              const Divider(height: 1),
              const SizedBox(height: 10),

              // Due Date, Priority, Status Row
              Row(
                children: [
                  // Due Date
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_outlined,
                          size: 14,
                          color: task.isOverdue ? Colors.red : Colors.grey.shade600,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          dueDateText,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: task.isOverdue
                                ? Colors.red
                                : Colors.grey.shade800,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Priority
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: priorityColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Priority: ${task.priority}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: priorityColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Status
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      task.displayStatus,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: statusFg,
                      ),
                    ),
                  ),
                ],
              ),
              if (!task.isTakenByOther(_currentUserId, _currentStaffName, isAdmin: _isAdmin)) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (!task.isInProgress) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.play_arrow_rounded, size: 16),
                          label: const Text('Start', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF1D4ED8),
                            side: const BorderSide(color: Color(0xFF93C5FD)),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _quickClaimAndStart(task),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('Complete', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _quickMarkComplete(task),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Completed Tasks List
  // ---------------------------------------------------------------------------
  Widget _buildCompletedList(List<OfficeTask> tasks) {
    if (tasks.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadTasks,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.of(context).size.height * 0.25),
            Center(
              child: Column(
                children: [
                  Icon(Icons.assignment_turned_in_outlined,
                      size: 56, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text(
                    'No completed tasks yet.',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tasks you mark complete will appear here.',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadTasks,
      child: ListView.separated(
        padding: const EdgeInsets.only(
            left: 14, right: 14, top: 14, bottom: 84),
        itemCount: tasks.length,
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final task = tasks[index];
          return _buildCompletedTaskCard(task);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Completed Task Card
  // ---------------------------------------------------------------------------
  Widget _buildCompletedTaskCard(OfficeTask task) {
    final completedDateStr = task.completedAt != null
        ? DateFormat("dd MMM, hh:mm a").format(task.completedAt!)
        : 'Completed';

    return Card(
      elevation: 1.5,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openTaskDetails(task),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Customer Name + Completed indicator
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      task.customerName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF065F46),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Row(
                    children: [
                      Icon(Icons.check_circle_rounded,
                          color: Color(0xFF059669), size: 16),
                      SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: Colors.grey, size: 20),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),

              // Task Title
              Text(
                task.title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1F2937),
                ),
              ),
              const SizedBox(height: 10),

              const Divider(height: 1),
              const SizedBox(height: 10),

              // Completed Date & Completed By Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Completed Date
                  Row(
                    children: [
                      const Icon(Icons.event_available_outlined,
                          size: 14, color: Color(0xFF059669)),
                      const SizedBox(width: 4),
                      Text(
                        'Completed: $completedDateStr',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF374151),
                        ),
                      ),
                    ],
                  ),

                  // Completed By
                  Row(
                    children: [
                      const Icon(Icons.person_outline,
                          size: 14, color: Colors.grey),
                      const SizedBox(width: 4),
                      Text(
                        'By: ${task.effectiveCompletedByName}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1E40AF),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMiniStatChip(
    String label,
    int count,
    Color color, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.16) : color.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? color : color.withValues(alpha: 0.25),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$count',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey.shade800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
