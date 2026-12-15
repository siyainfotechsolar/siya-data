import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/app_notification_service.dart';
import '../services/sub_vendor_service.dart';
import '../utils/notification_router.dart';

/// Centralized Notification Centre for Android (Admin, Staff & Sub-Vendor).
///
/// - Staff & Sub-Vendors see only their authorized Notification Inbox.
/// - Admins additionally get Broadcast/Send Management and Delivery Audit Trail tabs.
class MobileNotificationCenterScreen extends StatefulWidget {
  final String userRole;
  final String? vendorId;
  final Map<String, dynamic>? permissions;
  final List<AppNotificationItem>? preloadedNotifications;
  final List<Map<String, dynamic>>? preloadedUsers;
  final List<SubVendor>? preloadedVendors;

  const MobileNotificationCenterScreen({
    super.key,
    required this.userRole,
    this.vendorId,
    this.permissions,
    this.preloadedNotifications,
    this.preloadedUsers,
    this.preloadedVendors,
  });

  @override
  State<MobileNotificationCenterScreen> createState() =>
      _MobileNotificationCenterScreenState();
}

class _MobileNotificationCenterScreenState
    extends State<MobileNotificationCenterScreen>
    with TickerProviderStateMixin {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  static const Color _red = Color(0xFFDC2626);

  bool get _isAdmin {
    final r = widget.userRole.trim().toLowerCase();
    return r == 'admin' || r == 'super_admin' || r == 'owner';
  }

  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  final DateFormat _dtFmt = DateFormat('dd MMM yyyy, hh:mm a');

  bool _loading = true;
  List<AppNotificationItem> _inbox = [];
  String _searchQuery = '';
  String _moduleFilter = 'All';
  String _readFilter = 'All'; // All, Unread, Read
  RealtimeChannel? _rtChannel;

  // Admin broadcast state
  String _targetMode = 'ALL_USERS';
  String _targetRole = 'staff';
  final Set<String> _selectedStaffIds = {};
  final Set<String> _selectedVendorIds = {};
  String _sendType = AppNotificationTypes.adminAnnouncement;
  String _sendModule = AppNotificationModules.systemAnnouncement;
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _refLabelCtrl = TextEditingController();
  bool _sending = false;
  List<Map<String, dynamic>> _staffUsers = [];
  List<SubVendor> _vendors = [];

  // Admin audit state
  List<AppNotificationItem> _auditItems = [];
  String _auditDeliveryFilter = 'All';
  String _auditRoleFilter = 'All';
  bool _loadingAudit = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _isAdmin ? 3 : 1, vsync: this);
    if (widget.preloadedNotifications != null) {
      _inbox = NotificationDeduplicator.mergeAndSort(widget.preloadedNotifications!);
      _auditItems = List.from(_inbox);
      _staffUsers = widget.preloadedUsers ?? [];
      _vendors = widget.preloadedVendors ?? [];
      _loading = false;
    } else {
      _loadInbox();
      if (_isAdmin) _loadAdminData();
      _rtChannel = AppNotificationService.subscribeMyNotifications(
        vendorId: widget.vendorId,
        onChanged: () {
          if (mounted) _loadInbox(silent: true);
        },
      );
    }
  }

  @override
  void didUpdateWidget(covariant MobileNotificationCenterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final targetLength = _isAdmin ? 3 : 1;
    if (_tabController.length != targetLength) {
      final oldController = _tabController;
      _tabController = TabController(length: targetLength, vsync: this);
      oldController.dispose();
    }
    if (widget.preloadedNotifications != null) {
      _inbox = NotificationDeduplicator.mergeAndSort(widget.preloadedNotifications!);
      _auditItems = List.from(_inbox);
      _staffUsers = widget.preloadedUsers ?? _staffUsers;
      _vendors = widget.preloadedVendors ?? _vendors;
      _loading = false;
    } else if (_isAdmin && oldWidget.userRole != widget.userRole) {
      _loadAdminData();
    }
  }

  @override
  void dispose() {
    _rtChannel?.unsubscribe();
    _tabController.dispose();
    _searchCtrl.dispose();
    _titleCtrl.dispose();
    _msgCtrl.dispose();
    _refLabelCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInbox({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final items = await AppNotificationService.fetchMyNotifications(
      vendorId: widget.vendorId,
    );
    if (mounted) {
      setState(() {
        _inbox = items;
        _loading = false;
      });
    }
  }

  Future<void> _loadAdminData() async {
    setState(() => _loadingAudit = true);
    final results = await Future.wait([
      AppNotificationService.adminFetchSelectableUsers(),
      SubVendorService.fetchAllVendors(),
      AppNotificationService.adminFetchAuditHistory(
        roleFilter: _auditRoleFilter,
        deliveryStatusFilter: _auditDeliveryFilter,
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

  List<AppNotificationItem> get _filteredInbox {
    final q = _searchQuery.trim().toLowerCase();
    return _inbox.where((n) {
      if (_moduleFilter != 'All' && n.moduleName != _moduleFilter) return false;
      if (_readFilter == 'Unread' && n.isRead) return false;
      if (_readFilter == 'Read' && !n.isRead) return false;
      if (q.isEmpty) return true;
      final hay = [
        n.title,
        n.message,
        AppNotificationModules.label(n.moduleName),
        n.senderName,
        n.referenceLabel ?? '',
        n.referenceId ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _handleMarkAllRead() async {
    await AppNotificationService.markAllRead(vendorId: widget.vendorId);
    if (widget.preloadedNotifications != null) {
      setState(() {
        _inbox = _inbox
            .map((e) => e.copyWith(isRead: true, readAt: DateTime.now()))
            .toList();
      });
    } else {
      await _loadInbox(silent: true);
    }
  }

  Future<void> _handleSendBroadcast() async {
    if (_titleCtrl.text.trim().isEmpty || _msgCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Title and message are required.')),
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
        message: _msgCtrl.text,
        referenceLabel: _refLabelCtrl.text.trim().isEmpty ? null : _refLabelCtrl.text.trim(),
      );
      if (!mounted) return;
      _titleCtrl.clear();
      _msgCtrl.clear();
      _refLabelCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sent to $count recipient(s) with audit trail.'),
          backgroundColor: _green,
        ),
      );
      await _loadAdminData();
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
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: Text(
          unread > 0 ? 'Notifications ($unread unread)' : 'Notification Centre',
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (unread > 0)
            TextButton.icon(
              onPressed: _handleMarkAllRead,
              icon: const Icon(Icons.done_all, size: 17, color: Colors.white),
              label: const Text('Mark All', style: TextStyle(color: Colors.white, fontSize: 12)),
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _loadInbox();
              if (_isAdmin) _loadAdminData();
            },
          ),
        ],
        bottom: _isAdmin
            ? TabBar(
                controller: _tabController,
                indicatorColor: Colors.amber,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                tabs: const [
                  Tab(icon: Icon(Icons.inbox_outlined, size: 17), text: 'Inbox'),
                  Tab(icon: Icon(Icons.campaign_outlined, size: 17), text: 'Send'),
                  Tab(icon: Icon(Icons.fact_check_outlined, size: 17), text: 'Audit'),
                ],
              )
            : null,
      ),
      body: _isAdmin
          ? TabBarView(
              controller: _tabController,
              children: [
                _buildInboxTab(),
                _buildAdminSendTab(),
                _buildAdminAuditTab(),
              ],
            )
          : _buildInboxTab(),
    );
  }

  Widget _buildInboxTab() {
    final items = _filteredInbox;
    final availableModules = _inbox.map((e) => e.moduleName).toSet().toList()..sort();

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search title, message, consumer, ref ID, sender...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: availableModules.contains(_moduleFilter) ? _moduleFilter : 'All',
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Module',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: 'All', child: Text('All Modules')),
                        ...availableModules.map((m) => DropdownMenuItem(
                              value: m,
                              child: Text(AppNotificationModules.label(m), overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => setState(() => _moduleFilter = v ?? 'All'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('All'),
                    selected: _readFilter == 'All',
                    onSelected: (_) => setState(() => _readFilter = 'All'),
                  ),
                  const SizedBox(width: 4),
                  ChoiceChip(
                    label: const Text('Unread'),
                    selected: _readFilter == 'Unread',
                    onSelected: (_) => setState(() => _readFilter = 'Unread'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? const Center(child: Text('No notifications match the selected filters.'))
                  : RefreshIndicator(
                      onRefresh: () => _loadInbox(),
                      child: ListView.builder(
                        padding: const EdgeInsets.all(10),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final n = items[i];
                          return _buildNotificationCard(n);
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildNotificationCard(AppNotificationItem n) {
    final typeColor = _colorForType(n.notificationType);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: n.isRead ? Colors.white : const Color(0xFFEFF6FF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: n.isRead ? const Color(0xFFE2E8F0) : _navy.withValues(alpha: 0.3)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          if (widget.preloadedNotifications != null) {
            setState(() {
              final idx = _inbox.indexWhere((e) => e.id == n.id);
              if (idx >= 0) {
                _inbox[idx] = n.copyWith(isRead: true, readAt: DateTime.now());
              }
            });
          } else {
            await MobileNotificationRouter.openNotificationItem(
              context,
              n,
              role: widget.userRole,
              permissions: widget.permissions,
            );
            await _loadInbox(silent: true);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: typeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      AppNotificationTypes.label(n.notificationType),
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: typeColor),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      AppNotificationModules.label(n.moduleName),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (!n.isRead)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: _navy, shape: BoxShape.circle),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                n.title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: n.isRead ? FontWeight.w600 : FontWeight.bold,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 3),
              Text(n.message, style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E293B))),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                children: [
                  Text('From: ${n.senderName}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  if (n.referenceLabel != null && n.referenceLabel!.isNotEmpty)
                    Text('Ref: ${n.referenceLabel}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _navy)),
                  Text(_dtFmt.format(n.createdAt.toLocal()), style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAdminSendTab() {
    final staffList = _staffUsers.where((u) {
      final r = (u['role'] ?? '').toString().toLowerCase();
      return r != 'sub_vendor' && r != 'vendor';
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        DropdownButtonFormField<String>(
          initialValue: _targetMode,
          decoration: const InputDecoration(labelText: 'Target Audience', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'ALL_USERS', child: Text('All Users (Staff + Sub-Vendors)')),
            DropdownMenuItem(value: 'ROLE', child: Text('By Role (Admin / Staff / Sub-Vendor)')),
            DropdownMenuItem(value: 'SELECTED_STAFF', child: Text('Selected Staff Members')),
            DropdownMenuItem(value: 'SELECTED_VENDORS', child: Text('Selected Sub-Vendors')),
            DropdownMenuItem(value: 'INDIVIDUAL', child: Text('Individual User(s)')),
          ],
          onChanged: (v) => setState(() => _targetMode = v ?? 'ALL_USERS'),
        ),
        if (_targetMode == 'ROLE') ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _targetRole,
            decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'staff', child: Text('All Staff')),
              DropdownMenuItem(value: 'sub_vendor', child: Text('All Sub-Vendors')),
              DropdownMenuItem(value: 'admin', child: Text('All Admins')),
            ],
            onChanged: (v) => setState(() => _targetRole = v ?? 'staff'),
          ),
        ],
        if (_targetMode == 'SELECTED_STAFF' || _targetMode == 'INDIVIDUAL') ...[
          const SizedBox(height: 10),
          const Text('Select Staff / Admins:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
          ...staffList.take(25).map((u) {
            final uid = u['id'].toString();
            final label = '${u['full_name'] ?? u['email']} (${u['role']})';
            return CheckboxListTile(
              dense: true,
              value: _selectedStaffIds.contains(uid),
              title: Text(label, style: const TextStyle(fontSize: 12.5)),
              onChanged: (val) => setState(() {
                if (val == true) {
                  _selectedStaffIds.add(uid);
                } else {
                  _selectedStaffIds.remove(uid);
                }
              }),
            );
          }),
        ],
        if (_targetMode == 'SELECTED_VENDORS' || _targetMode == 'INDIVIDUAL') ...[
          const SizedBox(height: 10),
          const Text('Select Sub-Vendors:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
          ..._vendors.take(25).map((v) => CheckboxListTile(
                dense: true,
                value: _selectedVendorIds.contains(v.id),
                title: Text('${v.name} (${v.vendorCode})', style: const TextStyle(fontSize: 12.5)),
                onChanged: (val) => setState(() {
                  if (val == true) {
                    _selectedVendorIds.add(v.id);
                  } else {
                    _selectedVendorIds.remove(v.id);
                  }
                }),
              )),
        ],
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _sendModule,
          decoration: const InputDecoration(labelText: 'Module', border: OutlineInputBorder()),
          items: AppNotificationModules.all
              .map((m) => DropdownMenuItem(value: m, child: Text(AppNotificationModules.label(m))))
              .toList(),
          onChanged: (v) => setState(() => _sendModule = v ?? AppNotificationModules.systemAnnouncement),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _sendType,
          decoration: const InputDecoration(labelText: 'Notification Type', border: OutlineInputBorder()),
          items: AppNotificationTypes.all
              .map((t) => DropdownMenuItem(value: t, child: Text(AppNotificationTypes.label(t))))
              .toList(),
          onChanged: (v) => setState(() => _sendType = v ?? AppNotificationTypes.adminAnnouncement),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _msgCtrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Message (in-app detail)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _refLabelCtrl,
          decoration: const InputDecoration(
            labelText: 'Reference / Consumer / Voucher No (Optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
            icon: const Icon(Icons.send_rounded),
            label: Text(_sending ? 'Sending...' : 'Send Notification + Push Alert'),
            onPressed: _sending ? null : _handleSendBroadcast,
          ),
        ),
      ],
    );
  }

  Widget _buildAdminAuditTab() {
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _auditRoleFilter,
                  decoration: const InputDecoration(labelText: 'Role', isDense: true, border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Roles')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                    DropdownMenuItem(value: 'staff', child: Text('Staff')),
                    DropdownMenuItem(value: 'sub_vendor', child: Text('Sub-Vendor')),
                  ],
                  onChanged: (v) {
                    setState(() => _auditRoleFilter = v ?? 'All');
                    _loadAdminData();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _auditDeliveryFilter,
                  decoration: const InputDecoration(labelText: 'Delivery', isDense: true, border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All')),
                    DropdownMenuItem(value: 'sent', child: Text('Sent')),
                    DropdownMenuItem(value: 'pending_push', child: Text('Pending Push')),
                    DropdownMenuItem(value: 'retrying', child: Text('Retrying')),
                    DropdownMenuItem(value: 'failed', child: Text('Failed')),
                    DropdownMenuItem(value: 'in_app_only', child: Text('In-App Only')),
                  ],
                  onChanged: (v) {
                    setState(() => _auditDeliveryFilter = v ?? 'All');
                    _loadAdminData();
                  },
                ),
              ),
              IconButton(
                tooltip: 'Retry Failed Pushes',
                icon: const Icon(Icons.replay_circle_filled, color: _navy),
                onPressed: () async {
                  final retried = await AppNotificationService.adminRetryFailedPush();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Queued $retried failed push(es) for retry.')),
                    );
                    _loadAdminData();
                  }
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingAudit
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: _auditItems.length,
                  itemBuilder: (_, i) {
                    final a = _auditItems[i];
                    final statusColor = a.deliveryStatus == 'sent' || a.deliveryStatus == 'delivered'
                        ? _green
                        : a.deliveryStatus == 'failed'
                            ? _red
                            : _amber;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${a.title} (${a.recipientRole})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text(
                          '${AppNotificationModules.label(a.moduleName)} • By ${a.senderName}\n'
                          'Delivery: ${a.deliveryStatus} (attempts: ${a.pushAttempts}) • Read: ${a.isRead ? 'Yes' : 'No'}'
                          '${a.lastError != null ? '\nError: ${a.lastError}' : ''}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        isThreeLine: true,
                        trailing: Icon(Icons.circle, size: 12, color: statusColor),
                        onTap: () => _showDeliveryLogsSheet(a),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showDeliveryLogsSheet(AppNotificationItem item) async {
    final logs = await AppNotificationService.adminFetchDeliveryLogs(item.id);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Audit: ${item.title}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy)),
            const SizedBox(height: 6),
            Text('ID: ${item.id}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
            Text('Delivery: ${item.deliveryStatus} • Read: ${item.isRead ? (item.readAt != null ? _dtFmt.format(item.readAt!.toLocal()) : 'Yes') : 'Unread'}'),
            const Divider(),
            if (logs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No FCM push attempts logged yet.'),
              )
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
    );
  }

  Color _colorForType(String type) {
    switch (type) {
      case AppNotificationTypes.paymentReceived:
        return _green;
      case AppNotificationTypes.paymentPending:
      case AppNotificationTypes.importantAlert:
        return _red;
      case AppNotificationTypes.materialDispatched:
      case AppNotificationTypes.siteAssigned:
        return _amber;
      default:
        return _navy;
    }
  }
}
