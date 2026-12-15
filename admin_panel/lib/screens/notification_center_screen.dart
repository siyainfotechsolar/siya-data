import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/app_notification_service.dart';
import '../services/sub_vendor_service.dart';

/// Centralized Notification Centre, Admin Notification Management & Audit Trail for Admin Web Panel.
class AdminNotificationCenterScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? permissions;
  final void Function(String moduleName)? onNavigateToModule;
  final VoidCallback? onUnreadChanged;
  final List<AppNotificationItem>? preloadedNotifications;
  final List<Map<String, dynamic>>? preloadedUsers;
  final List<SubVendor>? preloadedVendors;

  const AdminNotificationCenterScreen({
    super.key,
    required this.userRole,
    this.permissions,
    this.onNavigateToModule,
    this.onUnreadChanged,
    this.preloadedNotifications,
    this.preloadedUsers,
    this.preloadedVendors,
  });

  @override
  State<AdminNotificationCenterScreen> createState() =>
      _AdminNotificationCenterScreenState();
}

class _AdminNotificationCenterScreenState
    extends State<AdminNotificationCenterScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  static const Color _red = Color(0xFFDC2626);

  bool get _isAdmin {
    final r = widget.userRole.trim().toLowerCase();
    return r == 'admin' || r == 'super_admin' || r == 'owner';
  }

  late TabController _tabController;
  final DateFormat _dtFmt = DateFormat('dd MMM yyyy, hh:mm a');
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loadingInbox = true;
  List<AppNotificationItem> _inbox = [];
  String _searchQuery = '';
  String _moduleFilter = 'All';
  String _typeFilter = 'All';
  String _readFilter = 'All';
  RealtimeChannel? _rtChannel;

  // Admin Send / Broadcast state
  String _targetMode = 'ALL_USERS';
  String _targetRole = 'staff';
  final Set<String> _selectedStaffIds = {};
  final Set<String> _selectedVendorIds = {};
  String _sendModule = AppNotificationModules.systemAnnouncement;
  String _sendType = AppNotificationTypes.adminAnnouncement;
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _messageCtrl = TextEditingController();
  final TextEditingController _refLabelCtrl = TextEditingController();
  bool _sending = false;
  List<Map<String, dynamic>> _staffUsers = [];
  List<SubVendor> _vendors = [];

  // Audit Trail state
  bool _loadingAudit = false;
  List<AppNotificationItem> _auditItems = [];
  String _auditRoleFilter = 'All';
  String _auditModuleFilter = 'All';
  String _auditDeliveryFilter = 'All';
  String _auditReadFilter = 'All';
  DateTime? _auditFromDate;
  DateTime? _auditToDate;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _isAdmin ? 3 : 1, vsync: this);
    if (widget.preloadedNotifications != null) {
      _inbox = NotificationDeduplicator.mergeAndSort(widget.preloadedNotifications!);
      _auditItems = List.from(_inbox);
      _staffUsers = widget.preloadedUsers ?? [];
      _vendors = widget.preloadedVendors ?? [];
      _loadingInbox = false;
    } else {
      _loadInbox();
      if (_isAdmin) {
        _loadDirectoryAndAudit();
      }
      _rtChannel = AppNotificationService.subscribeMyNotifications(
        onChanged: () {
          if (mounted) {
            _loadInbox(silent: true);
            if (_isAdmin) _loadAuditOnly();
          }
        },
      );
    }
  }

  @override
  void dispose() {
    _rtChannel?.unsubscribe();
    _tabController.dispose();
    _searchCtrl.dispose();
    _titleCtrl.dispose();
    _messageCtrl.dispose();
    _refLabelCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInbox({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loadingInbox = true);
    final items = await AppNotificationService.fetchMyNotifications();
    if (mounted) {
      setState(() {
        _inbox = items;
        _loadingInbox = false;
      });
      widget.onUnreadChanged?.call();
    }
  }

  Future<void> _loadDirectoryAndAudit() async {
    setState(() => _loadingAudit = true);
    final results = await Future.wait([
      AppNotificationService.adminFetchSelectableUsers(),
      SubVendorService.fetchAllVendors(),
      AppNotificationService.adminFetchAuditHistory(
        roleFilter: _auditRoleFilter,
        moduleFilter: _auditModuleFilter,
        deliveryStatusFilter: _auditDeliveryFilter,
        fromDate: _auditFromDate,
        toDate: _auditToDate,
      ),
    ]);
    if (mounted) {
      setState(() {
        _staffUsers = results[0] as List<Map<String, dynamic>>;
        _vendors = results[1] as List<SubVendor>;
        _auditItems = results[2] as List<AppNotificationItem>;
        _loadingAudit = false;
      });
    }
  }

  Future<void> _loadAuditOnly() async {
    setState(() => _loadingAudit = true);
    final items = await AppNotificationService.adminFetchAuditHistory(
      roleFilter: _auditRoleFilter,
      moduleFilter: _auditModuleFilter,
      deliveryStatusFilter: _auditDeliveryFilter,
      fromDate: _auditFromDate,
      toDate: _auditToDate,
    );
    if (mounted) {
      setState(() {
        _auditItems = items;
        _loadingAudit = false;
      });
    }
  }

  List<AppNotificationItem> get _filteredInbox {
    final q = _searchQuery.trim().toLowerCase();
    return _inbox.where((n) {
      if (_moduleFilter != 'All' && n.moduleName != _moduleFilter) return false;
      if (_typeFilter != 'All' && n.notificationType != _typeFilter) return false;
      if (_readFilter == 'Unread' && n.isRead) return false;
      if (_readFilter == 'Read' && !n.isRead) return false;
      if (q.isEmpty) return true;
      final hay = [
        n.title,
        n.message,
        AppNotificationModules.label(n.moduleName),
        AppNotificationTypes.label(n.notificationType),
        n.senderName,
        n.referenceLabel ?? '',
        n.referenceId ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _handleSend() async {
    if (_titleCtrl.text.trim().isEmpty || _messageCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter both Title and Message.')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final count = await AppNotificationService.adminSendNotification(
        targetMode: _targetMode,
        targetRole: _targetMode == 'ROLE' ? _targetRole : null,
        staffUserIds: (_targetMode == 'SELECTED_STAFF' || _targetMode == 'INDIVIDUAL')
            ? _selectedStaffIds.toList()
            : null,
        vendorIds: (_targetMode == 'SELECTED_VENDORS' || _targetMode == 'INDIVIDUAL')
            ? _selectedVendorIds.toList()
            : null,
        notificationType: _sendType,
        moduleName: _sendModule,
        title: _titleCtrl.text,
        message: _messageCtrl.text,
        referenceLabel: _refLabelCtrl.text.trim().isEmpty ? null : _refLabelCtrl.text.trim(),
      );
      if (!mounted) return;
      _titleCtrl.clear();
      _messageCtrl.clear();
      _refLabelCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Notification queued/sent to $count recipient(s).'),
          backgroundColor: _green,
        ),
      );
      await _loadAuditOnly();
      await _loadInbox(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Send failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = _inbox.where((n) => !n.isRead).length;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: _navy),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          unread > 0
                              ? 'Notification Centre ($unread Unread)'
                              : 'Notification Centre',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: _navy,
                          ),
                        ),
                        const Text(
                          'Centralized role-based notifications, FCM push alerts & delivery audit trail',
                          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  if (unread > 0)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.done_all, size: 16),
                      label: const Text('Mark All Read'),
                      onPressed: () async {
                        await AppNotificationService.markAllRead();
                        if (widget.preloadedNotifications != null) {
                          setState(() {
                            _inbox = _inbox
                                .map((e) => e.copyWith(isRead: true, readAt: DateTime.now()))
                                .toList();
                          });
                        } else {
                          await _loadInbox(silent: true);
                        }
                      },
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Refresh Notifications',
                    icon: const Icon(Icons.refresh, color: _navy),
                    onPressed: () {
                      _loadInbox();
                      if (_isAdmin) _loadAuditOnly();
                    },
                  ),
                ],
              ),
              if (_isAdmin) ...[
                const SizedBox(height: 8),
                TabBar(
                  controller: _tabController,
                  labelColor: _navy,
                  unselectedLabelColor: const Color(0xFF64748B),
                  indicatorColor: _navy,
                  tabs: const [
                    Tab(icon: Icon(Icons.inbox_outlined, size: 17), text: 'My Notification Inbox'),
                    Tab(icon: Icon(Icons.campaign_outlined, size: 17), text: 'Send & Broadcast'),
                    Tab(icon: Icon(Icons.fact_check_outlined, size: 17), text: 'Audit Trail & Delivery'),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _isAdmin
              ? TabBarView(
                  controller: _tabController,
                  children: [
                    _buildInboxTab(),
                    _buildSendTab(),
                    _buildAuditTab(),
                  ],
                )
              : _buildInboxTab(),
        ),
      ],
    );
  }

  Widget _buildInboxTab() {
    final items = _filteredInbox;
    final modules = _inbox.map((e) => e.moduleName).toSet().toList()..sort();

    return Column(
      children: [
        Container(
          color: const Color(0xFFF8FAFC),
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search title, consumer, ref ID, sender...',
                    prefixIcon: const Icon(Icons.search, size: 16),
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 15),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  initialValue: modules.contains(_moduleFilter) ? _moduleFilter : 'All',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Module',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: 'All', child: Text('All Modules')),
                    ...modules.map((m) => DropdownMenuItem(
                          value: m,
                          child: Text(AppNotificationModules.label(m), overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (v) => setState(() => _moduleFilter = v ?? 'All'),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  initialValue: _typeFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Type',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: 'All', child: Text('All Types')),
                    ...AppNotificationTypes.all.map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(AppNotificationTypes.label(t), overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (v) => setState(() => _typeFilter = v ?? 'All'),
                ),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'All', label: Text('All')),
                  ButtonSegment(value: 'Unread', label: Text('Unread')),
                  ButtonSegment(value: 'Read', label: Text('Read')),
                ],
                selected: {_readFilter},
                onSelectionChanged: (v) => setState(() => _readFilter = v.first),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingInbox
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? const Center(child: Text('No notifications found.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final n = items[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          color: n.isRead ? Colors.white : const Color(0xFFEFF6FF),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: n.isRead ? const Color(0xFFE2E8F0) : _navy.withValues(alpha: 0.35),
                            ),
                          ),
                          child: ListTile(
                            onTap: () async {
                              if (!n.isRead) {
                                await AppNotificationService.markRead(n);
                                if (widget.preloadedNotifications != null) {
                                  setState(() {
                                    final idx = _inbox.indexWhere((e) => e.id == n.id);
                                    if (idx >= 0) {
                                      _inbox[idx] = n.copyWith(isRead: true, readAt: DateTime.now());
                                    }
                                  });
                                } else {
                                  await _loadInbox(silent: true);
                                }
                              }
                              if (mounted &&
                                  NotificationPermissionHelper.canAccess(
                                    role: widget.userRole,
                                    moduleName: n.moduleName,
                                    permissions: widget.permissions,
                                  )) {
                                widget.onNavigateToModule?.call(n.moduleName);
                              }
                            },
                            leading: CircleAvatar(
                              backgroundColor: (n.isRead ? Colors.grey : _navy).withValues(alpha: 0.12),
                              child: Icon(
                                n.isRead ? Icons.notifications_none : Icons.notifications_active,
                                color: n.isRead ? Colors.grey : _navy,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    n.title,
                                    style: TextStyle(
                                      fontWeight: n.isRead ? FontWeight.w600 : FontWeight.bold,
                                      color: _navy,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _navy.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    AppNotificationModules.label(n.moduleName),
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _navy),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              '${n.message}\n'
                              'Sender: ${n.senderName}'
                              '${n.referenceLabel != null && n.referenceLabel!.isNotEmpty ? ' • Ref: ${n.referenceLabel}' : ''}'
                              ' • ${_dtFmt.format(n.createdAt.toLocal())}',
                            ),
                            isThreeLine: true,
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildSendTab() {
    final staffList = _staffUsers.where((u) {
      final r = (u['role'] ?? '').toString().toLowerCase();
      return r != 'sub_vendor' && r != 'vendor';
    }).toList();

    final preview = NotificationPrivacyHelper.buildSafePushPreview(
      moduleName: _sendModule,
      notificationType: _sendType,
      referenceLabel: _refLabelCtrl.text.trim().isEmpty ? null : _refLabelCtrl.text.trim(),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Send Organization / Role / Individual Notification',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _navy),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _targetMode,
                    decoration: const InputDecoration(labelText: 'Target Audience', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'ALL_USERS', child: Text('All Users (Staff + Sub-Vendors)')),
                      DropdownMenuItem(value: 'ROLE', child: Text('Role-wise Announcement')),
                      DropdownMenuItem(value: 'SELECTED_STAFF', child: Text('Selected Staff')),
                      DropdownMenuItem(value: 'SELECTED_VENDORS', child: Text('Selected Sub-Vendors')),
                      DropdownMenuItem(value: 'INDIVIDUAL', child: Text('Individual Message(s)')),
                    ],
                    onChanged: (v) => setState(() => _targetMode = v ?? 'ALL_USERS'),
                  ),
                  if (_targetMode == 'ROLE') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _targetRole,
                      decoration: const InputDecoration(labelText: 'Target Role', border: OutlineInputBorder()),
                      items: const [
                        DropdownMenuItem(value: 'staff', child: Text('All Staff')),
                        DropdownMenuItem(value: 'sub_vendor', child: Text('All Sub-Vendors')),
                        DropdownMenuItem(value: 'admin', child: Text('All Admins')),
                      ],
                      onChanged: (v) => setState(() => _targetRole = v ?? 'staff'),
                    ),
                  ],
                  if (_targetMode == 'SELECTED_STAFF' || _targetMode == 'INDIVIDUAL') ...[
                    const SizedBox(height: 12),
                    const Text('Select Staff / Admins:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: staffList.map((u) {
                        final uid = u['id'].toString();
                        final selected = _selectedStaffIds.contains(uid);
                        return FilterChip(
                          label: Text('${u['full_name'] ?? u['email']} (${u['role']})'),
                          selected: selected,
                          onSelected: (v) => setState(() {
                            if (v) {
                              _selectedStaffIds.add(uid);
                            } else {
                              _selectedStaffIds.remove(uid);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                  if (_targetMode == 'SELECTED_VENDORS' || _targetMode == 'INDIVIDUAL') ...[
                    const SizedBox(height: 12),
                    const Text('Select Sub-Vendors:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _vendors.map((v) {
                        final selected = _selectedVendorIds.contains(v.id);
                        return FilterChip(
                          label: Text('${v.name} (${v.vendorCode})'),
                          selected: selected,
                          onSelected: (sel) => setState(() {
                            if (sel) {
                              _selectedVendorIds.add(v.id);
                            } else {
                              _selectedVendorIds.remove(v.id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _sendModule,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Module', border: OutlineInputBorder()),
                          items: AppNotificationModules.all
                              .map((m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(AppNotificationModules.label(m), overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (v) => setState(() => _sendModule = v ?? AppNotificationModules.systemAnnouncement),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _sendType,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Notification Type', border: OutlineInputBorder()),
                          items: AppNotificationTypes.all
                              .map((t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(AppNotificationTypes.label(t), overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (v) => setState(() => _sendType = v ?? AppNotificationTypes.adminAnnouncement),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _titleCtrl,
                    decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _messageCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Detailed In-App Message', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _refLabelCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Related Customer / Site / Transaction Ref (Optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Privacy-Safe Lock-Screen Push Preview: "$preview"',
                      style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Color(0xFF475569)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                      icon: const Icon(Icons.send_rounded),
                      label: Text(_sending ? 'Sending...' : 'Send Notification + Dispatch Android Push'),
                      onPressed: _sending ? null : _handleSend,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAuditTab() {
    final filteredAudit = _auditItems.where((a) {
      if (_auditReadFilter == 'Read' && !a.isRead) return false;
      if (_auditReadFilter == 'Unread' && a.isRead) return false;
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          color: const Color(0xFFF8FAFC),
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  initialValue: _auditRoleFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Role', isDense: true, border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Roles', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'admin', child: Text('Admin', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'staff', child: Text('Staff', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'sub_vendor', child: Text('Sub-Vendor', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) {
                    setState(() => _auditRoleFilter = v ?? 'All');
                    _loadAuditOnly();
                  },
                ),
              ),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<String>(
                  initialValue: _auditModuleFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Module', isDense: true, border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem(value: 'All', child: Text('All Modules')),
                    ...AppNotificationModules.all.map((m) => DropdownMenuItem(
                          value: m,
                          child: Text(AppNotificationModules.label(m), overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (v) {
                    setState(() => _auditModuleFilter = v ?? 'All');
                    _loadAuditOnly();
                  },
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: _auditDeliveryFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Delivery Status', isDense: true, border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Statuses', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'sent', child: Text('Sent', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'delivered', child: Text('Delivered', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'pending_push', child: Text('Pending Push', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'retrying', child: Text('Retrying', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'failed', child: Text('Failed', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'skipped_no_token', child: Text('Skipped (No Token)', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'in_app_only', child: Text('In-App Only', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) {
                    setState(() => _auditDeliveryFilter = v ?? 'All');
                    _loadAuditOnly();
                  },
                ),
              ),
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<String>(
                  initialValue: _auditReadFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Read Status', isDense: true, border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'Unread', child: Text('Unread', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'Read', child: Text('Read', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _auditReadFilter = v ?? 'All'),
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range, size: 16),
                label: Text(_auditFromDate != null
                    ? '${DateFormat('dd/MM').format(_auditFromDate!)} - ${DateFormat('dd/MM').format(_auditToDate ?? _auditFromDate!)}'
                    : 'Date Filter'),
                onPressed: () async {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2030),
                  );
                  if (picked != null) {
                    setState(() {
                      _auditFromDate = picked.start;
                      _auditToDate = picked.end;
                    });
                    _loadAuditOnly();
                  }
                },
              ),
              if (_auditFromDate != null)
                IconButton(
                  icon: const Icon(Icons.clear, color: _red),
                  onPressed: () {
                    setState(() {
                      _auditFromDate = null;
                      _auditToDate = null;
                    });
                    _loadAuditOnly();
                  },
                ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _amber, foregroundColor: Colors.white),
                icon: const Icon(Icons.replay_circle_filled, size: 17),
                label: const Text('Retry Failed'),
                onPressed: () async {
                  final retried = await AppNotificationService.adminRetryFailedPush();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Triggered retry for $retried failed notification(s).')),
                    );
                    _loadAuditOnly();
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingAudit
              ? const Center(child: CircularProgressIndicator())
              : filteredAudit.isEmpty
                  ? const Center(child: Text('No notification audit records match filters.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: filteredAudit.length,
                      itemBuilder: (_, i) {
                        final a = filteredAudit[i];
                        final badgeColor = a.deliveryStatus == 'sent' || a.deliveryStatus == 'delivered'
                            ? _green
                            : a.deliveryStatus == 'failed'
                                ? _red
                                : _amber;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            onTap: () => _openDeliveryLogDialog(a),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${a.title} • Role: ${a.recipientRole.toUpperCase()}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${a.deliveryStatus} (${a.pushAttempts})',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: badgeColor),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              '${a.message}\n'
                              'ID: ${a.id} | Module: ${AppNotificationModules.label(a.moduleName)} | Ref: ${a.referenceLabel ?? a.referenceId ?? '—'}\n'
                              'Created by ${a.senderName} on ${_dtFmt.format(a.createdAt.toLocal())} • '
                              'Read: ${a.isRead ? (a.readAt != null ? _dtFmt.format(a.readAt!.toLocal()) : 'Yes') : 'Unread'}'
                              '${a.lastError != null ? '\nError: ${a.lastError}' : ''}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            isThreeLine: true,
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Future<void> _openDeliveryLogDialog(AppNotificationItem item) async {
    final logs = await AppNotificationService.adminFetchDeliveryLogs(item.id);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delivery Audit • ${item.title}'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Notification ID: ${item.id}', style: const TextStyle(fontSize: 12)),
              Text('Recipient Role: ${item.recipientRole} • Recipient User: ${item.recipientUserId ?? item.recipientVendorId ?? '—'}', style: const TextStyle(fontSize: 12)),
              Text('Delivery Status: ${item.deliveryStatus} • Read: ${item.isRead ? 'Yes' : 'No'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const Divider(),
              if (logs.isEmpty)
                const Text('No FCM push delivery logs recorded for this notification.')
              else
                ...logs.map((l) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('Attempt #${l.attemptNumber} • ${l.channel} • ${l.status}'),
                      subtitle: Text(l.errorMessage ?? l.providerMessageId ?? _dtFmt.format(l.createdAt.toLocal())),
                    )),
            ],
          ),
        ),
        actions: [
          if (item.deliveryStatus == 'failed')
            TextButton.icon(
              icon: const Icon(Icons.replay),
              label: const Text('Retry This Push'),
              onPressed: () async {
                Navigator.pop(ctx);
                await AppNotificationService.adminRetryFailedPush(notificationIds: [item.id]);
                _loadAuditOnly();
              },
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }
}
