import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/supabase_service.dart';
import '../widgets/customer_gps_location_card.dart';
import 'pm_inverter_screen.dart';

enum _WebCollectorModule { siteGps, inverterData }

/// Simple, modular SIYA ONE Web Data Collector Dashboard focused strictly on
/// authorized field data collection (Customer Site GPS Location & Inverter Data).
class DataCollectorWebDashboardScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<ConsumerRecord>? initialGpsRecordsForTesting;
  final List<PmCompletedInstallationItem>? initialInverterItemsForTesting;

  const DataCollectorWebDashboardScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialGpsRecordsForTesting,
    this.initialInverterItemsForTesting,
  });

  @override
  State<DataCollectorWebDashboardScreen> createState() =>
      _DataCollectorWebDashboardScreenState();
}

class _DataCollectorWebDashboardScreenState
    extends State<DataCollectorWebDashboardScreen> {
  static const Color _navy = Color(0xFF0F2D69);
  static const Color _emerald = Color(0xFF059669);
  static const Color _sky = Color(0xFF0284C7);

  final TextEditingController _searchCtrl = TextEditingController();

  late _WebCollectorModule _activeModule;
  String _gpsFilter = 'all'; // 'all', 'pending', 'saved'
  String _query = '';
  bool _isLoading = true;
  String? _error;

  List<ConsumerRecord> _gpsRecords = [];
  List<PmCompletedInstallationItem> _inverterItems = [];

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

  bool get _isTestMode =>
      widget.initialGpsRecordsForTesting != null ||
      widget.initialInverterItemsForTesting != null;

  @override
  void initState() {
    super.initState();
    _activeModule =
        _canViewGps ? _WebCollectorModule.siteGps : _WebCollectorModule.inverterData;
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
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    if (_isTestMode) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final futures = <Future<dynamic>>[
        _canViewGps
            ? _repo.fetchEligibleGpsCustomers(onlyCollectionSites: false)
            : Future.value(<ConsumerRecord>[]),
        _canViewInverter
            ? _repo.fetchCompletedInstallationsWithInverterData(forSubVendor: false)
            : Future.value(<PmCompletedInstallationItem>[]),
      ];
      final res = await Future.wait<dynamic>(futures);
      if (!mounted) return;
      setState(() {
        _gpsRecords = res[0] as List<ConsumerRecord>;
        _inverterItems = res[1] as List<PmCompletedInstallationItem>;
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
    final q = _query.trim().toLowerCase();
    final list = _gpsRecords.where((r) {
      if (_gpsFilter == 'pending' && r.hasSiteGps) return false;
      if (_gpsFilter == 'saved' && !r.hasSiteGps) return false;
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.consumerNo.toLowerCase().contains(q) ||
          r.displayVillage.toLowerCase().contains(q) ||
          (r.mobile ?? '').toLowerCase().contains(q);
    }).toList();

    list.sort((a, b) {
      final ap = a.hasSiteGps ? 1 : 0;
      final bp = b.hasSiteGps ? 1 : 0;
      if (ap != bp) return ap.compareTo(bp);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openGpsDialog(ConsumerRecord record) async {
    ConsumerRecord active = record;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('${active.name} — Site GPS Location'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: WebCustomerGpsLocationCard(
                record: active,
                canEdit: _canEditGps,
                onRecordUpdated: (updated) {
                  setS(() => active = updated);
                  if (mounted) {
                    setState(() {
                      final idx = _gpsRecords.indexWhere(
                        (r) => r.id != null && r.id == updated.id,
                      );
                      if (idx >= 0) _gpsRecords[idx] = updated;
                    });
                  }
                },
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasAnyModule = _canViewGps || _canViewInverter;
    final gpsSaved = _gpsRecords.where((r) => r.hasSiteGps).length;
    final gpsPending = _gpsRecords.length - gpsSaved;
    final invDone = _inverterItems.where((i) => i.inverterRecord != null).length;
    final invPending = _inverterItems.length - invDone;
    final totalSites = _gpsRecords.isNotEmpty || _inverterItems.isNotEmpty
        ? math.max(_gpsRecords.length, _inverterItems.length)
        : 0;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SIYA ONE — Data Collector Dashboard',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Field data collection portal (Site GPS Location & Inverter Data — Modular Access)',
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh Data',
                onPressed: _isLoading ? null : _loadAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (!hasAnyModule)
            Expanded(
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 48, color: Colors.amber.shade800),
                        const SizedBox(height: 12),
                        const Text(
                          'No Data Collection Permissions Assigned',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Please ask Admin to enable Site GPS or Inverter Data permission for your login.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else ...[
            // KPI Row
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _kpiCard('Total Sites', '$totalSites', Icons.domain_rounded, _navy),
                if (_canViewGps)
                  _kpiCard(
                    'GPS Saved / Pending',
                    '$gpsSaved / $gpsPending',
                    Icons.location_on_rounded,
                    _sky,
                  ),
                if (_canViewInverter)
                  _kpiCard(
                    'Inverter Done / Pending',
                    '$invDone / $invPending',
                    Icons.solar_power_rounded,
                    _emerald,
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Modular Switcher
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                if (_canViewGps)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.location_on_rounded,
                      size: 18,
                      color: _activeModule == _WebCollectorModule.siteGps
                          ? Colors.white
                          : _sky,
                    ),
                    label: Text('Site GPS Location (${_gpsRecords.length})'),
                    selected: _activeModule == _WebCollectorModule.siteGps,
                    selectedColor: _sky,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _activeModule == _WebCollectorModule.siteGps
                          ? Colors.white
                          : _navy,
                    ),
                    onSelected: (_) =>
                        setState(() => _activeModule = _WebCollectorModule.siteGps),
                  ),
                if (_canViewInverter)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.solar_power_rounded,
                      size: 18,
                      color: _activeModule == _WebCollectorModule.inverterData
                          ? Colors.white
                          : _emerald,
                    ),
                    label: Text('Inverter Data (${_inverterItems.length})'),
                    selected: _activeModule == _WebCollectorModule.inverterData,
                    selectedColor: _emerald,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _activeModule == _WebCollectorModule.inverterData
                          ? Colors.white
                          : _navy,
                    ),
                    onSelected: (_) => setState(
                        () => _activeModule = _WebCollectorModule.inverterData),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Module Body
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
                      : (_activeModule == _WebCollectorModule.siteGps && _canViewGps)
                          ? _buildGpsTableView(gpsSaved, gpsPending)
                          : PmInverterScreen(
                              userRole: widget.userRole,
                              userProfile: widget.userProfile,
                              initialItemsForTesting: widget.initialInverterItemsForTesting,
                            ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGpsTableView(int gpsSaved, int gpsPending) {
    final rows = _filteredGpsRecords;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search customer, consumer no, village, mobile...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            ChoiceChip(
              label: Text('All Sites (${_gpsRecords.length})'),
              selected: _gpsFilter == 'all',
              onSelected: (_) => setState(() => _gpsFilter = 'all'),
            ),
            ChoiceChip(
              label: Text('GPS Pending ($gpsPending)'),
              selected: _gpsFilter == 'pending',
              onSelected: (_) => setState(() => _gpsFilter = 'pending'),
            ),
            ChoiceChip(
              label: Text('GPS Saved ($gpsSaved)'),
              selected: _gpsFilter == 'saved',
              onSelected: (_) => setState(() => _gpsFilter = 'saved'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No customer sites match the current filter.'))
              : Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final r = rows[idx];
                      final hasGps = r.hasSiteGps;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: hasGps
                              ? const Color(0xFFD1FAE5)
                              : const Color(0xFFFEF3C7),
                          child: Icon(
                            hasGps ? Icons.location_on : Icons.location_searching,
                            color: hasGps
                                ? const Color(0xFF065F46)
                                : const Color(0xFF92400E),
                          ),
                        ),
                        title: Text(
                          '${r.name}  (${r.consumerNo})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Village: ${r.displayVillage} • Mob: ${r.mobile ?? "—"}'
                          '${hasGps ? "\nGPS: ${SiteGpsHelper.formatCoordinates(r.siteLatitude!, r.siteLongitude!)}" : " • GPS Pending"}',
                        ),
                        isThreeLine: hasGps,
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            if (hasGps)
                              OutlinedButton.icon(
                                onPressed: () => _openUrl(r.googleMapsNavigateUrl!),
                                icon: const Icon(Icons.directions_rounded, size: 16),
                                label: const Text('Navigate'),
                              ),
                            FilledButton.icon(
                              onPressed: () => _openGpsDialog(r),
                              icon: Icon(
                                _canEditGps
                                    ? Icons.edit_location_alt
                                    : Icons.visibility_outlined,
                                size: 16,
                              ),
                              label: Text(_canEditGps ? 'Manage GPS' : 'View GPS'),
                            ),
                          ],
                        ),
                        onTap: () => _openGpsDialog(r),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
