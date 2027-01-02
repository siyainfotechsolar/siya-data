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
import 'login_screen.dart';
import 'pm_inverter_form_mobile_screen.dart';

enum _CollectorModule { siteGps, inverterData }

/// Simple, modular SIYA ONE Data Collector Dashboard focused strictly on
/// field data collection (Customer Site GPS Location & Inverter Data, with
/// room for future modules) without exposing CRM, Payments, Leads, or Admin screens.
class DataCollectorDashboardScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<ConsumerRecord>? initialGpsRecordsForTesting;
  final List<PmCompletedInstallationItem>? initialInverterItemsForTesting;

  const DataCollectorDashboardScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialGpsRecordsForTesting,
    this.initialInverterItemsForTesting,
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
  String _invFilter = 'pending'; // 'pending', 'completed', 'all'
  String _query = '';

  bool _isLoading = true;
  bool _isExporting = false;
  String? _error;

  List<ConsumerRecord> _gpsRecords = [];
  List<PmCompletedInstallationItem> _inverterItems = [];
  List<String> _manufacturers = List<String>.of(PmInverterManufacturer.defaultList);

  DateTime? _lastBackPressTime;
  RealtimeChannel? _rtChannel;

  PmInverterRepository get _repo => PmInverterRepository(SupabaseService.client);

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
      widget.initialGpsRecordsForTesting != null ||
      widget.initialInverterItemsForTesting != null;

  @override
  void initState() {
    super.initState();
    _activeModule =
        _canViewGps ? _CollectorModule.siteGps : _CollectorModule.inverterData;
    if (_isTestMode) {
      _gpsRecords = List<ConsumerRecord>.of(
        widget.initialGpsRecordsForTesting ?? const [],
      );
      _inverterItems = List<PmCompletedInstallationItem>.of(
        widget.initialInverterItemsForTesting ?? const [],
      );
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
      final results = await Future.wait<dynamic>([
        _canViewGps
            ? _repo.fetchEligibleGpsCustomers(onlyCollectionSites: false)
            : Future.value(<ConsumerRecord>[]),
        _canViewInverter
            ? _repo.fetchCompletedInstallationsWithInverterData(forSubVendor: false)
            : Future.value(<PmCompletedInstallationItem>[]),
        _canViewInverter
            ? _repo.fetchManufacturers()
            : Future.value(List<String>.of(PmInverterManufacturer.defaultList)),
      ]);
      if (!mounted) return;
      setState(() {
        _gpsRecords = results[0] as List<ConsumerRecord>;
        _inverterItems = results[1] as List<PmCompletedInstallationItem>;
        _manufacturers = results[2] as List<String>;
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
    var list = _gpsRecords.where((r) {
      if (_gpsFilter == 'pending' && r.hasSiteGps) return false;
      if (_gpsFilter == 'saved' && !r.hasSiteGps) return false;
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.consumerNo.toLowerCase().contains(q) ||
          r.displayVillage.toLowerCase().contains(q) ||
          (r.mobile ?? '').toLowerCase().contains(q) ||
          (r.address ?? '').toLowerCase().contains(q);
    }).toList();

    list.sort((a, b) {
      final ap = a.hasSiteGps ? 1 : 0;
      final bp = b.hasSiteGps ? 1 : 0;
      if (ap != bp) return ap.compareTo(bp);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<PmCompletedInstallationItem> get _filteredInverterItems {
    final searched = PmInverterEngine.searchItems(_inverterItems, _query);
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
    final pendingList =
        _inverterItems.where((i) => i.inverterRecord == null).toList();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PmInverterFormMobileScreen(
          initialCustomer: item,
          pendingCustomers: pendingList.isNotEmpty ? pendingList : [item],
          initialManufacturers: _manufacturers,
          isAdmin: false,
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
          : await _repo.resolveAllSignedUrls(_inverterItems);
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
    final gpsSavedCount = _gpsRecords.where((r) => r.hasSiteGps).length;
    final gpsPendingCount = _gpsRecords.length - gpsSavedCount;
    final invCompletedCount =
        _inverterItems.where((i) => i.inverterRecord != null).length;
    final invPendingCount = _inverterItems.length - invCompletedCount;
    final totalSitesCount = _gpsRecords.isNotEmpty || _inverterItems.isNotEmpty
        ? math.max(_gpsRecords.length, _inverterItems.length)
        : 0;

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
                              '$gpsSavedCount/${_gpsRecords.length}',
                              _sky,
                            ),
                          ],
                          if (_canViewInverter) ...[
                            const SizedBox(width: 8),
                            _kpiTile(
                              'Inverter Done',
                              '$invCompletedCount/${_inverterItems.length}',
                              _emerald,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),

                      // 2. Modular Collection Switcher (extensible for future modules)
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

                      // 3. Search Box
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

                      // 4. Module Sub-Filters + Action
                      if (_activeModule == _CollectorModule.siteGps)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: Text('All Sites (${_gpsRecords.length})'),
                                selected: _gpsFilter == 'all',
                                onSelected: (_) => setState(() => _gpsFilter = 'all'),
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
                                      label: Text('Completed ($invCompletedCount)'),
                                      selected: _invFilter == 'completed',
                                      onSelected: (_) =>
                                          setState(() => _invFilter = 'completed'),
                                    ),
                                    const SizedBox(width: 6),
                                    ChoiceChip(
                                      label: Text('All (${_inverterItems.length})'),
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
              const SliverToBoxAdapter(child: SizedBox(height: 36)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGpsListSliver() {
    final items = _filteredGpsRecords;
    if (items.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text(
            'No customer sites found for GPS collection.',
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
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openGpsSheet(r),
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
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: _navy,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: hasGps
                                ? const Color(0xFFD1FAE5)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            hasGps ? 'GPS Saved' : 'GPS Pending',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: hasGps
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'C.No: ${r.consumerNo} • Village: ${r.displayVillage}'
                      '${(r.systemCapacity ?? '').isNotEmpty ? " • ${r.systemCapacity}" : ""}',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                    ),
                    if ((r.mobile ?? '').trim().isNotEmpty)
                      Text(
                        'Mobile: ${r.mobile!.trim()}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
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
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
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
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              leading: CircleAvatar(
                backgroundColor:
                    isDone ? _emerald.withValues(alpha: 0.14) : _amber.withValues(alpha: 0.15),
                child: Icon(
                  isDone ? Icons.verified_rounded : Icons.qr_code_scanner_rounded,
                  color: isDone ? _emerald : _amber,
                ),
              ),
              title: Text(
                item.customerName,
                style: const TextStyle(fontWeight: FontWeight.w700, color: _navy),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('C.No: ${item.normalizedConsumerNo} • ${item.displayVillage}'),
                  if (item.systemCapacity.isNotEmpty) Text('Capacity: ${item.systemCapacity}'),
                  if (isDone)
                    Text(
                      '${inv.manufacturerName} • S/N: ${inv.serialNumber}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: _emerald,
                      ),
                    ),
                ],
              ),
              trailing: _canEditInverter
                  ? FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: isDone ? _navy : _emerald,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _openInverterForm(item),
                      child: Text(isDone ? 'Edit' : 'Upload'),
                    )
                  : Chip(
                      label: Text(isDone ? 'Saved' : 'Pending', style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                    ),
              onTap: _canEditInverter ? () => _openInverterForm(item) : null,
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
