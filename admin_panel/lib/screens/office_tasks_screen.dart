import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/office_task.dart';
import '../services/office_task_service.dart';
import '../services/supabase_service.dart';
import '../widgets/create_office_task_dialog.dart';
import '../widgets/office_staff_work_log_dialog.dart';
import '../utils/responsive.dart';

class OfficeTasksScreen extends StatefulWidget {
  const OfficeTasksScreen({super.key});

  @override
  State<OfficeTasksScreen> createState() => _OfficeTasksScreenState();
}

class _OfficeTasksScreenState extends State<OfficeTasksScreen> {
  List<OfficeTask> _tasks = [];
  CentralTaskDashboardSummary _summary = const CentralTaskDashboardSummary();
  List<Map<String, String>> _staffMembers = [];
  bool _isLoading = true;
  bool _isSyncing = false;
  bool _isAdmin = true;
  String? _currentUserId;
  String? _currentUserName;

  String _selectedModule = 'ALL';
  String _selectedStatus = 'ALL';
  String _selectedTaskType = 'ALL';
  String _selectedStaff = 'ALL';
  String _selectedVillage = 'ALL';
  String _searchQuery = '';
  bool _showCompletedTab = false;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    try {
      final uid = SupabaseService.currentUser?.id;
      _currentUserId = uid;
      if (uid != null) {
        final profile = await SupabaseService.client
            .from('profiles')
            .select('role, full_name, email')
            .eq('id', uid)
            .maybeSingle();
        final role = (profile?['role']?.toString() ?? 'staff').toLowerCase();
        _isAdmin = role == 'admin' || role == 'super_admin' || role == 'owner';
        final fullName = profile?['full_name']?.toString().trim();
        final email = profile?['email']?.toString().trim();
        _currentUserName = (fullName != null && fullName.isNotEmpty)
            ? fullName
            : (email?.split('@').first ?? 'Staff');
      }
    } catch (_) {
      _isAdmin = false;
    }
    await _loadData();
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _isLoading = true);
    final effectiveStatus = _showCompletedTab
        ? OfficeTaskStatus.completed
        : (_selectedStatus == OfficeTaskStatus.completed ? 'ALL' : _selectedStatus);
    final results = await Future.wait([
      OfficeTaskService.fetchDashboardSummary(),
      OfficeTaskService.fetchTasks(
        sourceModule: _selectedModule,
        status: effectiveStatus,
        excludeCompleted: !_showCompletedTab,
        taskType: _selectedTaskType,
        staffName: _selectedStaff,
        village: _selectedVillage,
        searchQuery: _searchQuery,
      ),
      OfficeTaskService.fetchActiveOfficeStaff(),
    ]);

    if (mounted) {
      setState(() {
        _summary = results[0] as CentralTaskDashboardSummary;
        _tasks = results[1] as List<OfficeTask>;
        _staffMembers = results[2] as List<Map<String, String>>;
        _isLoading = false;
      });
    }
  }

  Future<void> _handleSyncModules() async {
    setState(() => _isSyncing = true);
    final syncRes = await OfficeTaskService.syncCentralTasks();
    final alertCount = await OfficeTaskService.notifyDueAndOverdueTasks();
    await _loadData();
    if (mounted) {
      setState(() => _isSyncing = false);
      final processed = syncRes['processed'] ?? 0;
      final completed = syncRes['auto_completed'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Synced modules: $processed updated, $completed auto-completed${alertCount > 0 ? ", $alertCount due alerts sent" : ""}.',
          ),
          backgroundColor: const Color(0xFF059669),
        ),
      );
    }
  }

  List<String> get _distinctVillages {
    final villages = _tasks
        .map((t) => t.village)
        .where((v) => v != null && v.trim().isNotEmpty)
        .map((v) => v!.trim())
        .toSet()
        .toList();
    villages.sort();
    return ['ALL', ...villages];
  }

  Future<void> _openCreateTaskDialog() async {
    final created = await showDialog<OfficeTask>(
      context: context,
      builder: (_) => const CreateOfficeTaskDialog(),
    );

    if (created != null && mounted) {
      _loadData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Task "${created.title}" assigned to ${created.assignedToName}!'),
          backgroundColor: const Color(0xFF059669),
        ),
      );
    }
  }

  Future<void> _showReassignDialog(OfficeTask task) async {
    if (!_isAdmin) return;
    String? chosenStaffId;
    String? chosenStaffName;
    final reasonController = TextEditingController();

    if (_staffMembers.isNotEmpty) {
      final defaultStaff = _staffMembers.firstWhere(
        (s) => s['name'] != task.assignedToName,
        orElse: () => _staffMembers.first,
      );
      chosenStaffId = defaultStaff['id'];
      chosenStaffName = defaultStaff['name'];
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: Color(0xFF2563EB), size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  task.isUnassigned ? 'Assign Task: ${task.title}' : 'Reassign Task: ${task.title}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Module: ${task.sourceModule}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
              const SizedBox(height: 4),
              Text('Currently Assigned To: ${task.assignedToName}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: chosenStaffId,
                decoration: const InputDecoration(
                  labelText: 'Assign To (Active Office Staff) *',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person_pin_rounded),
                ),
                items: _staffMembers.map((s) {
                  return DropdownMenuItem<String>(
                    value: s['id'],
                    child: Text('${s['name']} (${(s['role'] ?? 'staff').replaceAll('_', ' ')})'),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    final s = _staffMembers.firstWhere((m) => m['id'] == val);
                    setDialogState(() {
                      chosenStaffId = val;
                      chosenStaffName = s['name'];
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  labelText: 'Assignment / Reassignment Note',
                  hintText: 'e.g. Priority follow-up / workload balance',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm Assignment'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && chosenStaffName != null) {
      try {
        await OfficeTaskService.reassignTask(
          task: task,
          newStaffId: chosenStaffId ?? '',
          newStaffName: chosenStaffName!,
          reason: reasonController.text.trim().isEmpty ? null : reasonController.text.trim(),
        );
        _loadData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Task assigned to $chosenStaffName!'),
              backgroundColor: const Color(0xFF059669),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Assignment error: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _handleClaimAndStart(OfficeTask task) async {
    try {
      await OfficeTaskService.claimAndStartTask(task);
      await _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Task "${task.title}" started & marked In Progress.'),
            backgroundColor: const Color(0xFF2563EB),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('PostgrestException(', '').replaceAll('Exception: ', '')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _showStatusUpdateDialog(OfficeTask task) async {
    if (task.isTakenByOther(_currentUserId, _currentUserName, isAdmin: _isAdmin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('This task is already taken by ${task.assignedToName} (${task.status}).'),
          backgroundColor: Colors.orange.shade800,
        ),
      );
      return;
    }

    String selectedStatus = OfficeTaskStatus.normalize(task.status);
    if (!OfficeTaskStatus.all.contains(selectedStatus)) {
      selectedStatus = OfficeTaskStatus.pending;
    }
    final noteController = TextEditingController();
    Uint8List? proofBytes;
    String? proofFileName;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Update Status: ${task.title}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                value: selectedStatus,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  border: OutlineInputBorder(),
                ),
                items: OfficeTaskStatus.all.map((s) {
                  return DropdownMenuItem(value: s, child: Text(s));
                }).toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedStatus = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: selectedStatus == OfficeTaskStatus.completed
                      ? 'Completion Note'
                      : (OfficeTaskStatus.isHoldStatus(selectedStatus)
                          ? 'On Hold Reason'
                          : 'Remarks / Note'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.upload_file_rounded, size: 17),
                label: Text(
                  proofFileName != null ? 'Proof: $proofFileName' : 'Upload Proof (Photo / PDF)',
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () async {
                  final res = await FilePicker.platform.pickFiles(
                    withData: true,
                    type: FileType.custom,
                    allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
                  );
                  if (res != null && res.files.isNotEmpty && res.files.first.bytes != null) {
                    setDialogState(() {
                      proofBytes = res.files.first.bytes;
                      proofFileName = res.files.first.name;
                    });
                  }
                },
              ),
              if (task.attachmentUrl != null && task.attachmentUrl!.isNotEmpty) ...[
                const SizedBox(height: 10),
                InkWell(
                  onTap: () async {
                    final resolved = await StorageUrlHelper.resolveSignedUrl(
                          SupabaseService.client,
                          rawUrl: task.attachmentUrl,
                        ) ??
                        task.attachmentUrl!;
                    await launchUrl(Uri.parse(resolved), mode: LaunchMode.externalApplication);
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.attach_file_rounded, size: 16, color: Color(0xFF2563EB)),
                        SizedBox(width: 6),
                        Text(
                          'View Existing Proof / Document',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                        ),
                        SizedBox(width: 4),
                        Icon(Icons.open_in_new_rounded, size: 14, color: Color(0xFF2563EB)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      try {
        String? uploadedProofUrl;
        if (proofBytes != null && proofFileName != null) {
          uploadedProofUrl = await OfficeTaskService.uploadTaskAttachment(
            bytes: proofBytes!,
            fileName: proofFileName!,
          );
        }
        await OfficeTaskService.updateTaskStatus(
          task: task,
          newStatus: selectedStatus,
          remarks: noteController.text.trim(),
          completionNote: selectedStatus == OfficeTaskStatus.completed ? noteController.text.trim() : null,
          holdReason: OfficeTaskStatus.isHoldStatus(selectedStatus) ? noteController.text.trim() : null,
          attachmentUrl: uploadedProofUrl,
          staffName: task.isUnassigned ? (_currentUserName ?? 'Staff') : task.assignedToName,
          staffId: task.isUnassigned ? _currentUserId : task.assignedToId,
        );
        _loadData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Task status updated to $selectedStatus!'),
              backgroundColor: const Color(0xFF059669),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Update error: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  void _showTaskWorkLog(OfficeTask task) {
    showDialog(
      context: context,
      builder: (_) => OfficeStaffWorkLogDialog(taskId: task.id, taskTitle: task.title),
    );
  }

  void _clearAllFilters() {
    setState(() {
      _selectedModule = 'ALL';
      _selectedStatus = 'ALL';
      _selectedTaskType = 'ALL';
      _selectedStaff = 'ALL';
      _selectedVillage = 'ALL';
      _showCompletedTab = false;
      _searchQuery = '';
      _searchController.clear();
    });
    _loadData();
  }

  bool get _hasActiveFilters =>
      _selectedModule != 'ALL' ||
      _selectedStatus != 'ALL' ||
      _selectedTaskType != 'ALL' ||
      _selectedStaff != 'ALL' ||
      _selectedVillage != 'ALL' ||
      _searchQuery.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd MMM yyyy');
    final isMobile = Responsive.isMobile(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.assignment_ind_rounded, color: Color(0xFF2563EB)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isMobile
                    ? 'Central Task Manager'
                    : 'SIYA ONE Central Task Manager',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (_isSyncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            OutlinedButton.icon(
              onPressed: _handleSyncModules,
              icon: const Icon(Icons.sync_rounded, size: 17),
              label: Text(isMobile ? 'Sync' : 'Sync Modules'),
            ),
          const SizedBox(width: 6),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _loadData,
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 16, vertical: 12),
            ),
            onPressed: _openCreateTaskDialog,
            icon: const Icon(Icons.add, size: 18),
            label: Text(isMobile ? 'Add' : '+ Create Task', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                // 1. Clean KPI Summary + Pending / Completed Tab Switcher
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(isMobile ? 8 : 16, isMobile ? 8 : 14, isMobile ? 8 : 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _buildKpiTile(
                              'Total Pending',
                              '${_summary.openTasks}',
                              const Color(0xFFD97706),
                              Icons.pending_actions_rounded,
                              selected: !_showCompletedTab && _selectedStatus == 'ALL',
                              onTap: () {
                                setState(() {
                                  _showCompletedTab = false;
                                  _selectedStatus = 'ALL';
                                });
                                _loadData();
                              },
                            ),
                            _buildKpiTile(
                              'In Progress',
                              '${_summary.inProgressTasks}',
                              const Color(0xFF2563EB),
                              Icons.autorenew_rounded,
                              selected: !_showCompletedTab && _selectedStatus == OfficeTaskStatus.inProgress,
                              onTap: () {
                                setState(() {
                                  _showCompletedTab = false;
                                  _selectedStatus = OfficeTaskStatus.inProgress;
                                });
                                _loadData();
                              },
                            ),
                            _buildKpiTile(
                              'Completed',
                              '${_summary.completedTasks}',
                              const Color(0xFF059669),
                              Icons.task_alt_rounded,
                              selected: _showCompletedTab,
                              onTap: () {
                                setState(() {
                                  _showCompletedTab = true;
                                  _selectedStatus = 'ALL';
                                });
                                _loadData();
                              },
                            ),
                            _buildKpiTile(
                              'Overdue',
                              '${_summary.overdueTasks}',
                              const Color(0xFFDC2626),
                              Icons.warning_rounded,
                              selected: !_showCompletedTab && _selectedStatus == OfficeTaskStatus.overdue,
                              onTap: () {
                                setState(() {
                                  _showCompletedTab = false;
                                  _selectedStatus = OfficeTaskStatus.overdue;
                                });
                                _loadData();
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<bool>(
                          segments: [
                            ButtonSegment<bool>(
                              value: false,
                              icon: const Icon(Icons.pending_actions_rounded, size: 17),
                              label: Text('Pending Tasks (${_summary.openTasks})'),
                            ),
                            ButtonSegment<bool>(
                              value: true,
                              icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                              label: Text('Completed Tasks (${_summary.completedTasks})'),
                            ),
                          ],
                          selected: {_showCompletedTab},
                          onSelectionChanged: (sel) {
                            setState(() {
                              _showCompletedTab = sel.first;
                              _selectedStatus = 'ALL';
                            });
                            _loadData();
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. Module-wise Pending Summary
                SliverToBoxAdapter(
                  child: _buildModuleSummaryStrip(isMobile),
                ),

                // 3. Staff-wise Work Summary
                if (_summary.staffSummary.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _buildStaffSummaryStrip(isMobile),
                  ),

                // 4. Filters & Search Bar
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16, vertical: 6),
                    child: Card(
                      elevation: 0,
                      color: Colors.grey.shade50,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: Colors.grey.shade200),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: isMobile ? double.infinity : 250,
                              child: TextField(
                                controller: _searchController,
                                onChanged: (v) {
                                  _searchQuery = v;
                                  _searchDebounce?.cancel();
                                  _searchDebounce = Timer(
                                    const Duration(milliseconds: 300),
                                    () {
                                      if (mounted) _loadData();
                                    },
                                  );
                                },
                                decoration: InputDecoration(
                                  hintText: 'Search customer, mobile, consumer, task...',
                                  prefixIcon: const Icon(Icons.search, size: 18),
                                  suffixIcon: _searchQuery.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear, size: 16),
                                          onPressed: () {
                                            _searchController.clear();
                                            _searchQuery = '';
                                            _loadData();
                                          },
                                        )
                                      : null,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  isDense: true,
                                ),
                              ),
                            ),
                            DropdownButton<String>(
                              value: _selectedModule,
                              items: [
                                const DropdownMenuItem(value: 'ALL', child: Text('All Modules (10)')),
                                ...CentralTaskModule.all.map(
                                  (m) => DropdownMenuItem(value: m, child: Text(m)),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedModule = v);
                                  _loadData();
                                }
                              },
                            ),
                            DropdownButton<String>(
                              value: _selectedStaff,
                              items: [
                                const DropdownMenuItem(value: 'ALL', child: Text('All Staff')),
                                const DropdownMenuItem(value: 'Unassigned', child: Text('Unassigned Only')),
                                ..._staffMembers.map(
                                  (s) => DropdownMenuItem(
                                    value: s['name'],
                                    child: Text(s['name'] ?? ''),
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedStaff = v);
                                  _loadData();
                                }
                              },
                            ),
                            DropdownButton<String>(
                              value: _selectedStatus,
                              items: [
                                const DropdownMenuItem(value: 'ALL', child: Text('All Statuses')),
                                ...OfficeTaskStatus.filterStatuses.map(
                                  (s) => DropdownMenuItem(value: s, child: Text(s)),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedStatus = v);
                                  _loadData();
                                }
                              },
                            ),
                            DropdownButton<String>(
                              value: _selectedTaskType,
                              items: [
                                const DropdownMenuItem(value: 'ALL', child: Text('All Task Types')),
                                ...OfficeTaskType.all.map(
                                  (t) => DropdownMenuItem(value: t, child: Text(t)),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedTaskType = v);
                                  _loadData();
                                }
                              },
                            ),
                            DropdownButton<String>(
                              value: _distinctVillages.contains(_selectedVillage) ? _selectedVillage : 'ALL',
                              items: _distinctVillages
                                  .map((vg) => DropdownMenuItem(value: vg, child: Text(vg == 'ALL' ? 'All Villages' : vg)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedVillage = v);
                                  _loadData();
                                }
                              },
                            ),
                            if (_hasActiveFilters)
                              ActionChip(
                                avatar: const Icon(Icons.filter_alt_off_rounded, size: 16),
                                label: const Text('Clear'),
                                onPressed: _clearAllFilters,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // 5. Tasks Table / List
                if (_isLoading)
                  const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_tasks.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.assignment_turned_in_outlined, size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          const Text(
                            'No Tasks Matching Current Filters',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _hasActiveFilters
                                ? 'Clear filters or click "Sync Modules" to pull latest pending module work.'
                                : 'Click "Sync Modules" or "+ Create Task" to get started.',
                            style: const TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isMobile)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    sliver: SliverList.separated(
                      itemCount: _tasks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, idx) => _buildMobileTaskCard(_tasks[idx], dateFormat),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      child: Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                            columns: const [
                              DataColumn(label: Text('Module & Task', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Customer / Site', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Assigned Staff', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Due Date', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Priority', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                            ],
                            rows: _tasks.map((t) => _buildDataRow(t, dateFormat)).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiTile(
    String label,
    String value,
    Color color,
    IconData icon, {
    bool selected = false,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minWidth: 145),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.16) : color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? color : color.withValues(alpha: 0.25), width: selected ? 1.5 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade800, fontWeight: FontWeight.w600)),
                Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModuleSummaryStrip(bool isMobile) {
    final Map<String, CentralTaskModuleStat> statMap = {
      for (final m in _summary.moduleSummary) m.sourceModule: m,
    };

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'MODULE-WISE PENDING WORK',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF475569), letterSpacing: 0.5),
              ),
              const SizedBox(width: 8),
              if (_selectedModule != 'ALL')
                TextButton(
                  onPressed: () {
                    setState(() => _selectedModule = 'ALL');
                    _loadData();
                  },
                  child: const Text('Show All Modules', style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: CentralTaskModule.all.map((mod) {
                final st = statMap[mod] ?? CentralTaskModuleStat(sourceModule: mod);
                final color = CentralTaskModule.getColor(mod);
                final icon = CentralTaskModule.getIcon(mod);
                final selected = _selectedModule == mod;

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _selectedModule = selected ? 'ALL' : mod;
                      });
                      _loadData();
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 190,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: selected ? color.withValues(alpha: 0.14) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? color : Colors.grey.shade200,
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(icon, size: 16, color: color),
                              const Spacer(),
                              Text(
                                '${st.openCount} Open',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            mod,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Done: ${st.completedCount} • Overdue: ${st.overdueCount}',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: st.overdueCount > 0 ? const Color(0xFFDC2626) : Colors.grey.shade600,
                              fontWeight: st.overdueCount > 0 ? FontWeight.w700 : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffSummaryStrip(bool isMobile) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'STAFF-WISE WORK SUMMARY',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF475569), letterSpacing: 0.5),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _summary.staffSummary.map((st) {
                final selected = _selectedStaff == st.staffName;
                final isUnassigned = st.staffName.toLowerCase() == 'unassigned';
                final accent = isUnassigned ? const Color(0xFF7C3AED) : const Color(0xFF0F766E);
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _selectedStaff = selected ? 'ALL' : st.staffName;
                      });
                      _loadData();
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? accent.withValues(alpha: 0.14) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: selected ? accent : Colors.grey.shade200, width: selected ? 1.5 : 1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            st.staffName,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: accent),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Open: ${st.openCount} | In Prog: ${st.inProgressCount} | Overdue: ${st.overdueCount} | Done: ${st.completedCount}',
                            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  DataRow _buildDataRow(OfficeTask t, DateFormat dateFormat) {
    final modColor = CentralTaskModule.getColor(t.sourceModule);
    final statusBadgeColor = OfficeTaskStatus.getColor(t.displayStatus);

    return DataRow(
      cells: [
        DataCell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: modColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          t.sourceModule,
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: modColor),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: t.isAutoSynced ? const Color(0xFFE0F2FE) : const Color(0xFFF3E8FF),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          t.isAutoSynced ? 'AUTO' : 'MANUAL',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: t.isAutoSynced ? const Color(0xFF0369A1) : const Color(0xFF7E22CE),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  if (t.moduleStatus != null && t.moduleStatus!.isNotEmpty)
                    Text(
                      'Module Status: ${t.moduleStatus}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                    ),
                ],
              ),
            ),
          ),
        ),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(t.customerName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              Text(
                '${t.consumerNo}${t.village != null && t.village!.isNotEmpty ? " • ${t.village}" : ""}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
        DataCell(
          InkWell(
            onTap: _isAdmin ? () => _showReassignDialog(t) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      t.isUnassigned ? Icons.person_add_alt_1_rounded : Icons.person_outline,
                      size: 16,
                      color: t.isUnassigned ? const Color(0xFF7C3AED) : const Color(0xFF059669),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      t.isUnassigned ? (_isAdmin ? 'Assign Staff' : 'Available') : t.assignedToName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: t.isUnassigned ? const Color(0xFF7C3AED) : Colors.black87,
                        decoration: (_isAdmin && t.isUnassigned) ? TextDecoration.underline : null,
                      ),
                    ),
                  ],
                ),
                if (t.startedAt != null)
                  Text(
                    'Started: ${DateFormat("dd MMM, hh:mm a").format(t.startedAt!.toLocal())}',
                    style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600),
                  ),
              ],
            ),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (t.isOverdue)
                const Icon(Icons.error_outline, color: Colors.red, size: 16)
              else if (t.isDueToday)
                const Icon(Icons.alarm, color: Colors.orange, size: 16),
              if (t.isOverdue || t.isDueToday) const SizedBox(width: 4),
              Text(
                t.dueDate != null ? dateFormat.format(t.dueDate!) : 'No date',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: (t.isOverdue || t.isDueToday) ? FontWeight.bold : FontWeight.normal,
                  color: t.isOverdue ? Colors.red : (t.isDueToday ? Colors.orange.shade800 : Colors.black87),
                ),
              ),
            ],
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: t.priorityColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: t.priorityColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              t.priority,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: t.priorityColor),
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusBadgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: statusBadgeColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              t.displayStatus.toUpperCase(),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusBadgeColor),
            ),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (t.attachmentUrl != null && t.attachmentUrl!.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.attach_file_rounded, size: 20),
                  tooltip: 'Open Proof / Document',
                  color: const Color(0xFF2563EB),
                  onPressed: () async {
                    final resolved = await StorageUrlHelper.resolveSignedUrl(
                          SupabaseService.client,
                          rawUrl: t.attachmentUrl,
                        ) ??
                        t.attachmentUrl!;
                    await launchUrl(Uri.parse(resolved), mode: LaunchMode.externalApplication);
                  },
                ),
              if (!t.isCompleted &&
                  !t.isInProgress &&
                  !t.isTakenByOther(_currentUserId, _currentUserName, isAdmin: _isAdmin))
                IconButton(
                  icon: const Icon(Icons.play_circle_outline_rounded, size: 20),
                  tooltip: 'Start Task (Claim)',
                  color: const Color(0xFF2563EB),
                  onPressed: () => _handleClaimAndStart(t),
                ),
              if (_isAdmin)
                IconButton(
                  icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                  tooltip: t.isUnassigned ? 'Assign Staff' : 'Reassign Staff',
                  color: const Color(0xFF2563EB),
                  onPressed: () => _showReassignDialog(t),
                ),
              IconButton(
                icon: const Icon(Icons.edit_note_rounded, size: 20),
                tooltip: 'Update Status / Remarks',
                color: const Color(0xFF059669),
                onPressed: () => _showStatusUpdateDialog(t),
              ),
              IconButton(
                icon: const Icon(Icons.history_rounded, size: 20),
                tooltip: 'View Work Log',
                color: const Color(0xFF7E22CE),
                onPressed: () => _showTaskWorkLog(t),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileTaskCard(OfficeTask task, DateFormat dateFormat) {
    final modColor = CentralTaskModule.getColor(task.sourceModule);
    final statusColor = OfficeTaskStatus.getColor(task.displayStatus);

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: modColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    task.sourceModule,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: modColor),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    task.displayStatus,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              task.title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            if (task.description != null && task.description!.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                task.description!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              '${task.customerName} (${task.consumerNo})${task.village != null && task.village!.isNotEmpty ? " • ${task.village}" : ""}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade800, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.assignment_ind_outlined, size: 13, color: Colors.grey.shade600),
                const SizedBox(width: 4),
                Text(
                  task.isUnassigned ? 'Available' : 'Taken: ${task.assignedToName}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
                ),
                const SizedBox(width: 12),
                if (task.dueDate != null) ...[
                  Icon(
                    task.isOverdue ? Icons.warning_amber_rounded : Icons.calendar_today_outlined,
                    size: 13,
                    color: task.isOverdue ? Colors.red : Colors.grey.shade600,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    dateFormat.format(task.dueDate!),
                    style: TextStyle(
                      fontSize: 12,
                      color: task.isOverdue ? Colors.red : Colors.grey.shade700,
                      fontWeight: task.isOverdue ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ],
              ],
            ),
            if (task.startedAt != null) ...[
              const SizedBox(height: 3),
              Text(
                'Started: ${DateFormat("dd MMM, hh:mm a").format(task.startedAt!.toLocal())}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (!task.isCompleted &&
                    !task.isInProgress &&
                    !task.isTakenByOther(_currentUserId, _currentUserName, isAdmin: _isAdmin))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.play_arrow_rounded, size: 14),
                    label: const Text('Start', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _handleClaimAndStart(task),
                  ),
                if (!task.isTakenByOther(_currentUserId, _currentUserName, isAdmin: _isAdmin))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.update_rounded, size: 14),
                    label: const Text('Status', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _showStatusUpdateDialog(task),
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.history_rounded, size: 14),
                  label: const Text('Log', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => _showTaskWorkLog(task),
                ),
                if (_isAdmin && !task.isCompleted)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.swap_horiz_rounded, size: 14),
                    label: Text(task.isUnassigned ? 'Assign' : 'Reassign', style: const TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _showReassignDialog(task),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
