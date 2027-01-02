import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/push_notification_service.dart';
import '../services/supabase_service.dart';
import '../utils/back_navigation_helper.dart';
import '../widgets/customer_gps_location_card.dart';
import 'data_collector_site_form_screen.dart';
import 'login_screen.dart';
import 'pm_inverter_form_mobile_screen.dart';

enum _CollectorModule { siteGps, inverterData }

/// Simple, modular SIYA ONE Data Collector Dashboard focused strictly on
/// assigned villages & combined/separate GPS + Inverter Data collection.
class DataCollectorDashboardScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<ConsumerRecord>? initialGpsRecordsForTesting;
  final List<PmCompletedInstallationItem>? initialInverterItemsForTesting;
  final CollectorAssignedWorkspace? initialWorkspaceForTesting;

  const DataCollectorDashboardScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialGpsRecordsForTesting,
    this.initialInverterItemsForTesting,
    this.initialWorkspaceForTesting,
  });

  @override
  State<DataCollectorDashboardScreen> createState() =>
      _DataCollectorDashboardScreenState();
}

class _DataCollectorDashboardScreenState
    extends State<DataCollectorDashboardScreen> {
  static const Color _navy = Color(0xFF0F2D69);
  static const Color _emerald = Color(0xFF059669);
  static const Color _sky = Color(0xFF0284C7);
  static const Color _amber = Color(0xFFD97706);

  final TextEditingController _searchCtrl = TextEditingController();

  late _CollectorModule _activeModule;
  String _gpsFilter = 'all'; // 'all', 'pending', 'saved'
  String? _selectedVillageKey;
  String _invFilter = 'pending'; // 'pending', 'completed', 'all'
  String _query = '';

  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;

  List<PmVillage> _assignedVillages = [];
  List<PmBranch> _branches = [];
  List<ConsumerRecord> _gpsRecords = [];
  Map<String, PmInverterRecord> _inverterByCustomerId = {};
  List<PmCompletedInstallationItem> _inverterItems = [];
  List<String> _manufacturers = List<String>.of(PmInverterManufacturer.defaultList);

  DateTime? _lastBackPressTime;
  RealtimeChannel? _rtChannel;

  PmInverterRepository get _invRepo => PmInverterRepository(SupabaseService.client);
  DataCollectorRepository get _dcRepo => DataCollectorRepository(SupabaseService.client);

  Map<String, dynamic>? get _permsMap {
    final raw = widget.userProfile?['permissions'];
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  bool get _canViewGps =>
      UserRole.hasDataCollectorModuleAccess(_permsMap, 'site_gps');
  bool get _canEditGps => UserRole.hasDataCollectorModuleAccess(
        _permsMap,
        'site_gps',
        requireEdit: true,
      );
  bool get _canViewInverter =>
      UserRole.hasDataCollectorModuleAccess(_permsMap, 'pm_inverter');
  bool get _canEditInverter => UserRole.hasDataCollectorModuleAccess(
        _permsMap,
        'pm_inverter',
        requireEdit: true,
      );

  bool get _isTestMode =>
      widget.initialWorkspaceForTesting != null ||
      widget.initialGpsRecordsForTesting != null ||
      widget.initialInverterItemsForTesting != null;

  @override
  void initState() {
    super.initState();
    _activeModule =
        _canViewGps ? _CollectorModule.siteGps : _CollectorModule.inverterData;
    if (_isTestMode) {
      if (widget.initialWorkspaceForTesting != null) {
        final ws = widget.initialWorkspaceForTesting!;
        _assignedVillages = ws.assignedVillages;
        _branches = ws.branches;
        _gpsRecords = ws.sites;
        _inverterByCustomerId = Map<String, PmInverterRecord>.of(ws.inverterByCustomerId);
        _manufacturers = ws.manufacturers;
      } else {
        _gpsRecords = List<ConsumerRecord>.of(
          widget.initialGpsRecordsForTesting ?? const [],
        );
      }
      _inverterItems = List<PmCompletedInstallationItem>.of(
        widget.initialInverterItemsForTesting ?? const [],
      );
      for (final item in _inverterItems) {
        if (item.inverterRecord != null && item.customerId.isNotEmpty) {
          _inverterByCustomerId[item.customerId] = item.inverterRecord!;
        }
      }
      _isLoading = false;
      return;
    }
    _loadAll();
    try {
      _rtChannel = _invRepo.subscribeToInverterUpdates(() {
        if (mounted) _loadAll(silent: true);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _rtChannel?.unsubscribe();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (_isTestMode) return;
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final uid = widget.userProfile?['id']?.toString() ??
          SupabaseService.currentUser?.id ??
          '';
      final results = await Future.wait<dynamic>([
        uid.isNotEmpty
            ? _dcRepo.fetchAssignedWorkspace(uid)
            : Future.value(
                const CollectorAssignedWorkspace(
                  assignedVillages: [],
                  branches: [],
                  sites: [],
                ),
              ),
        _canViewInverter
            ? _invRepo.fetchCompletedInstallationsWithInverterData(forSubVendor: false)
            : Future.value(<PmCompletedInstallationItem>[]),
      ]);
      if (!mounted) return;
      final ws = results[0] as CollectorAssignedWorkspace;
      final assignedKeys = ws.assignedVillages
          .map((v) => DataCollectorEngine.normalizeVillageKey(v.name))
          .where((k) => k.isNotEmpty)
          .toSet();
      final scopedInv = (results[1] as List<PmCompletedInstallationItem>)
          .where((i) =>
              assignedKeys.isNotEmpty &&
              assignedKeys.contains(
                DataCollectorEngine.normalizeVillageKey(i.villageName),
              ))
          .toList();

      setState(() {
        _assignedVillages = ws.assignedVillages;
        _branches = ws.branches;
        _gpsRecords = ws.sites;
        _inverterByCustomerId = Map<String, PmInverterRecord>.of(ws.inverterByCustomerId);
        _manufacturers = ws.manufacturers;
        _inverterItems = scopedInv;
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

  List<ConsumerRecord> get _filteredGpsRecords {
    final list = _gpsRecords.where((r) {
      if (_selectedVillageKey != null &&
          DataCollectorEngine.recordVillageKey(r) != _selectedVillageKey) {
        return false;
      }
      if (_gpsFilter == 'site_pending' &&
          DataCollectorEngine.isSiteCollected(
            r,
            inverterByCustomerId: _inverterByCustomerId,
          )) {
        return false;
      }
      if (_gpsFilter == 'pending' && r.hasSiteGps) return false;
      if (_gpsFilter == 'saved' && !r.hasSiteGps) return false;
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      final inv = r.id != null ? _inverterByCustomerId[r.id!] : null;
      return r.name.toLowerCase().contains(q) ||
          r.consumerNo.toLowerCase().contains(q) ||
          r.displayVillage.toLowerCase().contains(q) ||
          (r.mobile ?? '').toLowerCase().contains(q) ||
          (r.address ?? '').toLowerCase().contains(q) ||
          (inv?.serialNumber ?? '').toLowerCase().contains(q);
    }).toList();

    list.sort((a, b) {
      final ac = DataCollectorEngine.isSiteCollected(
        a,
        inverterByCustomerId: _inverterByCustomerId,
      )
          ? 1
          : 0;
      final bc = DataCollectorEngine.isSiteCollected(
        b,
        inverterByCustomerId: _inverterByCustomerId,
      )
          ? 1
          : 0;
      if (ac != bc) return ac.compareTo(bc);
      final ap = a.hasSiteGps ? 1 : 0;
      final bp = b.hasSiteGps ? 1 : 0;
      if (ap != bp) return ap.compareTo(bp);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<PmCompletedInstallationItem> get _filteredInverterItems {
    final villageScoped = _selectedVillageKey == null
        ? _inverterItems
        : _inverterItems
            .where((i) =>
                DataCollectorEngine.normalizeVillageKey(i.villageName) ==
                _selectedVillageKey)
            .toList();
    final searched = PmInverterEngine.searchItems(villageScoped, _query);
    if (_invFilter == 'pending') {
      return searched.where((i) => i.inverterRecord == null).toList();
    }
    if (_invFilter == 'completed') {
      return searched.where((i) => i.inverterRecord != null).toList();
    }
    return searched;
  }

  Future<void> _signOut() async {
    await PushNotificationService.deactivateOnLogout();
    await SupabaseService.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MobileLoginScreen()),
      (_) => false,
    );
  }

  Future<void> _openUrl(String url, String fallbackError) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(fallbackError), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _shareLocation(ConsumerRecord record) async {
    if (!record.hasSiteGps) return;
    final msg = SiteGpsHelper.buildShareLocationMessage(
      customerName: record.name,
      consumerNo: record.consumerNo,
      mobile: record.mobile,
      village: record.displayVillage,
      address: record.address,
      latitude: record.siteLatitude!,
      longitude: record.siteLongitude!,
    );
    await SharePlus.instance.share(
      ShareParams(
        text: msg,
        subject: 'SIYA ONE Site Location - ${record.name}',
      ),
    );
  }

  Future<void> _openCombinedSiteForm({ConsumerRecord? existing}) async {
    final inv = existing?.id != null ? _inverterByCustomerId[existing!.id!] : null;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DataCollectorSiteFormScreen(
          villages: _assignedVillages,
          knownRecords: _gpsRecords,
          initialManufacturers: _manufacturers,
          existingCustomer: existing,
          existingInverterRecord: inv,
          preselectedVillageKey: _selectedVillageKey,
          canEditGps: _canEditGps,
          canEditInverter: _canEditInverter,
          isAdmin: false,
        ),
      ),
    );
    if (saved == true) {
      await _loadAll();
    }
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
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.55,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                active.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Consumer No: ${active.consumerNo} • Village: ${active.displayVillage}',
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              CustomerGpsLocationCard(
                record: active,
                canEdit: _canEditGps,
                onRecordUpdated: (updated) {
                  setSheetState(() => active = updated);
                  if (mounted) {
                    setState(() {
                      final idx = _gpsRecords.indexWhere(
                        (r) => r.id != null && r.id == updated.id,
                      );
                      if (idx >= 0) {
                        _gpsRecords[idx] = updated;
                      }
                    });
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openInverterForm(PmCompletedInstallationItem item) async {
    final gpsRec = _gpsRecords.where((r) => r.id == item.customerId).firstOrNull;
    final hydrated = (gpsRec != null && gpsRec.hasSiteGps && !item.hasSiteGps)
        ? item.copyWith(
            siteLatitude: gpsRec.siteLatitude,
            siteLongitude: gpsRec.siteLongitude,
            siteGpsAccuracyMeters: gpsRec.siteGpsAccuracyMeters,
            siteGpsSource: gpsRec.siteGpsSource,
          )
        : item;
    final pendingList =
        _inverterItems.where((i) => i.inverterRecord == null).toList();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PmInverterFormMobileScreen(
          initialCustomer: hydrated,
          pendingCustomers: pendingList.isNotEmpty ? pendingList : [hydrated],
          initialManufacturers: _manufacturers,
          isAdmin: false,
          requireSiteGps: _canEditGps,
        ),
      ),
    );
    if (saved == true) {
      await _loadAll();
    }
  }

  Future<void> _exportInverterExcel() async {
    if (_isExporting || _inverterItems.isEmpty) return;
    setState(() => _isExporting = true);
    try {
      final urlMap = _isTestMode
          ? const <String, String>{}
          : await _invRepo.resolveAllSignedUrls(_inverterItems);
      final bytes = PmInverterEngine.buildInverterExcelBytes(
        _inverterItems,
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

  @override
  Widget build(BuildContext context) {
    final hasAnyModule = _canViewGps || _canViewInverter;
    final scopedGpsRecords = _selectedVillageKey == null
        ? _gpsRecords
        : _gpsRecords
            .where((r) =>
                DataCollectorEngine.recordVillageKey(r) == _selectedVillageKey)
            .toList();
    final scopedInverterItems = _selectedVillageKey == null
        ? _inverterItems
        : _inverterItems
            .where((i) =>
                DataCollectorEngine.normalizeVillageKey(i.villageName) ==
                _selectedVillageKey)
            .toList();
    final gpsSavedCount = scopedGpsRecords.where((r) => r.hasSiteGps).length;
    final gpsPendingCount = scopedGpsRecords.length - gpsSavedCount;
    final sitesPendingCount = scopedGpsRecords
        .where((r) => !DataCollectorEngine.isSiteCollected(
              r,
              inverterByCustomerId: _inverterByCustomerId,
            ))
        .length;
    final invCompletedCount = scopedGpsRecords
        .where((r) => r.id != null && _inverterByCustomerId.containsKey(r.id!))
        .length;
    final invTabCompleted =
        (scopedInverterItems.isNotEmpty || _selectedVillageKey != null)
            ? scopedInverterItems.where((i) => i.inverterRecord != null).length
            : invCompletedCount;
    final invTabTotal =
        (scopedInverterItems.isNotEmpty || _selectedVillageKey != null)
            ? scopedInverterItems.length
            : scopedGpsRecords.length;
    final invPendingCount = math.max(0, invTabTotal - invTabCompleted);
    final totalSitesCount =
        scopedGpsRecords.isNotEmpty || scopedInverterItems.isNotEmpty
            ? math.max(scopedGpsRecords.length, scopedInverterItems.length)
            : 0;
    final villageStats = _assignedVillages.isEmpty
        ? const <DataCollectorVillageStats>[]
        : DataCollectorEngine.computeVillageStats(
            villages: _assignedVillages,
            branches: _branches,
            records: _gpsRecords,
            inverterByCustomerId: _inverterByCustomerId,
            includeUnlistedCollectedVillages: false,
          );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        BackNavigationHelper.handleDoubleBackPress(
          context: context,
          lastBackPressTime: _lastBackPressTime,
          onTimeUpdated: (t) => _lastBackPressTime = t,
        );
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
          elevation: 0,
          titleSpacing: 16,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.fact_check_rounded, size: 20, color: Colors.white),
              ),
              const SizedBox(width: 10),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SIYA ONE',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Data Collector Dashboard',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _isLoading ? null : () => _loadAll(),
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Sign Out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        floatingActionButton: (_canViewGps &&
                _canEditGps &&
                _activeModule == _CollectorModule.siteGps &&
                _assignedVillages.isNotEmpty)
            ? FloatingActionButton.extended(
                backgroundColor: _emerald,
                foregroundColor: Colors.white,
                onPressed: () => _openCombinedSiteForm(),
                icon: const Icon(Icons.add_location_alt_rounded),
                label: const Text('Collect Site'),
              )
            : null,
        body: !hasAnyModule
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 48, color: Colors.amber.shade800),
                          const SizedBox(height: 12),
                          const Text(
                            'No Data Collection Permissions Assigned',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Please ask Admin to enable Site GPS or Inverter Data permission for your login.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : RefreshIndicator(
                onRefresh: _loadAll,
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Simple KPI Strip
                            Row(
                              children: [
                                _kpiTile('Total Sites', '$totalSitesCount', _navy),
                                if (_canViewGps) ...[
                                  const SizedBox(width: 8),
                                  _kpiTile(
                                    'GPS Saved',
                                    '$gpsSavedCount/${scopedGpsRecords.length}',
                                    _sky,
                                  ),
                                ],
                                if (_canViewInverter) ...[
                                  const SizedBox(width: 8),
                                  _kpiTile(
                                    'Inverter Done',
                                    '$invTabCompleted/$invTabTotal',
                                    _emerald,
                                  ),
                                ],
                              ],
                            ),

                            // 2. Assigned Villages Section
                            if (villageStats.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  const Text(
                                    'ASSIGNED VILLAGES',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.7,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_selectedVillageKey != null)
                                    TextButton(
                                      onPressed: () => setState(() => _selectedVillageKey = null),
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      child: const Text('Show All Villages'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: villageStats.map((vs) {
                                    final k = DataCollectorEngine.normalizeVillageKey(vs.villageName);
                                    final selected = _selectedVillageKey == k;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: InkWell(
                                        onTap: () => setState(() {
                                          _selectedVillageKey = selected ? null : k;
                                        }),
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          width: 225,
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: selected ? const Color(0xFFEFF6FF) : Colors.white,
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: selected ? _sky : Colors.grey.shade300,
                                              width: selected ? 1.8 : 1,
                                            ),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                vs.villageName,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 13.5,
                                                  color: _navy,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                'Total: ${vs.totalSitesLabel} • Collected: ${vs.sitesCollected}',
                                                style: const TextStyle(fontSize: 11),
                                              ),
                                              Text(
                                                'Sites Pending: ${vs.sitesPendingLabel}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: _amber,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                'GPS Done: ${vs.gpsCollected} • Pending: ${vs.gpsPendingLabel}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: _sky,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                'Inverter Done: ${vs.inverterCollected} • Pending: ${vs.inverterPendingLabel}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: _emerald,
                                                  fontWeight: FontWeight.w600,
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
                            const SizedBox(height: 12),

                            // 3. Modular Collection Switcher
                            const Text(
                              'DATA COLLECTION MODULES',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                                color: Color(0xFF475569),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (_canViewGps)
                                  Expanded(
                                    child: _moduleCard(
                                      title: 'Site GPS',
                                      subtitle: '$gpsPendingCount pending',
                                      icon: Icons.location_on_rounded,
                                      accent: _sky,
                                      selected: _activeModule == _CollectorModule.siteGps,
                                      onTap: () => setState(() => _activeModule = _CollectorModule.siteGps),
                                    ),
                                  ),
                                if (_canViewGps && _canViewInverter)
                                  const SizedBox(width: 10),
                                if (_canViewInverter)
                                  Expanded(
                                    child: _moduleCard(
                                      title: 'Inverter Data',
                                      subtitle: '$invPendingCount pending',
                                      icon: Icons.solar_power_rounded,
                                      accent: _emerald,
                                      selected: _activeModule == _CollectorModule.inverterData,
                                      onTap: () => setState(
                                          () => _activeModule = _CollectorModule.inverterData),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            // 4. Search Box
                            TextField(
                              controller: _searchCtrl,
                              onChanged: (v) => setState(() => _query = v),
                              decoration: InputDecoration(
                                hintText: _activeModule == _CollectorModule.siteGps
                                    ? 'Search customer, consumer no, village, mobile...'
                                    : 'Search customer, consumer no, village, serial no...',
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _query.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() => _query = '');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: Colors.grey.shade300),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: Colors.grey.shade300),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),

                            // 5. Module Sub-Filters + Action
                            if (_activeModule == _CollectorModule.siteGps)
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: Text('All Sites (${scopedGpsRecords.length})'),
                                      selected: _gpsFilter == 'all',
                                      onSelected: (_) => setState(() => _gpsFilter = 'all'),
                                    ),
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: Text('Sites Pending ($sitesPendingCount)'),
                                      selected: _gpsFilter == 'site_pending',
                                      onSelected: (_) =>
                                          setState(() => _gpsFilter = 'site_pending'),
                                    ),
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: Text('GPS Pending ($gpsPendingCount)'),
                                      selected: _gpsFilter == 'pending',
                                      onSelected: (_) => setState(() => _gpsFilter = 'pending'),
                                    ),
                                    const SizedBox(width: 8),
                                    ChoiceChip(
                                      label: Text('GPS Saved ($gpsSavedCount)'),
                                      selected: _gpsFilter == 'saved',
                                      onSelected: (_) => setState(() => _gpsFilter = 'saved'),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Row(
                                children: [
                                  Expanded(
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          ChoiceChip(
                                            label: Text('Pending ($invPendingCount)'),
                                            selected: _invFilter == 'pending',
                                            onSelected: (_) => setState(() => _invFilter = 'pending'),
                                          ),
                                          const SizedBox(width: 6),
                                          ChoiceChip(
                                            label: Text('Completed ($invTabCompleted)'),
                                            selected: _invFilter == 'completed',
                                            onSelected: (_) =>
                                                setState(() => _invFilter = 'completed'),
                                          ),
                                          const SizedBox(width: 6),
                                          ChoiceChip(
                                            label: Text('All ($invTabTotal)'),
                                            selected: _invFilter == 'all',
                                            onSelected: (_) => setState(() => _invFilter = 'all'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton.filledTonal(
                                    tooltip: 'Export Inverter Excel',
                                    onPressed: _isExporting || _inverterItems.isEmpty
                                        ? null
                                        : _exportInverterExcel,
                                    icon: _isExporting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : const Icon(Icons.download_rounded),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_isLoading)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, style: const TextStyle(color: Colors.red)),
                                const SizedBox(height: 12),
                                FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (_activeModule == _CollectorModule.siteGps)
                      _buildGpsListSliver()
                    else
                      _buildInverterListSliver(),
                    const SliverToBoxAdapter(child: SizedBox(height: 84)),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildGpsListSliver() {
    if (_assignedVillages.isEmpty && widget.initialGpsRecordsForTesting == null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'No villages assigned yet.\nPlease ask Admin to assign your villages in Data Collector Logins.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54, fontSize: 14),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _loadAll,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh Villages'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final items = _filteredGpsRecords;
    if (items.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text(
            'No customer sites found. Tap "Collect Site" to add a customer.',
            style: TextStyle(color: Colors.black54),
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (ctx, idx) {
          final r = items[idx];
          final hasGps = r.hasSiteGps;
          final inv = r.id != null ? _inverterByCustomerId[r.id!] : null;
          final hasInv = inv != null;
          final dialUrl = SiteGpsHelper.buildPhoneDialUrl(r.mobile);
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: (_assignedVillages.isNotEmpty && (_canEditGps || _canEditInverter))
                  ? () => _openCombinedSiteForm(existing: r)
                  : () => _openGpsSheet(r),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: _navy,
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Separate tracking pills for GPS vs Inverter Data
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _pill(
                          hasGps ? 'GPS Completed' : 'GPS Pending',
                          done: hasGps,
                        ),
                        if (_canViewInverter)
                          _pill(
                            hasInv ? 'Inverter Completed' : 'Inverter Pending',
                            done: hasInv,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'C.No: ${r.consumerNo} • Village: ${r.displayVillage}'
                      '${(r.systemCapacity ?? '').isNotEmpty ? " • ${r.systemCapacity}" : ""}',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                    ),
                    if ((r.mobile ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            'Mobile: ${r.mobile!.trim()}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (dialUrl != null)
                            InkWell(
                              onTap: () => _openUrl(dialUrl, 'Unable to open phone dialer.'),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: _emerald),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.call, size: 13, color: _emerald),
                                    SizedBox(width: 4),
                                    Text(
                                      'Call',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: _emerald,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (hasGps) ...[
                      const SizedBox(height: 4),
                      Text(
                        'GPS: ${SiteGpsHelper.formatCoordinates(r.siteLatitude!, r.siteLongitude!)} '
                        '(${SiteGpsHelper.accuracyQualityLabel(r.siteGpsAccuracyMeters, source: r.siteGpsSource)})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _emerald,
                        ),
                      ),
                    ],
                    if (hasInv) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Inverter: ${inv.manufacturerName}'
                        '${inv.systemCapacity.isNotEmpty ? " (${inv.systemCapacity})" : ""} • S/N: ${inv.serialNumber}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _navy,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (_assignedVillages.isNotEmpty &&
                            (_canEditGps || _canEditInverter))
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _emerald,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _openCombinedSiteForm(existing: r),
                            icon: const Icon(Icons.edit_note_rounded, size: 17),
                            label: const Text('GPS & Inverter Form'),
                          ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: hasGps ? _navy : _sky,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _openGpsSheet(r),
                          icon: Icon(
                            _canEditGps
                                ? (hasGps ? Icons.edit_location_alt : Icons.my_location_rounded)
                                : Icons.visibility_outlined,
                            size: 16,
                          ),
                          label: Text(
                            _canEditGps
                                ? (hasGps ? 'Manage GPS' : 'Capture GPS')
                                : 'View GPS',
                          ),
                        ),
                        if (hasGps) ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _openUrl(
                              r.googleMapsNavigateUrl!,
                              'Unable to launch Google Maps.',
                            ),
                            icon: const Icon(Icons.directions_rounded, size: 16),
                            label: const Text('Navigate'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _shareLocation(r),
                            icon: const Icon(Icons.share_rounded, size: 16),
                            label: const Text('Share'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _pill(String label, {required bool done}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: done ? const Color(0xFFD1FAE5) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: done ? const Color(0xFF065F46) : const Color(0xFF92400E),
        ),
      ),
    );
  }

  Widget _buildInverterListSliver() {
    final items = _filteredInverterItems;
    if (items.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text(
            'No customer sites found in this Inverter filter.',
            style: TextStyle(color: Colors.black54),
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (ctx, idx) {
          final item = items[idx];
          final inv = item.inverterRecord;
          final isDone = inv != null;
          final gpsRec = _gpsRecords
              .where((r) => r.id == item.customerId)
              .firstOrNull;
          final hasGps = (gpsRec?.hasSiteGps ?? false) || item.hasSiteGps;
          final mobile = item.mobile.trim().isNotEmpty
              ? item.mobile.trim()
              : (gpsRec?.mobile?.trim() ?? '');
          final dialUrl = SiteGpsHelper.buildPhoneDialUrl(mobile);
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: (_canEditInverter && !isDone) ? () => _openInverterForm(item) : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: isDone
                              ? _emerald.withValues(alpha: 0.14)
                              : _amber.withValues(alpha: 0.15),
                          child: Icon(
                            isDone ? Icons.verified_rounded : Icons.qr_code_scanner_rounded,
                            size: 18,
                            color: isDone ? _emerald : _amber,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.customerName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                  color: _navy,
                                ),
                              ),
                              Text(
                                'C.No: ${item.normalizedConsumerNo} • ${item.displayVillage}'
                                '${item.systemCapacity.isNotEmpty ? " • ${item.systemCapacity}" : ""}',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _pill(hasGps ? 'GPS Completed' : 'GPS Pending', done: hasGps),
                        _pill(isDone ? 'Inverter Completed' : 'Inverter Pending', done: isDone),
                      ],
                    ),
                    if (mobile.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Text(
                            'Mobile: $mobile',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          if (dialUrl != null) ...[
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _openUrl(dialUrl, 'Unable to open phone dialer.'),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: _emerald),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.call, size: 13, color: _emerald),
                                    SizedBox(width: 4),
                                    Text(
                                      'Call',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: _emerald,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (isDone) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${inv.manufacturerName} • S/N: ${inv.serialNumber}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: _emerald,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (_canEditGps && gpsRec != null)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _openGpsSheet(gpsRec),
                            icon: Icon(
                              hasGps ? Icons.edit_location_alt : Icons.add_location_alt_rounded,
                              size: 16,
                            ),
                            label: Text(hasGps ? 'Update GPS' : 'Add GPS'),
                          ),
                        if (_canEditInverter && !isDone)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _emerald,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _openInverterForm(item),
                            icon: const Icon(Icons.upload_rounded, size: 16),
                            label: const Text('Upload Inverter'),
                          )
                        else if (isDone)
                          const Chip(
                            avatar: Icon(Icons.lock_outline_rounded, size: 14, color: Color(0xFF065F46)),
                            label: Text('Inverter Locked', style: TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _kpiTile(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _moduleCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : Colors.grey.shade300,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? accent : _navy,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
