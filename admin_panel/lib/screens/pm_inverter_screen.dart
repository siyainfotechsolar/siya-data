import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import '../widgets/add_edit_user_dialog.dart';
import '../widgets/pm_inverter_form_dialog.dart';

class PmInverterScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<PmCompletedInstallationItem>? initialItemsForTesting;

  const PmInverterScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialItemsForTesting,
  });

  @override
  State<PmInverterScreen> createState() => _PmInverterScreenState();
}

class _PmInverterScreenState extends State<PmInverterScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');

  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;
  List<PmCompletedInstallationItem> _items = [];
  List<String> _manufacturers = List<String>.of(PmInverterManufacturer.defaultList);
  String _query = '';
  String _portalFilter = 'all'; // 'all', 'pending', 'done'
  final Set<String> _portalUpdatingIds = {};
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

  bool get _canEdit {
    final r = widget.userRole.toLowerCase();
    if (_isAdmin || _isSubVendor) return true;
    final perms = widget.userProfile?['permissions'];
    if (UserRole.isInverterCollector(r)) {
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
        setState(() {
          _items = results[0] as List<PmCompletedInstallationItem>;
          _manufacturers = results[1] as List<String>;
          _isLoading = false;
        });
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

  Future<void> _exportExcel() async {
    if (_isExporting) return;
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
      await PmSuryaGharService.exportBytes(
        bytes: bytes,
        fileName: fileName,
        dialogTitle: 'Download PM Surya Ghar Inverter Data Excel',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Inverter Data Excel exported successfully.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  bool _downloadingPhoto = false;

  bool get _canTickPortal {
    if (_isSubVendor) return false;
    return _isAdmin || _canEdit;
  }

  Future<void> _togglePmPortalUploaded(
    PmCompletedInstallationItem item,
    bool uploaded,
  ) async {
    final inv = item.inverterRecord;
    if (inv == null || !_canTickPortal) return;
    if (_portalUpdatingIds.contains(inv.id)) return;
    setState(() => _portalUpdatingIds.add(inv.id));
    try {
      final updatedInv = widget.initialItemsForTesting != null
          ? inv.copyWith(
              pmPortalUploaded: uploaded,
              pmPortalUploadedAt: uploaded ? DateTime.now() : null,
              clearPmPortalUploadedAt: !uploaded,
              pmPortalUploadedByName: uploaded ? 'Admin' : null,
            )
          : await _repo.setPmPortalUploaded(record: inv, uploaded: uploaded);
      if (!mounted) return;
      setState(() {
        _items = _items
            .map((e) => e.customerId == item.customerId
                ? e.copyWith(inverterRecord: updatedInv)
                : e)
            .toList();
      });
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              uploaded
                  ? 'Ticked PM Portal Done: ${item.customerName}'
                  : 'Unmarked PM Portal Done: ${item.customerName}',
            ),
            backgroundColor:
                uploaded ? const Color(0xFF059669) : const Color(0xFFD97706),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Could not update PM Portal tick: ${e.toString().replaceAll("Exception: ", "")}'),
            backgroundColor: Colors.red,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _portalUpdatingIds.remove(inv.id));
      }
    }
  }

  Future<void> _copyValue(String label, String value) async {
    final clean = value.trim();
    if (clean.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('$label copied: $clean'),
          backgroundColor: const Color(0xFF059669),
        ),
      );
  }

  Future<void> _copySerial(String serial) =>
      _copyValue('Serial Number', serial);

  Future<void> _copyConsumerNo(String consumerNo) =>
      _copyValue('Consumer Number', consumerNo);

  Future<void> _deleteInverter(PmCompletedInstallationItem item) async {
    if (!_isAdmin || item.inverterRecord == null) return;
    final inv = item.inverterRecord!;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Invalid Inverter Record?'),
        content: Text(
          'Customer: ${item.customerName} (${item.normalizedConsumerNo})\n'
          'Manufacturer: ${inv.manufacturerName}\n'
          'Serial No: ${inv.serialNumber}\n\n'
          'Are you sure you want to delete this invalid serial number? The customer will move back to Pending so a corrected photo & serial number can be uploaded.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('Delete Record'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _repo.deleteInverterRecord(customer: item, isAdmin: _isAdmin);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Deleted inverter S/N ${inv.serialNumber} for ${item.customerName}.'),
          backgroundColor: const Color(0xFF059669),
        ),
      );
      await _loadAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete failed: ${e.toString().replaceAll("Exception: ", "")}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _downloadPhoto(PmCompletedInstallationItem item) async {
    final inv = item.inverterRecord;
    if (inv == null || _downloadingPhoto) return;
    setState(() => _downloadingPhoto = true);
    try {
      final bytes = await _repo.downloadPhotoBytes(inv);
      if (bytes == null || bytes.isEmpty) {
        final url = await _repo.resolvePhotoSignedUrl(inv);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                url != null
                    ? 'Direct download unavailable; open photo preview to save.'
                    : 'Inverter photo file not found.',
              ),
              backgroundColor: Colors.orange.shade800,
            ),
          );
        }
        return;
      }
      final safeCustomer = item.customerName
          .trim()
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
      final safeSerial = inv.serialNumber
          .trim()
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
      final fileName = 'SIYA_ONE_${safeCustomer}_$safeSerial.jpg';
      await PmSuryaGharService.exportBytes(
        bytes: bytes,
        fileName: fileName,
        dialogTitle: 'Download Inverter Photo ($fileName)',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Inverter photo downloaded: $fileName'),
            backgroundColor: const Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo download failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingPhoto = false);
    }
  }

  Future<void> _openPhotoPreview(PmCompletedInstallationItem item) async {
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
        title: Text('${item.customerName} — ${inv.manufacturerName} (${inv.serialNumber})'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (url != null && url.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    url,
                    height: 340,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Unable to load JPEG preview.'),
                    ),
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No JPEG preview URL available.'),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Serial No: ${inv.serialNumber}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _copySerial(inv.serialNumber),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy Serial'),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text('Consumer No: ${item.normalizedConsumerNo} • Village: ${item.displayVillage}'),
                  ),
                  if (item.normalizedConsumerNo.trim().isNotEmpty)
                    TextButton.icon(
                      onPressed: () => _copyConsumerNo(item.normalizedConsumerNo),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy C.No'),
                    ),
                ],
              ),
              Text('Photo File: ${inv.photoFileName}'),
              if (inv.uploadedByName != null && inv.uploadedByName!.trim().isNotEmpty)
                Text('Uploaded By: ${inv.uploadedByName}'),
            ],
          ),
        ),
        actions: [
          if (_canTickPortal)
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: inv.pmPortalUploaded
                    ? const Color(0xFFD1FAE5)
                    : const Color(0xFFFEF3C7),
                foregroundColor: inv.pmPortalUploaded
                    ? const Color(0xFF065F46)
                    : const Color(0xFF92400E),
              ),
              onPressed: () {
                Navigator.pop(context);
                _togglePmPortalUploaded(item, !inv.pmPortalUploaded);
              },
              icon: Icon(
                inv.pmPortalUploaded
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 17,
              ),
              label: Text(
                inv.pmPortalUploaded ? 'PM Portal Done ✓' : 'Tick PM Portal',
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => _downloadPhoto(item),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Download Photo'),
          ),
          if (_isAdmin)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _openForm(item);
              },
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit Details'),
            ),
          if (_isAdmin)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () {
                Navigator.pop(context);
                _deleteInverter(item);
              },
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: const Text('Delete'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _openForm([PmCompletedInstallationItem? customer]) {
    final summary = PmInverterEngine.computeDashboardSummary(_items);
    PmInverterFormDialog.show(
      context,
      customer: customer,
      availableCustomers: summary.pendingList,
      initialManufacturers: _manufacturers,
      isAdmin: _isAdmin,
      onSaved: _loadAll,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final summary = PmInverterEngine.computeDashboardSummary(_items);
    final pendingFiltered = PmInverterEngine.searchItems(summary.pendingList, _query);
    final updatedBaseFiltered = PmInverterEngine.searchItems(summary.updatedList, _query);
    final portalDoneCount =
        updatedBaseFiltered.where((e) => e.inverterRecord?.pmPortalUploaded ?? false).length;
    final portalPendingCount = updatedBaseFiltered.length - portalDoneCount;
    final updatedFiltered = updatedBaseFiltered.where((e) {
      final done = e.inverterRecord?.pmPortalUploaded ?? false;
      if (_portalFilter == 'done') return done;
      if (_portalFilter == 'pending') return !done;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: cs.surface,
      body: Column(
        children: [
          // Header + Actions
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            color: cs.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.bolt_rounded, color: Color(0xFF0F766E)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isSubVendor
                                ? 'PM Surya Ghar — My Customer Inverter Data'
                                : 'PM Surya Ghar — Inverter Data Upload',
                            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'Unique Serial Validation • JPEG Sticker Photo • Excel Export',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isExporting || _items.isEmpty ? null : _exportExcel,
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text(_isExporting ? 'Exporting...' : 'Download Excel'),
                    ),
                    const SizedBox(width: 8),
                    if (_isAdmin) ...[
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) => AddEditUserDialog(
                              initialRole: UserRole.inverterData,
                              initialDepartment: 'Technical & Installation',
                              onSaved: _loadAll,
                            ),
                          );
                        },
                        icon: const Icon(Icons.person_add_outlined, size: 18),
                        label: const Text('Add Inverter Login'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (_canEdit)
                      FilledButton.icon(
                        onPressed: summary.pendingList.isEmpty ? null : () => _openForm(),
                        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                        label: const Text('Upload Inverter'),
                      ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _loadAll,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 3 Dashboard KPI Cards
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    _kpiCard(
                      _isSubVendor
                          ? 'Total My Customers'
                          : 'Total Completed Installations',
                      '${summary.totalCompletedInstallations}',
                      Icons.solar_power_rounded,
                      const Color(0xFF1D4ED8),
                    ),
                    _kpiCard(
                      'Inverter Details Updated',
                      '${summary.inverterDetailsUpdated}',
                      Icons.check_circle_outline_rounded,
                      const Color(0xFF059669),
                      onTap: () => _tabController.animateTo(1),
                    ),
                    _kpiCard(
                      'Inverter Details Pending',
                      '${summary.inverterDetailsPending}',
                      Icons.pending_actions_rounded,
                      const Color(0xFFD97706),
                      onTap: () => _tabController.animateTo(0),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                Row(
                  children: [
                    Expanded(
                      child: TabBar(
                        controller: _tabController,
                        isScrollable: true,
                        onTap: (_) => setState(() {}),
                        tabs: [
                          Tab(text: 'Pending (${pendingFiltered.length})'),
                          Tab(text: 'Completed / Updated (${updatedBaseFiltered.length})'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 280,
                      height: 38,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: 'Search name, consumer, village, serial...',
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
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ],
                ),
                if (summary.updatedList.isNotEmpty && !_isSubVendor) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'PM Surya Ghar Portal:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      ChoiceChip(
                        label: Text('All Updated (${updatedBaseFiltered.length})'),
                        selected: _portalFilter == 'all',
                        onSelected: (_) {
                          setState(() => _portalFilter = 'all');
                          _tabController.animateTo(1);
                        },
                      ),
                      ChoiceChip(
                        label: Text('Portal Pending ($portalPendingCount)'),
                        selected: _portalFilter == 'pending',
                        onSelected: (_) {
                          setState(() => _portalFilter = 'pending');
                          _tabController.animateTo(1);
                        },
                      ),
                      ChoiceChip(
                        avatar: const Icon(Icons.check_circle_rounded, size: 15, color: Color(0xFF059669)),
                        label: Text('Portal Done ✓ ($portalDoneCount)'),
                        selected: _portalFilter == 'done',
                        onSelected: (_) {
                          setState(() => _portalFilter = 'done');
                          _tabController.animateTo(1);
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, style: const TextStyle(color: Colors.red)),
                            const SizedBox(height: 10),
                            FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildList(pendingFiltered, isPending: true),
                          _buildList(updatedFiltered, isPending: false),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(
    String title,
    String value,
    IconData icon,
    Color color, {
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 245,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                  Text(
                    title,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(
    List<PmCompletedInstallationItem> list, {
    required bool isPending,
  }) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          isPending
              ? 'All completed installations have inverter details updated.'
              : 'No inverter records match your search yet.',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = list[index];
          final inv = item.inverterRecord;
          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor: (isPending
                            ? const Color(0xFFD97706)
                            : const Color(0xFF059669))
                        .withValues(alpha: 0.14),
                    child: Icon(
                      isPending ? Icons.pending_outlined : Icons.verified_outlined,
                      color: isPending
                          ? const Color(0xFFD97706)
                          : const Color(0xFF059669),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.customerName} (${item.normalizedConsumerNo})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Village: ${item.displayVillage}'
                          '${item.systemCapacity.isNotEmpty ? " • Capacity: ${item.systemCapacity}" : ""}'
                          '${item.mobile.trim().isNotEmpty ? " • Mobile: ${item.mobile.trim()}" : ""}'
                          '${item.hasSiteGps ? " • GPS: ${SiteGpsHelper.formatCoordinates(item.siteLatitude!, item.siteLongitude!)}" : " • GPS: Pending"}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.normalizedConsumerNo.trim().isNotEmpty)
                              ActionChip(
                                avatar: const Icon(Icons.copy_rounded, size: 14),
                                tooltip: 'Copy Consumer Number',
                                label: Text('C.No: ${item.normalizedConsumerNo}'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    _copyConsumerNo(item.normalizedConsumerNo),
                              ),
                            if (inv != null) ...[
                              Chip(
                                label: Text(inv.manufacturerName),
                                visualDensity: VisualDensity.compact,
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.copy_rounded, size: 14),
                                tooltip: 'Copy Inverter Serial Number',
                                label: Text('S/N: ${inv.serialNumber}'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _copySerial(inv.serialNumber),
                              ),
                              if (!_isSubVendor)
                                Chip(
                                  avatar: Icon(
                                    inv.pmPortalUploaded
                                        ? Icons.check_circle_rounded
                                        : Icons.pending_outlined,
                                    size: 14,
                                    color: inv.pmPortalUploaded
                                        ? const Color(0xFF059669)
                                        : const Color(0xFFD97706),
                                  ),
                                  backgroundColor: inv.pmPortalUploaded
                                      ? const Color(0xFFD1FAE5)
                                      : const Color(0xFFFEF3C7),
                                  label: Text(
                                    inv.pmPortalUploaded
                                        ? 'PM Portal Done ✓'
                                        : 'PM Portal Pending',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: inv.pmPortalUploaded
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF92400E),
                                    ),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                              if (inv.updatedAt != null)
                                Text(
                                  'Updated: ${_dtf.format(inv.updatedAt!.toLocal())}'
                                  '${inv.uploadedByName != null && inv.uploadedByName!.trim().isNotEmpty ? " • ${inv.uploadedByName}" : ""}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (inv != null) ...[
                              if (_canTickPortal)
                                FilterChip(
                                  selected: inv.pmPortalUploaded,
                                  showCheckmark: false,
                                  selectedColor: const Color(0xFFD1FAE5),
                                  backgroundColor: Colors.grey.shade100,
                                  avatar: _portalUpdatingIds.contains(inv.id)
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Icon(
                                          inv.pmPortalUploaded
                                              ? Icons.check_box_rounded
                                              : Icons.check_box_outline_blank_rounded,
                                          size: 17,
                                          color: inv.pmPortalUploaded
                                              ? const Color(0xFF059669)
                                              : Colors.black54,
                                        ),
                                  label: Text(
                                    inv.pmPortalUploaded
                                        ? 'PM Portal Done ✓'
                                        : 'Tick PM Portal',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: inv.pmPortalUploaded
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF0F2D69),
                                    ),
                                  ),
                                  onSelected: _portalUpdatingIds.contains(inv.id)
                                      ? null
                                      : (val) =>
                                          _togglePmPortalUploaded(item, val),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => _copySerial(inv.serialNumber),
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: const Text('Copy S/N'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _downloadPhoto(item),
                                icon: const Icon(Icons.download_rounded, size: 16),
                                label: const Text('Download Photo'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _openPhotoPreview(item),
                                icon: const Icon(Icons.image_outlined, size: 16),
                                label: const Text('Photo'),
                              ),
                            ],
                            if (_isAdmin || (_canEdit && isPending))
                              FilledButton.tonalIcon(
                                onPressed: () => _openForm(item),
                                icon: Icon(
                                  isPending
                                      ? Icons.upload_rounded
                                      : Icons.edit_outlined,
                                  size: 16,
                                ),
                                label: Text(isPending ? 'Upload' : 'Edit'),
                              ),
                            if (_isAdmin && inv != null)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.red,
                                  side: const BorderSide(color: Colors.redAccent),
                                ),
                                onPressed: () => _deleteInverter(item),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                ),
                                label: const Text('Delete'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
