import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import '../widgets/customer_gps_location_card.dart';

/// Admin screen on Android showing All Collected Site Data, Village-wise
/// Pending Report ("Not Available" when total site data is unavailable),
/// Data Collector-wise Report, GPS Pending Report, Direct Call, and Excel Export.
class AdminDataCollectorReportScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final AdminCollectorReportBundle? initialBundleForTesting;

  const AdminDataCollectorReportScreen({
    super.key,
    this.userRole = 'admin',
    this.userProfile,
    this.initialBundleForTesting,
  });

  @override
  State<AdminDataCollectorReportScreen> createState() =>
      _AdminDataCollectorReportScreenState();
}

class _AdminDataCollectorReportScreenState
    extends State<AdminDataCollectorReportScreen>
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
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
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

  Future<void> _copySerial(String serial) async {
    final clean = serial.trim();
    if (clean.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Serial Number copied: $clean'),
        backgroundColor: _emerald,
      ),
    );
  }

  Future<void> _deleteInverter(ConsumerRecord r, PmInverterRecord inv) async {
    if (!_isAdmin || r.id == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Invalid Inverter Data?'),
        content: Text(
          'Customer: ${r.name} (${r.consumerNo})\n'
          'Manufacturer: ${inv.manufacturerName}\n'
          'Serial No: ${inv.serialNumber}\n\n'
          'Delete this invalid inverter entry so a corrected serial & photo can be uploaded?',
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
      await _load();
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
      await MobilePmSuryaGharService.exportAndShareBytes(
        bytes: bytes,
        fileName: fileName,
        subject: 'SIYA ONE — Inverter Photo ($fileName)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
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
      final collected = b.records
          .where((r) => DataCollectorEngine.isSiteCollected(
                r,
                inverterByCustomerId: b.inverterByCustomerId,
              ))
          .toList();
      final bytes = DataCollectorEngine.buildReportExcelBytes(
        villageStats: villageStats,
        allCollectedSites: collected.isNotEmpty ? collected : b.records,
        collectorRows: collectorRows,
        gpsPendingSites: b.records.where((r) => !r.hasSiteGps).toList(),
        inverterByCustomerId: b.inverterByCustomerId,
        sitePendingRecords: b.records
            .where((r) => !DataCollectorEngine.isSiteCollected(
                  r,
                  inverterByCustomerId: b.inverterByCustomerId,
                ))
            .toList(),
      );
      await MobilePmSuryaGharService.exportAndShareBytes(
        bytes: bytes,
        fileName:
            'SIYA_ONE_Data_Collector_Report_${DateTime.now().millisecondsSinceEpoch}.xlsx',
        subject: 'SIYA ONE — Data Collector & Village Report',
      );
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

  Future<void> _editVillageTotal(DataCollectorVillageStats vs) async {
    if (vs.villageId.isEmpty) return;
    final ctrl = TextEditingController(
      text: vs.totalSites != null ? '${vs.totalSites}' : '',
    );
    bool saving = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Set Total Sites: ${vs.villageName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                  hintText: 'Leave blank for Not Available',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final raw = ctrl.text.trim();
                      int? total;
                      if (raw.isNotEmpty) {
                        total = int.tryParse(raw);
                        if (total == null || total < 0) {
                          setS(() => err = 'Enter non-negative integer.');
                          return;
                        }
                      }
                      setS(() => saving = true);
                      try {
                        await _repo.setVillageExpectedTotalSites(
                          villageId: vs.villageId,
                          expectedTotalSites: total,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _load();
                      } catch (e) {
                        setS(() {
                          saving = false;
                          err = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openVillageDetailsSheet(
    AdminCollectorReportBundle b,
    DataCollectorVillageStats vs,
  ) async {
    final targetKey = DataCollectorEngine.normalizeVillageKey(vs.villageName);
    final villageSites = b.records
        .where((r) => DataCollectorEngine.recordVillageKey(r) == targetKey)
        .toList();
    String filter = 'all';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final list = villageSites.where((r) {
            final inv = r.id != null ? b.inverterByCustomerId[r.id!] : null;
            final collected = DataCollectorEngine.isSiteCollected(
              r,
              inverterByCustomerId: b.inverterByCustomerId,
            );
            if (filter == 'collected') return collected;
            if (filter == 'pending') return !collected;
            if (filter == 'gps_pending') return !r.hasSiteGps;
            return true;
          }).toList();
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.85,
            minChildSize: 0.5,
            maxChildSize: 0.95,
            builder: (_, sc) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${vs.villageName} (${villageSites.length} Sites)',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _navy),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          ChoiceChip(
                            label: Text('All (${villageSites.length})'),
                            selected: filter == 'all',
                            onSelected: (_) => setS(() => filter = 'all'),
                          ),
                          ChoiceChip(
                            label: Text('Collected (${vs.sitesCollected})'),
                            selected: filter == 'collected',
                            onSelected: (_) => setS(() => filter = 'collected'),
                          ),
                          ChoiceChip(
                            label: Text('Pending (${vs.sitesPendingLabel})'),
                            selected: filter == 'pending',
                            onSelected: (_) => setS(() => filter = 'pending'),
                          ),
                          ChoiceChip(
                            label: Text('GPS Pending (${vs.gpsPendingLabel})'),
                            selected: filter == 'gps_pending',
                            onSelected: (_) => setS(() => filter = 'gps_pending'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('No sites match this filter.'))
                      : ListView.builder(
                          controller: sc,
                          padding: const EdgeInsets.all(12),
                          itemCount: list.length,
                          itemBuilder: (_, idx) => _buildSiteCard(list[idx]),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openCollectorDetailsSheet(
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, sc) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${c.collectorName} (${collectorSites.length} Sites)',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _navy),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Collected: ${c.sitesCollected} • GPS: ${c.gpsCollected} • Inverter: ${c.inverterCollected}',
                    style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: collectorSites.isEmpty
                  ? const Center(child: Text('No sites collected yet.'))
                  : ListView.builder(
                      controller: sc,
                      padding: const EdgeInsets.all(12),
                      itemCount: collectorSites.length,
                      itemBuilder: (_, idx) => _buildSiteCard(collectorSites[idx]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openGpsSheet(ConsumerRecord record) async {
    ConsumerRecord active = record;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          builder: (_, sc) => ListView(
            controller: sc,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              CustomerGpsLocationCard(
                record: active,
                canEdit: true,
                onRecordUpdated: (updated) {
                  setS(() => active = updated);
                  _load();
                },
              ),
            ],
          ),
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
    final gpsPending =
        b?.records.where((r) => !r.hasSiteGps).toList() ?? const <ConsumerRecord>[];

    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredCollected = collectedSites.where((r) {
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.consumerNo.toLowerCase().contains(q) ||
          DataCollectorEngine.recordVillageDisplay(r).toLowerCase().contains(q) ||
          (r.dataCollectorName ?? '').toLowerCase().contains(q) ||
          (r.mobile ?? '').toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Data Collector & Villages', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text('SIYA ONE — All Sites & Pending Reports', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Export Excel',
            onPressed: _isExporting || b == null ? null : _exportExcel,
            icon: _isExporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.download_rounded),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: const Color(0xFF34D399),
          tabs: [
            Tab(text: 'All Sites (${collectedSites.length})'),
            Tab(text: 'Villages (${villageStats.length})'),
            Tab(text: 'Collectors (${collectorRows.length})'),
            Tab(text: 'GPS Pending (${gpsPending.length})'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, style: const TextStyle(color: Colors.red)),
                        const SizedBox(height: 10),
                        FilledButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    // Tab 1: All Site Data
                    Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: 'Search village, customer, mobile, collector...',
                              prefixIcon: const Icon(Icons.search),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              isDense: true,
                            ),
                          ),
                        ),
                        Expanded(
                          child: filteredCollected.isEmpty
                              ? const Center(child: Text('No collected sites found.'))
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  itemCount: filteredCollected.length,
                                  itemBuilder: (_, idx) => _buildSiteCard(filteredCollected[idx]),
                                ),
                        ),
                      ],
                    ),

                    // Tab 2: Village-wise Pending Report
                    villageStats.isEmpty
                        ? const Center(child: Text('No villages found.'))
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: villageStats.length,
                            itemBuilder: (_, idx) {
                              final vs = villageStats[idx];
                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => _openVillageDetailsSheet(b!, vs),
                                  child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              vs.villageName,
                                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _navy),
                                            ),
                                          ),
                                          if (_isAdmin && vs.villageId.isNotEmpty)
                                            TextButton.icon(
                                              onPressed: () => _editVillageTotal(vs),
                                              icon: const Icon(Icons.edit_outlined, size: 15),
                                              label: const Text('Set Total'),
                                            ),
                                        ],
                                      ),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 4,
                                        children: [
                                          Text('Total Sites: ${vs.totalSitesLabel}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                          Text('Collected: ${vs.sitesCollected}', style: const TextStyle(color: _emerald, fontWeight: FontWeight.w700)),
                                          Text('Pending: ${vs.sitesPendingLabel}', style: const TextStyle(color: _amber, fontWeight: FontWeight.w700)),
                                          Text('GPS Collected: ${vs.gpsCollected}', style: const TextStyle(color: _sky, fontWeight: FontWeight.w700)),
                                          Text('GPS Pending: ${vs.gpsPendingLabel}', style: const TextStyle(color: _amber)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                ),
                              );
                            },
                          ),

                    // Tab 3: Collector-wise Report
                    collectorRows.isEmpty
                        ? const Center(child: Text('No Data Collectors found.'))
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: collectorRows.length,
                            itemBuilder: (_, idx) {
                              final c = collectorRows[idx];
                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: ListTile(
                                  onTap: () => _openCollectorDetailsSheet(b!, c),
                                  title: Text(c.collectorName, style: const TextStyle(fontWeight: FontWeight.w800, color: _navy)),
                                  subtitle: Text(
                                    'ID: ${c.employeeId} • Mob: ${c.mobile}\n'
                                    'Villages: ${c.assignedVillageNames.isEmpty ? "None" : c.assignedVillageNames.join(", ")}\n'
                                    'Collected: ${c.sitesCollected} • GPS: ${c.gpsCollected}',
                                  ),
                                  isThreeLine: true,
                                  trailing: Chip(
                                    label: Text(c.isActive ? 'Active' : 'Inactive', style: const TextStyle(fontSize: 11)),
                                    backgroundColor: c.isActive ? const Color(0xFFD1FAE5) : Colors.red.shade50,
                                  ),
                                ),
                              );
                            },
                          ),

                    // Tab 4: GPS Pending Report
                    gpsPending.isEmpty
                        ? const Center(child: Text('Zero GPS pending sites!'))
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: gpsPending.length,
                            itemBuilder: (_, idx) => _buildSiteCard(gpsPending[idx]),
                          ),
                  ],
                ),
    );
  }

  Widget _buildSiteCard(ConsumerRecord r) {
    final dialUrl = SiteGpsHelper.buildPhoneDialUrl(r.mobile);
    final dt = r.dataCollectedAt ?? r.siteGpsCapturedAt;
    final collector = (r.dataCollectorName?.trim().isNotEmpty == true)
        ? r.dataCollectorName!.trim()
        : (r.siteGpsCapturedByName?.trim().isNotEmpty == true
            ? r.siteGpsCapturedByName!.trim()
            : '-');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    r.name,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _navy),
                  ),
                ),
                Chip(
                  label: Text(DataCollectorEngine.recordVillageDisplay(r), style: const TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            Text('C.No: ${r.consumerNo} • Mob: ${r.mobile ?? "—"}'),
            if (r.id != null && _bundle?.inverterByCustomerId[r.id!] != null) ...[
              Builder(builder: (_) {
                final inv = _bundle!.inverterByCustomerId[r.id!]!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Inverter: ${inv.manufacturerName}'
                            '${inv.systemCapacity.isNotEmpty ? " (${inv.systemCapacity})" : ""} • S/N: ${inv.serialNumber}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _emerald),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy Serial No',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _copySerial(inv.serialNumber),
                          icon: const Icon(Icons.copy_rounded, size: 16, color: _navy),
                        ),
                        IconButton(
                          tooltip: 'Download Inverter Photo',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _downloadInverterPhoto(r, inv),
                          icon: const Icon(Icons.download_rounded, size: 17, color: _emerald),
                        ),
                        if (_isAdmin)
                          IconButton(
                            tooltip: 'Delete Invalid Inverter S/N',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _deleteInverter(r, inv),
                            icon: const Icon(Icons.delete_outline_rounded, size: 17, color: Colors.red),
                          ),
                      ],
                    ),
                  ],
                );
              }),
            ] else
              const Text(
                'Inverter: Pending',
                style: TextStyle(fontSize: 11.5, color: _amber, fontWeight: FontWeight.w600),
              ),
            Text(
              'Collector: $collector • Date: ${dt != null ? _df.format(dt.toLocal()) : "-"}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (dialUrl != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _emerald, visualDensity: VisualDensity.compact),
                    onPressed: () => _openUrl(dialUrl),
                    icon: const Icon(Icons.call, size: 15),
                    label: const Text('Call'),
                  ),
                if (r.hasSiteGps)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _openUrl(r.googleMapsViewUrl!),
                    icon: const Icon(Icons.map_rounded, size: 15),
                    label: const Text('Google Maps'),
                  ),
                if (r.id != null && _bundle?.inverterByCustomerId[r.id!] != null)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _downloadInverterPhoto(
                      r,
                      _bundle!.inverterByCustomerId[r.id!]!,
                    ),
                    icon: const Icon(Icons.download_rounded, size: 15),
                    label: const Text('Inverter Photo'),
                  ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => _openGpsSheet(r),
                  icon: const Icon(Icons.edit_location_alt, size: 15),
                  label: const Text('GPS Details'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
