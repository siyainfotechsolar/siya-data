import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/push_notification_service.dart';
import '../services/supabase_service.dart';
import '../utils/back_navigation_helper.dart';
import 'login_screen.dart';
import 'pm_inverter_form_mobile_screen.dart';

class PmInverterUploadScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<PmCompletedInstallationItem>? initialItemsForTesting;
  final String? initialCustomerId;
  final bool isDedicatedLogin;

  const PmInverterUploadScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialItemsForTesting,
    this.initialCustomerId,
    this.isDedicatedLogin = false,
  });

  @override
  State<PmInverterUploadScreen> createState() => _PmInverterUploadScreenState();
}

class _PmInverterUploadScreenState extends State<PmInverterUploadScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  final DateFormat _df = DateFormat('dd/MM/yyyy');

  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;
  List<PmCompletedInstallationItem> _items = [];
  List<String> _manufacturers = List<String>.of(PmInverterManufacturer.defaultList);
  String _query = '';
  bool _didAutoOpenInitialCustomer = false;
  DateTime? _lastBackPressTime;
  RealtimeChannel? _rtChannel;

  PmInverterRepository get _repo => PmInverterRepository(SupabaseService.client);

  bool get _isAdmin {
    final r = widget.userRole.toLowerCase();
    return r == 'admin' || r == 'super_admin' || r == 'owner';
  }

  bool get _isSubVendor {
    final r = widget.userRole.toLowerCase();
    return r == 'sub_vendor' || r == 'vendor';
  }

  bool get _isInverterCollector =>
      UserRole.isInverterCollector(widget.userRole);

  bool get _showDedicatedShell => widget.isDedicatedLogin;

  bool get _canEdit {
    final r = widget.userRole.toLowerCase();
    if (_isAdmin || _isSubVendor) return true;
    final perms = widget.userProfile?['permissions'];
    if (_isInverterCollector) {
      final map = perms is Map<String, dynamic>
          ? perms
          : (perms is Map ? Map<String, dynamic>.from(perms) : null);
      return UserRole.hasDataCollectorModuleAccess(
        map,
        'pm_inverter',
        requireEdit: true,
      );
    }
    if (r == 'sales' || r == 'sales_person' || r == 'viewer') {
      return false;
    }
    if (perms is Map) {
      for (final key in const ['pm_inverter', 'pm_surya_ghar', 'installation']) {
        final list = perms[key];
        if (list is List &&
            (list.contains('*') ||
                list.contains('edit') ||
                list.contains('create') ||
                list.contains('update'))) {
          return true;
        }
      }
      return false;
    }
    return r == 'staff' || r == 'office_staff' || r == 'manager' || r == 'operator';
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialItemsForTesting != null) {
      _items = List<PmCompletedInstallationItem>.of(widget.initialItemsForTesting!);
      _isLoading = false;
      return;
    }
    _loadAll();
    try {
      _rtChannel = _repo.subscribeToInverterUpdates(() {
        if (mounted) _loadAll(silent: true);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _rtChannel?.unsubscribe();
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _repo.fetchCompletedInstallationsWithInverterData(forSubVendor: _isSubVendor),
        _repo.fetchManufacturers(),
      ]);
      if (mounted) {
        final loadedItems = results[0] as List<PmCompletedInstallationItem>;
        setState(() {
          _items = loadedItems;
          _manufacturers = results[1] as List<String>;
          _isLoading = false;
        });
        _maybeOpenInitialCustomer(loadedItems);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _openForm([PmCompletedInstallationItem? customer]) async {
    final summary = PmInverterEngine.computeDashboardSummary(_items);
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PmInverterFormMobileScreen(
          initialCustomer: customer,
          pendingCustomers: summary.pendingList,
          initialManufacturers: _manufacturers,
          isAdmin: _isAdmin,
        ),
      ),
    );
    if (saved == true) _loadAll();
  }

  void _maybeOpenInitialCustomer(List<PmCompletedInstallationItem> loadedItems) {
    final targetId = widget.initialCustomerId?.trim() ?? '';
    if (targetId.isEmpty || _didAutoOpenInitialCustomer || !_canEdit) return;
    final match = loadedItems.where((e) => e.customerId == targetId).firstOrNull;
    if (match == null) return;
    _didAutoOpenInitialCustomer = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openForm(match);
    });
  }

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out of SIYA ONE?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await PushNotificationService.deactivateOnLogout();
    } catch (_) {}
    await SupabaseService.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MobileLoginScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _exportExcel() async {
    if (_isExporting || _items.isEmpty) return;
    setState(() => _isExporting = true);
    try {
      final urlMap = widget.initialItemsForTesting != null
          ? const <String, String>{}
          : await _repo.resolveAllSignedUrls(_items);
      final bytes = PmInverterEngine.buildInverterExcelBytes(
        _items,
        includePending: true,
        signedPhotoUrlByCustomerId: urlMap,
      );
      final fileName =
          'SIYA_ONE_Inverter_Data_${DateTime.now().millisecondsSinceEpoch}.xlsx';
      await MobilePmSuryaGharService.exportAndShareBytes(
        bytes: bytes,
        fileName: fileName,
        subject: 'SIYA ONE - PM Surya Ghar Inverter Data Excel',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Excel export failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _showPhotoDialog(PmCompletedInstallationItem item) async {
    final inv = item.inverterRecord;
    if (inv == null) return;
    String? url = inv.photoFileUrl;
    try {
      url = await _repo.resolvePhotoSignedUrl(inv) ?? url;
    } catch (_) {}
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(item.customerName, style: const TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (url != null && url.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  url,
                  height: 240,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Text('Unable to load photo.'),
                ),
              ),
            const SizedBox(height: 10),
            Text('Manufacturer: ${inv.manufacturerName}'),
            Text('Serial Number: ${inv.serialNumber}'),
            Text('Consumer No: ${item.normalizedConsumerNo}'),
            Text('Village: ${item.displayVillage}'),
            if (inv.uploadedByName != null && inv.uploadedByName!.trim().isNotEmpty)
              Text('Uploaded By: ${inv.uploadedByName}'),
          ],
        ),
        actions: [
          if (_canEdit)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _openForm(item);
              },
              child: const Text('Edit'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final summary = PmInverterEngine.computeDashboardSummary(_items);
    final pendingFiltered = PmInverterEngine.searchItems(summary.pendingList, _query);
    final updatedFiltered = PmInverterEngine.searchItems(summary.updatedList, _query);

    final scaffold = Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !_showDedicatedShell,
        title: Text(
          _isSubVendor
              ? 'My Inverter Data Upload'
              : (_showDedicatedShell ? 'SIYA ONE — Inverter Data' : 'Inverter Data Upload'),
        ),
        actions: [
          IconButton(
            tooltip: 'Download Excel',
            onPressed: _isExporting || _items.isEmpty ? null : _exportExcel,
            icon: _isExporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (_showDedicatedShell)
            IconButton(
              tooltip: 'Sign Out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
      floatingActionButton: _canEdit && summary.pendingList.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: const Color(0xFF0F766E),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('Upload Inverter'),
            )
          : null,
      body: Column(
        children: [
          // 3 KPI Summary Cards
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                _statBox(
                  _isSubVendor ? 'My Customers' : 'Completed Installs',
                  '${summary.totalCompletedInstallations}',
                  const Color(0xFF1D4ED8),
                ),
                const SizedBox(width: 8),
                _statBox(
                  'Inverter Updated',
                  '${summary.inverterDetailsUpdated}',
                  const Color(0xFF059669),
                  onTap: () => _tabController.animateTo(1),
                ),
                const SizedBox(width: 8),
                _statBox(
                  'Inverter Pending',
                  '${summary.inverterDetailsPending}',
                  const Color(0xFFD97706),
                  onTap: () => _tabController.animateTo(0),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search Name, Consumer No, Village, Serial...',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),

          TabBar(
            controller: _tabController,
            tabs: [
              Tab(text: 'Pending (${pendingFiltered.length})'),
              Tab(text: 'Completed (${updatedFiltered.length})'),
            ],
          ),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: const TextStyle(color: Colors.red)),
                            const SizedBox(height: 8),
                            FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildList(pendingFiltered, cs, isPending: true),
                          _buildList(updatedFiltered, cs, isPending: false),
                        ],
                      ),
          ),
        ],
      ),
    );
    if (!_showDedicatedShell) return scaffold;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        BackNavigationHelper.handleDoubleBackPress(
          context: context,
          lastBackPressTime: _lastBackPressTime,
          onTimeUpdated: (t) => _lastBackPressTime = t,
        );
      },
      child: scaffold,
    );
  }

  Widget _statBox(
    String label,
    String value,
    Color color, {
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.25)),
          ),
          child: Column(
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList(
    List<PmCompletedInstallationItem> list,
    ColorScheme cs, {
    required bool isPending,
  }) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          isPending
              ? (_isSubVendor
                  ? 'No pending customer sites found.'
                  : 'All completed installations have inverter details updated.')
              : 'No uploaded inverter records found.',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 84),
        itemCount: list.length,
        itemBuilder: (_, idx) {
          final item = list[idx];
          final inv = item.inverterRecord;
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: cs.outlineVariant),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: inv != null
                  ? () => _showPhotoDialog(item)
                  : (_canEdit ? () => _openForm(item) : null),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.customerName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (isPending
                                    ? const Color(0xFFD97706)
                                    : const Color(0xFF059669))
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isPending ? 'Pending' : 'Updated',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isPending
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF059669),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Consumer No: ${item.normalizedConsumerNo} • Village: ${item.displayVillage}'
                      '${_isSubVendor && item.installationStatus.isNotEmpty ? " • ${item.installationStatus}" : ""}',
                      style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                    ),
                    if (inv != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${inv.manufacturerName} • S/N: ${inv.serialNumber}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                      if (inv.updatedAt != null)
                        Text(
                          'Updated: ${_df.format(inv.updatedAt!.toLocal())}'
                          '${inv.uploadedByName != null && inv.uploadedByName!.trim().isNotEmpty ? " • ${inv.uploadedByName}" : ""}',
                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                        ),
                    ],
                    if (_canEdit || inv != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (inv != null)
                            TextButton.icon(
                              onPressed: () => _showPhotoDialog(item),
                              icon: const Icon(Icons.photo_outlined, size: 16),
                              label: const Text('Preview Photo'),
                            ),
                          if (_canEdit)
                            FilledButton.tonalIcon(
                              onPressed: () => _openForm(item),
                              icon: Icon(
                                isPending ? Icons.upload_rounded : Icons.edit_outlined,
                                size: 16,
                              ),
                              label: Text(isPending ? 'Upload Inverter' : 'Edit'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
