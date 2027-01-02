import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import '../widgets/customer_gps_location_card.dart';

/// Admin Web Panel hub for managing all Data Collectors, Village-wise Pending
/// counts, All Collected Site Data, Collector-wise Reports, Pending & GPS Pending
/// Reports, and Excel Export.
class AdminDataCollectorHubScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final AdminCollectorReportBundle? initialBundleForTesting;

  const AdminDataCollectorHubScreen({
    super.key,
    this.userRole = 'admin',
    this.userProfile,
    this.initialBundleForTesting,
  });

  @override
  State<AdminDataCollectorHubScreen> createState() =>
      _AdminDataCollectorHubScreenState();
}

class _AdminDataCollectorHubScreenState
    extends State<AdminDataCollectorHubScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0F2D69);
  static const Color _emerald = Color(0xFF059669);
  static const Color _sky = Color(0xFF0284C7);
  static const Color _amber = Color(0xFFD97706);

  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  final DateFormat _df = DateFormat('dd/MM/yyyy');

  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;

  AdminCollectorReportBundle? _bundle;
  String _selectedVillageFilter = 'All';
  String _selectedCollectorFilter = 'All';
  String _gpsFilter = 'all'; // 'all', 'saved', 'pending'
  String _pendingSubMode = 'gps_pending'; // 'gps_pending', 'site_pending'

  DataCollectorRepository get _repo =>
      DataCollectorRepository(SupabaseService.client);
  PmInverterRepository get _invRepo =>
      PmInverterRepository(SupabaseService.client);

  bool get _isAdmin {
    final r = widget.userRole.trim().toLowerCase();
    return r == 'admin' || r == 'super_admin' || r == 'owner';
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    if (widget.initialBundleForTesting != null) {
      _bundle = widget.initialBundleForTesting;
      _isLoading = false;
      return;
    }
    _loadBundle();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBundle() async {
    if (widget.initialBundleForTesting != null) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final b = await _repo.fetchAdminReportBundle();
      if (!mounted) return;
      setState(() {
        _bundle = b;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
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
          backgroundColor: _emerald,
        ),
      );
  }

  Future<void> _copySerial(String serial) =>
      _copyValue('Serial Number', serial);

  Future<void> _copyConsumerNo(String consumerNo) =>
      _copyValue('Consumer Number', consumerNo);

  Future<void> _togglePmPortalUploaded(
    ConsumerRecord r,
    PmInverterRecord inv,
    bool uploaded,
  ) async {
    try {
      final updated = widget.initialBundleForTesting != null
          ? inv.copyWith(
              pmPortalUploaded: uploaded,
              pmPortalUploadedAt: uploaded ? DateTime.now() : null,
              clearPmPortalUploadedAt: !uploaded,
            )
          : await _invRepo.setPmPortalUploaded(record: inv, uploaded: uploaded);
      if (!mounted) return;
      setState(() {
        if (_bundle != null && r.id != null) {
          final updatedMap = Map<String, PmInverterRecord>.of(
            _bundle!.inverterByCustomerId,
          );
          updatedMap[r.id!] = updated;
          _bundle = AdminCollectorReportBundle(
            villages: _bundle!.villages,
            branches: _bundle!.branches,
            collectors: _bundle!.collectors,
            villageAccess: _bundle!.villageAccess,
            records: _bundle!.records,
            inverterByCustomerId: updatedMap,
          );
        }
      });
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              uploaded
                  ? 'Ticked PM Portal Done: ${r.name}'
                  : 'Unmarked PM Portal Done: ${r.name}',
            ),
            backgroundColor: uploaded ? _emerald : _amber,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Update failed: ${e.toString().replaceAll("Exception: ", "")}'),
            backgroundColor: Colors.red,
          ),
        );
    }
  }

  Future<void> _deleteInverter(ConsumerRecord r, PmInverterRecord inv) async {
    if (!_isAdmin || r.id == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Invalid Inverter Record?'),
        content: Text(
          'Customer: ${r.name} (${r.consumerNo})\n'
          'Manufacturer: ${inv.manufacturerName}\n'
          'Serial No: ${inv.serialNumber}\n\n'
          'Are you sure you want to delete this invalid serial number? The customer will move back to Inverter Pending.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _invRepo.deleteInverterRecord(
        customer: PmCompletedInstallationItem(
          customerId: r.id!,
          consumerNo: r.consumerNo,
          customerName: r.name,
          mobile: r.mobile ?? '',
          villageName: DataCollectorEngine.recordVillageDisplay(r),
          inverterRecord: inv,
        ),
        isAdmin: _isAdmin,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Deleted invalid inverter S/N ${inv.serialNumber} for ${r.name}.'),
          backgroundColor: _emerald,
        ),
      );
      await _loadBundle();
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

  Future<void> _downloadInverterPhoto(ConsumerRecord r, PmInverterRecord inv) async {
    try {
      final bytes = await _invRepo.downloadPhotoBytes(inv);
      if (bytes == null || bytes.isEmpty) {
        final url = await _invRepo.resolvePhotoSignedUrl(inv);
        if (url != null && url.isNotEmpty) {
          await _openUrl(url);
          return;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Inverter photo not found.'), backgroundColor: Colors.red),
          );
        }
        return;
      }
      final safeCustomer = r.name.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
      final safeSerial = inv.serialNumber.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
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
            backgroundColor: _emerald,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo download failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _openInverterPhotoDialog(ConsumerRecord r, PmInverterRecord inv) async {
    String? url = inv.photoFileUrl;
    try {
      url = await _invRepo.resolvePhotoSignedUrl(inv) ?? url;
    } catch (_) {}
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${r.name} — ${inv.manufacturerName} (${inv.serialNumber})'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (url != null && url.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    url,
                    height: 300,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Text('Unable to load JPEG preview.'),
                  ),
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
              if (r.consumerNo.trim().isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: Text('Consumer No: ${r.consumerNo}'),
                    ),
                    TextButton.icon(
                      onPressed: () => _copyConsumerNo(r.consumerNo),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy C.No'),
                    ),
                  ],
                ),
              Text('Capacity: ${inv.systemCapacity.isNotEmpty ? inv.systemCapacity : (r.systemCapacity ?? "-")}'),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () => _downloadInverterPhoto(r, inv),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Download Photo'),
          ),
          if (_isAdmin)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () {
                Navigator.pop(ctx);
                _deleteInverter(r, inv);
              },
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: const Text('Delete'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportExcel() async {
    final b = _bundle;
    if (b == null || _isExporting) return;
    setState(() => _isExporting = true);
    try {
      final villageStats = DataCollectorEngine.computeVillageStats(
        villages: b.villages,
        branches: b.branches,
        records: b.records,
        inverterByCustomerId: b.inverterByCustomerId,
      );
      final collectorRows = DataCollectorEngine.computeCollectorReport(
        collectors: b.collectors,
        accessRows: b.villageAccess,
        villages: b.villages,
        records: b.records,
        inverterByCustomerId: b.inverterByCustomerId,
      );
      final collectedSites = b.records
          .where((r) => DataCollectorEngine.isSiteCollected(
                r,
                inverterByCustomerId: b.inverterByCustomerId,
              ))
          .toList();
      final sitePending = b.records
          .where((r) => !DataCollectorEngine.isSiteCollected(
                r,
                inverterByCustomerId: b.inverterByCustomerId,
              ))
          .toList();
      final gpsPending = b.records.where((r) => !r.hasSiteGps).toList();

      final bytes = DataCollectorEngine.buildReportExcelBytes(
        villageStats: villageStats,
        allCollectedSites: collectedSites.isNotEmpty ? collectedSites : b.records,
        collectorRows: collectorRows,
        gpsPendingSites: gpsPending,
        inverterByCustomerId: b.inverterByCustomerId,
        sitePendingRecords: sitePending,
      );
      final fileName =
          'SIYA_ONE_Data_Collector_Report_${DateTime.now().millisecondsSinceEpoch}.xlsx';
      await PmSuryaGharService.exportBytes(
        bytes: bytes,
        fileName: fileName,
        dialogTitle: 'Download Data Collector & Village Report Excel',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Data Collector Excel Report downloaded!'),
            backgroundColor: _emerald,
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

  Future<void> _openEditVillageTotalDialog(DataCollectorVillageStats stat) async {
    if (stat.villageId.isEmpty) return;
    final ctrl = TextEditingController(
      text: stat.totalSites != null ? '${stat.totalSites}' : '',
    );
    bool saving = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Set Total Sites: ${stat.villageName}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter the total target/existing sites count for this village, or leave blank if unavailable (shows "Not Available").',
                  style: TextStyle(fontSize: 12.5, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Total Sites (optional)',
                    hintText: 'e.g. 45 (leave empty for Not Available)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final raw = ctrl.text.trim();
                      int? val;
                      if (raw.isNotEmpty) {
                        val = int.tryParse(raw);
                        if (val == null || val < 0) {
                          setS(() => err = 'Enter a valid non-negative integer.');
                          return;
                        }
                      }
                      setS(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await _repo.setVillageExpectedTotalSites(
                          villageId: stat.villageId,
                          expectedTotalSites: val,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadBundle();
                      } catch (e) {
                        setS(() {
                          saving = false;
                          err = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Total Sites'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openAddVillageDialog() async {
    final b = _bundle;
    if (b == null || b.branches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active branches available.')),
      );
      return;
    }
    String branchId = b.branches.first.id;
    final nameCtrl = TextEditingController();
    final totalCtrl = TextEditingController();
    bool saving = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Add Village'),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: branchId,
                  decoration: const InputDecoration(
                    labelText: 'Branch *',
                    border: OutlineInputBorder(),
                  ),
                  items: b.branches
                      .map((br) => DropdownMenuItem(value: br.id, child: Text(br.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setS(() => branchId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Village Name *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: totalCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Total Sites (optional)',
                    hintText: 'Leave blank if unavailable',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final vName = nameCtrl.text.trim();
                      if (vName.isEmpty) {
                        setS(() => err = 'Village Name is required.');
                        return;
                      }
                      int? total;
                      if (totalCtrl.text.trim().isNotEmpty) {
                        total = int.tryParse(totalCtrl.text.trim());
                        if (total == null || total < 0) {
                          setS(() => err = 'Enter valid non-negative Total Sites.');
                          return;
                        }
                      }
                      setS(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        final created = await PmSuryaGharService.repo.createVillage(
                          branchId: branchId,
                          name: vName,
                        );
                        if (total != null) {
                          await _repo.setVillageExpectedTotalSites(
                            villageId: created.id,
                            expectedTotalSites: total,
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadBundle();
                      } catch (e) {
                        setS(() {
                          saving = false;
                          err = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Add Village'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    totalCtrl.dispose();
  }

  Future<void> _openAssignVillagesDialog(DataCollectorPerformanceRow collector) async {
    final b = _bundle;
    if (b == null) return;
    final selectedIds = b.villageAccess
        .where((a) => a.userId == collector.collectorId)
        .map((a) => a.villageId)
        .toSet();
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Assign Villages: ${collector.collectorName}'),
          content: SizedBox(
            width: 440,
            child: b.villages.isEmpty
                ? const Text('No active villages configured yet.')
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: b.villages.map((v) {
                      final selected = selectedIds.contains(v.id);
                      return FilterChip(
                        selected: selected,
                        label: Text(v.name),
                        onSelected: saving
                            ? null
                            : (val) => setS(() {
                                  if (val) {
                                    selectedIds.add(v.id);
                                  } else {
                                    selectedIds.remove(v.id);
                                  }
                                }),
                      );
                    }).toList(),
                  ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setS(() => saving = true);
                      try {
                        await _repo.setCollectorVillages(
                          userId: collector.collectorId,
                          villageIds: selectedIds.toList(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadBundle();
                      } catch (e) {
                        setS(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
                          );
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Villages'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openGpsDialog(ConsumerRecord record) async {
    ConsumerRecord active = record;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('${active.name} — Site & GPS Details'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: WebCustomerGpsLocationCard(
                record: active,
                canEdit: true,
                onRecordUpdated: (updated) {
                  setS(() => active = updated);
                  _loadBundle();
                },
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = _bundle;
    final villageStats = b == null
        ? const <DataCollectorVillageStats>[]
        : DataCollectorEngine.computeVillageStats(
            villages: b.villages,
            branches: b.branches,
            records: b.records,
            inverterByCustomerId: b.inverterByCustomerId,
          );
    final collectorRows = b == null
        ? const <DataCollectorPerformanceRow>[]
        : DataCollectorEngine.computeCollectorReport(
            collectors: b.collectors,
            accessRows: b.villageAccess,
            villages: b.villages,
            records: b.records,
            inverterByCustomerId: b.inverterByCustomerId,
          );
    final collectedSites = b?.records
            .where((r) => DataCollectorEngine.isSiteCollected(
                  r,
                  inverterByCustomerId: b.inverterByCustomerId,
                ))
            .toList() ??
        const <ConsumerRecord>[];
    final gpsSavedTotal = b?.records.where((r) => r.hasSiteGps).length ?? 0;
    final gpsPendingTotal = b?.records.where((r) => !r.hasSiteGps).length ?? 0;
    final invDoneTotal = b?.records
            .where((r) => r.id != null && b.inverterByCustomerId.containsKey(r.id!))
            .length ??
        0;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SIYA ONE — Data Collector & Village Management',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _navy),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'All Site Data, Village-wise Pending Report, Data Collector Tracking & Excel Export',
                    style: TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_isAdmin)
                    OutlinedButton.icon(
                      onPressed: _isLoading ? null : _openAddVillageDialog,
                      icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                      label: const Text('Add Village'),
                    ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _emerald),
                    onPressed: _isExporting || b == null ? null : _exportExcel,
                    icon: _isExporting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Export Excel'),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _isLoading ? null : _loadBundle,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _kpi(
                'Villages',
                '${villageStats.length}',
                Icons.location_city_rounded,
                _navy,
                onTap: () => _tabController.animateTo(1),
              ),
              _kpi(
                'Sites Collected',
                '${collectedSites.length}',
                Icons.fact_check_rounded,
                _emerald,
                onTap: () {
                  setState(() {
                    _selectedVillageFilter = 'All';
                    _selectedCollectorFilter = 'All';
                    _gpsFilter = 'all';
                  });
                  _tabController.animateTo(0);
                },
              ),
              _kpi(
                'GPS Collected',
                '$gpsSavedTotal',
                Icons.location_on_rounded,
                _sky,
                onTap: () {
                  setState(() {
                    _selectedVillageFilter = 'All';
                    _selectedCollectorFilter = 'All';
                    _gpsFilter = 'saved';
                  });
                  _tabController.animateTo(0);
                },
              ),
              _kpi(
                'GPS Pending',
                '$gpsPendingTotal',
                Icons.location_searching_rounded,
                _amber,
                onTap: () {
                  setState(() => _pendingSubMode = 'gps_pending');
                  _tabController.animateTo(3);
                },
              ),
              _kpi(
                'Inverter Done',
                '$invDoneTotal',
                Icons.solar_power_rounded,
                _emerald,
                onTap: () {
                  setState(() {
                    _selectedVillageFilter = 'All';
                    _selectedCollectorFilter = 'All';
                    _gpsFilter = 'all';
                  });
                  _tabController.animateTo(0);
                },
              ),
              _kpi(
                'Data Collectors',
                '${collectorRows.length}',
                Icons.badge_rounded,
                const Color(0xFF7C3AED),
                onTap: () => _tabController.animateTo(2),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: _navy,
            indicatorColor: _emerald,
            tabs: [
              Tab(text: 'All Site Data (${collectedSites.length})'),
              Tab(text: 'Village-wise Pending (${villageStats.length})'),
              Tab(text: 'Data Collector Report (${collectorRows.length})'),
              const Tab(text: 'Pending & GPS Pending'),
            ],
          ),
          const SizedBox(height: 12),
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
                            FilledButton(onPressed: _loadBundle, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildAllSiteDataTab(b!, collectedSites, villageStats, collectorRows),
                          _buildVillagePendingTab(b, villageStats),
                          _buildCollectorReportTab(b, collectorRows),
                          _buildPendingSitesTab(b),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildAllSiteDataTab(
    AdminCollectorReportBundle b,
    List<ConsumerRecord> collectedSites,
    List<DataCollectorVillageStats> villageStats,
    List<DataCollectorPerformanceRow> collectorRows,
  ) {
    final sourceList = collectedSites;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = sourceList.where((r) {
      if (_selectedVillageFilter != 'All' &&
          DataCollectorEngine.recordVillageKey(r) !=
              DataCollectorEngine.normalizeVillageKey(_selectedVillageFilter)) {
        return false;
      }
      if (_selectedCollectorFilter != 'All') {
        final matchesId = r.dataCollectorId == _selectedCollectorFilter ||
            r.siteGpsCapturedBy == _selectedCollectorFilter;
        if (!matchesId) return false;
      }
      if (_gpsFilter == 'saved' && !r.hasSiteGps) return false;
      if (_gpsFilter == 'pending' && r.hasSiteGps) return false;
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.consumerNo.toLowerCase().contains(q) ||
          (r.mobile ?? '').toLowerCase().contains(q) ||
          DataCollectorEngine.recordVillageDisplay(r).toLowerCase().contains(q) ||
          (r.dataCollectorName ?? '').toLowerCase().contains(q);
    }).toList();

    final villageOptions = <String>{
      'All',
      ...villageStats.map((v) => v.villageName),
    }.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search village, customer, consumer no, collector...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: villageOptions.contains(_selectedVillageFilter)
                    ? _selectedVillageFilter
                    : 'All',
                decoration: const InputDecoration(
                  labelText: 'Village',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: villageOptions
                    .map((v) => DropdownMenuItem(value: v, child: Text(v, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedVillageFilter = v);
                },
              ),
            ),
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _selectedCollectorFilter,
                decoration: const InputDecoration(
                  labelText: 'Data Collector',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem(value: 'All', child: Text('All Collectors')),
                  ...collectorRows.map(
                    (c) => DropdownMenuItem(
                      value: c.collectorId,
                      child: Text(c.collectorName, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _selectedCollectorFilter = v);
                },
              ),
            ),
            ChoiceChip(
              label: const Text('All'),
              selected: _gpsFilter == 'all',
              onSelected: (_) => setState(() => _gpsFilter = 'all'),
            ),
            ChoiceChip(
              label: const Text('GPS Saved'),
              selected: _gpsFilter == 'saved',
              onSelected: (_) => setState(() => _gpsFilter = 'saved'),
            ),
            ChoiceChip(
              label: const Text('GPS Pending'),
              selected: _gpsFilter == 'pending',
              onSelected: (_) => setState(() => _gpsFilter = 'pending'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text('No collected sites found yet for this filter.'),
                )
              : Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Village Name', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Customer Name', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Mobile Number', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Consumer No', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('GPS Location', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Inverter Details', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Data Collector', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Collection Date', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                        ],
                        rows: filtered.map((r) {
                          final dialUrl = SiteGpsHelper.buildPhoneDialUrl(r.mobile);
                          final dt = r.dataCollectedAt ?? r.siteGpsCapturedAt;
                          final collector = (r.dataCollectorName?.trim().isNotEmpty == true)
                              ? r.dataCollectorName!.trim()
                              : (r.siteGpsCapturedByName?.trim().isNotEmpty == true
                                  ? r.siteGpsCapturedByName!.trim()
                                  : '-');
                          return DataRow(
                            cells: [
                              DataCell(Text(DataCollectorEngine.recordVillageDisplay(r))),
                              DataCell(Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(r.mobile ?? '-'),
                                    if (dialUrl != null) ...[
                                      const SizedBox(width: 6),
                                      IconButton(
                                        tooltip: 'Call Customer',
                                        icon: const Icon(Icons.call, size: 17, color: _emerald),
                                        onPressed: () => _openUrl(dialUrl),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(r.consumerNo),
                                    if (r.consumerNo.trim().isNotEmpty) ...[
                                      const SizedBox(width: 4),
                                      IconButton(
                                        tooltip: 'Copy Consumer No',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.copy_rounded, size: 15, color: _navy),
                                        onPressed: () => _copyConsumerNo(r.consumerNo),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              DataCell(
                                r.hasSiteGps
                                    ? InkWell(
                                        onTap: () => _openUrl(r.googleMapsViewUrl!),
                                        child: Text(
                                          SiteGpsHelper.formatCoordinates(r.siteLatitude!, r.siteLongitude!),
                                          style: const TextStyle(
                                            color: _emerald,
                                            fontWeight: FontWeight.w600,
                                            decoration: TextDecoration.underline,
                                          ),
                                        ),
                                      )
                                    : const Text('GPS Pending', style: TextStyle(color: _amber)),
                              ),
                              DataCell(
                                Builder(builder: (_) {
                                  final inv = r.id != null ? b.inverterByCustomerId[r.id!] : null;
                                  if (inv == null) {
                                    return const Text('Inverter Pending', style: TextStyle(color: _amber));
                                  }
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${inv.manufacturerName}'
                                        '${inv.systemCapacity.isNotEmpty ? " (${inv.systemCapacity})" : ""} • ${inv.serialNumber}',
                                        style: const TextStyle(color: _emerald, fontWeight: FontWeight.w600),
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        tooltip: inv.pmPortalUploaded
                                            ? 'PM Portal Done ✓ (Click to Undo)'
                                            : 'Tick PM Portal Uploaded',
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          inv.pmPortalUploaded
                                              ? Icons.check_box_rounded
                                              : Icons.check_box_outline_blank_rounded,
                                          size: 17,
                                          color: inv.pmPortalUploaded ? _emerald : _amber,
                                        ),
                                        onPressed: () => _togglePmPortalUploaded(
                                          r,
                                          inv,
                                          !inv.pmPortalUploaded,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Copy Serial No',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.copy_rounded, size: 15, color: _navy),
                                        onPressed: () => _copySerial(inv.serialNumber),
                                      ),
                                      IconButton(
                                        tooltip: 'Download Inverter Photo',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.download_rounded, size: 16, color: _emerald),
                                        onPressed: () => _downloadInverterPhoto(r, inv),
                                      ),
                                      IconButton(
                                        tooltip: 'Preview Inverter Photo',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.image_outlined, size: 16, color: _sky),
                                        onPressed: () => _openInverterPhotoDialog(r, inv),
                                      ),
                                      if (_isAdmin)
                                        IconButton(
                                          tooltip: 'Delete Invalid Inverter S/N',
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Colors.red),
                                          onPressed: () => _deleteInverter(r, inv),
                                        ),
                                    ],
                                  );
                                }),
                              ),
                              DataCell(Text(collector)),
                              DataCell(Text(dt != null ? _df.format(dt.toLocal()) : '-')),
                              DataCell(
                                TextButton.icon(
                                  onPressed: () => _openGpsDialog(r),
                                  icon: const Icon(Icons.map_outlined, size: 16),
                                  label: const Text('Details'),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _openVillageDetailsDialog(
    AdminCollectorReportBundle b,
    DataCollectorVillageStats v,
  ) async {
    final targetKey = DataCollectorEngine.normalizeVillageKey(v.villageName);
    final villageSites = b.records
        .where((r) => DataCollectorEngine.recordVillageKey(r) == targetKey)
        .toList();
    String filter = 'all'; // 'all', 'collected', 'pending', 'gps_pending', 'inv_pending'

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final filtered = villageSites.where((r) {
            final inv = r.id != null ? b.inverterByCustomerId[r.id!] : null;
            final collected = DataCollectorEngine.isSiteCollected(
              r,
              inverterByCustomerId: b.inverterByCustomerId,
            );
            switch (filter) {
              case 'collected':
                return collected;
              case 'pending':
                return !collected;
              case 'gps_pending':
                return !r.hasSiteGps;
              case 'inv_pending':
                return inv == null;
              default:
                return true;
            }
          }).toList();

          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.location_city_rounded, color: _navy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${v.villageName} (${v.branchName}) — ${villageSites.length} Sites',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 820,
              height: 520,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text('All (${villageSites.length})'),
                        selected: filter == 'all',
                        onSelected: (_) => setS(() => filter = 'all'),
                      ),
                      ChoiceChip(
                        label: Text('Collected (${v.sitesCollected})'),
                        selected: filter == 'collected',
                        onSelected: (_) => setS(() => filter = 'collected'),
                      ),
                      ChoiceChip(
                        label: Text('Site Pending (${v.sitesPendingLabel})'),
                        selected: filter == 'pending',
                        onSelected: (_) => setS(() => filter = 'pending'),
                      ),
                      ChoiceChip(
                        label: Text('GPS Pending (${v.gpsPendingLabel})'),
                        selected: filter == 'gps_pending',
                        onSelected: (_) => setS(() => filter = 'gps_pending'),
                      ),
                      ChoiceChip(
                        label: Text('Inverter Pending (${v.inverterPendingLabel})'),
                        selected: filter == 'inv_pending',
                        onSelected: (_) => setS(() => filter = 'inv_pending'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No sites match this filter.'))
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, idx) =>
                                _buildDetailSiteRow(ctx, b, filtered[idx]),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _selectedVillageFilter = v.villageName;
                    _selectedCollectorFilter = 'All';
                    _gpsFilter = 'all';
                  });
                  _tabController.animateTo(0);
                },
                icon: const Icon(Icons.filter_alt_outlined, size: 16),
                label: const Text('Filter in All Site Data'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openCollectorDetailsDialog(
    AdminCollectorReportBundle b,
    DataCollectorPerformanceRow c,
  ) async {
    final collectorSites = b.records.where((r) {
      final inv = r.id != null ? b.inverterByCustomerId[r.id!] : null;
      return r.dataCollectorId == c.collectorId ||
          r.siteGpsCapturedBy == c.collectorId ||
          inv?.uploadedBy == c.collectorId ||
          inv?.updatedBy == c.collectorId;
    }).toList();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.badge_rounded, color: Color(0xFF7C3AED)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${c.collectorName} — Collection Details',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 820,
          height: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  Chip(label: Text('Login ID: ${c.employeeId}')),
                  Chip(label: Text('Mobile: ${c.mobile}')),
                  Chip(
                    label: Text('Sites Collected: ${c.sitesCollected}'),
                    backgroundColor: const Color(0xFFECFDF5),
                  ),
                  Chip(
                    label: Text('GPS Collected: ${c.gpsCollected}'),
                    backgroundColor: const Color(0xFFE0F2FE),
                  ),
                  Chip(
                    label: Text('Inverter Done: ${c.inverterCollected}'),
                    backgroundColor: const Color(0xFFECFDF5),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Assigned Villages (${c.assignedVillageNames.length}): '
                '${c.assignedVillageNames.isEmpty ? "None" : c.assignedVillageNames.join(", ")}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const Divider(height: 16),
              Expanded(
                child: collectorSites.isEmpty
                    ? const Center(child: Text('No sites collected by this user yet.'))
                    : ListView.separated(
                        itemCount: collectorSites.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, idx) =>
                            _buildDetailSiteRow(ctx, b, collectorSites[idx]),
                      ),
              ),
            ],
          ),
        ),
        actions: [
          if (_isAdmin)
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openAssignVillagesDialog(c);
              },
              icon: const Icon(Icons.location_on_outlined, size: 16),
              label: const Text('Assign Villages'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailSiteRow(
    BuildContext dialogCtx,
    AdminCollectorReportBundle b,
    ConsumerRecord r,
  ) {
    final inv = r.id != null ? b.inverterByCustomerId[r.id!] : null;
    final dt = inv?.updatedAt ?? r.dataCollectedAt ?? r.siteGpsCapturedAt;
    return ListTile(
      dense: true,
      title: Text(
        '${r.name} (${r.consumerNo})',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Village: ${DataCollectorEngine.recordVillageDisplay(r)} • Mob: ${r.mobile ?? "—"}'
            '${dt != null ? " • ${_df.format(dt.toLocal())}" : ""}',
          ),
          Text(
            r.hasSiteGps
                ? 'GPS: ${SiteGpsHelper.formatCoordinates(r.siteLatitude!, r.siteLongitude!)}'
                : 'GPS: Pending',
            style: TextStyle(
              color: r.hasSiteGps ? _sky : _amber,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          Text(
            inv != null
                ? 'Inverter: ${inv.manufacturerName}'
                    '${inv.systemCapacity.isNotEmpty ? " (${inv.systemCapacity})" : ""} • S/N: ${inv.serialNumber}'
                : 'Inverter: Pending',
            style: TextStyle(
              color: inv != null ? _emerald : _amber,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
      trailing: Wrap(
        spacing: 4,
        children: [
          if (r.consumerNo.trim().isNotEmpty)
            IconButton(
              tooltip: 'Copy Consumer No',
              icon: const Icon(Icons.copy_rounded, size: 17, color: _sky),
              onPressed: () => _copyConsumerNo(r.consumerNo),
            ),
          if (inv != null) ...[
            IconButton(
              tooltip: inv.pmPortalUploaded
                  ? 'PM Portal Done ✓ (Click to Undo)'
                  : 'Tick PM Portal Uploaded',
              icon: Icon(
                inv.pmPortalUploaded
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 18,
                color: inv.pmPortalUploaded ? _emerald : _amber,
              ),
              onPressed: () => _togglePmPortalUploaded(
                r,
                inv,
                !inv.pmPortalUploaded,
              ),
            ),
            IconButton(
              tooltip: 'Copy Serial No',
              icon: const Icon(Icons.copy_rounded, size: 17, color: _navy),
              onPressed: () => _copySerial(inv.serialNumber),
            ),
            IconButton(
              tooltip: 'Download Photo',
              icon: const Icon(Icons.download_rounded, size: 17, color: _emerald),
              onPressed: () => _downloadInverterPhoto(r, inv),
            ),
            IconButton(
              tooltip: 'Preview Photo',
              icon: const Icon(Icons.image_outlined, size: 17, color: _sky),
              onPressed: () => _openInverterPhotoDialog(r, inv),
            ),
            if (_isAdmin)
              IconButton(
                tooltip: 'Delete Invalid S/N',
                icon: const Icon(Icons.delete_outline_rounded, size: 17, color: Colors.red),
                onPressed: () async {
                  Navigator.pop(dialogCtx);
                  await _deleteInverter(r, inv);
                },
              ),
          ],
          TextButton(
            onPressed: () => _openGpsDialog(r),
            child: const Text('GPS Details'),
          ),
        ],
      ),
    );
  }

  Widget _buildVillagePendingTab(
    AdminCollectorReportBundle b,
    List<DataCollectorVillageStats> stats,
  ) {
    if (stats.isEmpty) {
      return const Center(child: Text('No villages configured yet.'));
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          child: DataTable(
            showCheckboxColumn: false,
            columns: const [
              DataColumn(label: Text('Village Name', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Branch', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Total Sites', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Sites Collected', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Sites Pending', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('GPS Collected', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('GPS Pending', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Inverter Done', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Inverter Pending', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Manage', style: TextStyle(fontWeight: FontWeight.bold))),
            ],
            rows: stats.map((v) {
              return DataRow(
                onSelectChanged: (_) => _openVillageDetailsDialog(b, v),
                cells: [
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(v.villageName, style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
                        const SizedBox(width: 4),
                        const Icon(Icons.open_in_new_rounded, size: 13, color: _sky),
                      ],
                    ),
                  ),
                  DataCell(Text(v.branchName)),
                  DataCell(
                    Text(
                      v.totalSitesLabel,
                      style: TextStyle(
                        color: v.totalSites == null ? Colors.black54 : _navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DataCell(Text('${v.sitesCollected}', style: const TextStyle(color: _emerald, fontWeight: FontWeight.w700))),
                  DataCell(
                    Text(
                      v.sitesPendingLabel,
                      style: TextStyle(
                        color: v.sitesPending == null ? Colors.black54 : _amber,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DataCell(Text('${v.gpsCollected}', style: const TextStyle(color: _sky, fontWeight: FontWeight.w700))),
                  DataCell(
                    Text(
                      v.gpsPendingLabel,
                      style: TextStyle(
                        color: v.gpsPending == null ? Colors.black54 : _amber,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DataCell(Text('${v.inverterCollected}', style: const TextStyle(color: _emerald, fontWeight: FontWeight.w700))),
                  DataCell(
                    Text(
                      v.inverterPendingLabel,
                      style: TextStyle(
                        color: v.inverterPending == null ? Colors.black54 : _amber,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DataCell(
                    Wrap(
                      spacing: 6,
                      children: [
                        TextButton.icon(
                          onPressed: () => _openVillageDetailsDialog(b, v),
                          icon: const Icon(Icons.visibility_outlined, size: 15),
                          label: const Text('View Sites'),
                        ),
                        if (v.villageId.isNotEmpty && _isAdmin)
                          OutlinedButton.icon(
                            onPressed: () => _openEditVillageTotalDialog(v),
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text('Set Total Sites'),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildCollectorReportTab(
    AdminCollectorReportBundle b,
    List<DataCollectorPerformanceRow> rows,
  ) {
    if (rows.isEmpty) {
      return const Center(
        child: Text('No Data Collectors found. Create one from Users & Permissions.'),
      );
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          child: DataTable(
            showCheckboxColumn: false,
            columns: const [
              DataColumn(label: Text('Collector Name', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Login ID', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Mobile', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Assigned Villages', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Sites Collected', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('GPS Collected', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Inverter Done', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Last Collection', style: TextStyle(fontWeight: FontWeight.bold))),
              DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
            ],
            rows: rows.map((c) {
              return DataRow(
                onSelectChanged: (_) => _openCollectorDetailsDialog(b, c),
                cells: [
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(c.collectorName, style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
                        const SizedBox(width: 4),
                        const Icon(Icons.open_in_new_rounded, size: 13, color: _sky),
                      ],
                    ),
                  ),
                  DataCell(Text(c.employeeId)),
                  DataCell(Text(c.mobile)),
                  DataCell(
                    Chip(
                      label: Text(c.isActive ? 'Active' : 'Inactive', style: const TextStyle(fontSize: 11)),
                      backgroundColor: c.isActive ? const Color(0xFFD1FAE5) : Colors.red.shade50,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 220,
                      child: Text(
                        c.assignedVillageNames.isEmpty
                            ? 'None Assigned'
                            : c.assignedVillageNames.join(', '),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  DataCell(Text('${c.sitesCollected}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  DataCell(Text('${c.gpsCollected}', style: const TextStyle(fontWeight: FontWeight.w700, color: _sky))),
                  DataCell(Text('${c.inverterCollected}', style: const TextStyle(fontWeight: FontWeight.w700, color: _emerald))),
                  DataCell(Text(c.lastCollectionDate != null ? _df.format(c.lastCollectionDate!.toLocal()) : '-')),
                  DataCell(
                    Wrap(
                      spacing: 6,
                      children: [
                        TextButton.icon(
                          onPressed: () => _openCollectorDetailsDialog(b, c),
                          icon: const Icon(Icons.visibility_outlined, size: 15),
                          label: const Text('View Sites'),
                        ),
                        if (_isAdmin)
                          OutlinedButton.icon(
                            onPressed: () => _openAssignVillagesDialog(c),
                            icon: const Icon(Icons.location_on_outlined, size: 15),
                            label: const Text('Assign Villages'),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildPendingSitesTab(AdminCollectorReportBundle b) {
    final gpsPending = b.records.where((r) => !r.hasSiteGps).toList();
    final sitePending = b.records.where((r) => !r.isDataCollected).toList();
    final list = _pendingSubMode == 'gps_pending' ? gpsPending : sitePending;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          children: [
            ChoiceChip(
              label: Text('GPS Pending Report (${gpsPending.length})'),
              selected: _pendingSubMode == 'gps_pending',
              onSelected: (_) => setState(() => _pendingSubMode = 'gps_pending'),
            ),
            ChoiceChip(
              label: Text('Site Collection Pending (${sitePending.length})'),
              selected: _pendingSubMode == 'site_pending',
              onSelected: (_) => setState(() => _pendingSubMode = 'site_pending'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Zero pending sites in this view.'))
              : Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final r = list[idx];
                      final dialUrl = SiteGpsHelper.buildPhoneDialUrl(r.mobile);
                      return ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFFEF3C7),
                          child: Icon(Icons.location_searching, color: _amber),
                        ),
                        title: Text('${r.name} (${r.consumerNo})', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          'Village: ${DataCollectorEngine.recordVillageDisplay(r)} • Mob: ${r.mobile ?? "—"} • ${r.address ?? "—"}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            if (r.consumerNo.trim().isNotEmpty)
                              IconButton(
                                tooltip: 'Copy Consumer No',
                                icon: const Icon(Icons.copy_rounded, size: 16, color: _navy),
                                onPressed: () => _copyConsumerNo(r.consumerNo),
                              ),
                            if (dialUrl != null)
                              OutlinedButton.icon(
                                onPressed: () => _openUrl(dialUrl),
                                icon: const Icon(Icons.call, size: 16, color: _emerald),
                                label: const Text('Call'),
                              ),
                            FilledButton.icon(
                              onPressed: () => _openGpsDialog(r),
                              icon: const Icon(Icons.edit_location_alt, size: 16),
                              label: const Text('Update GPS'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _kpi(
    String label,
    String value,
    IconData icon,
    Color color, {
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 190,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color)),
                  Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
