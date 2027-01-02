import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/supabase_service.dart';
import '../widgets/customer_gps_location_card.dart';
import '../widgets/pm_inverter_form_dialog.dart';
import 'pm_inverter_screen.dart';

enum _WebCollectorModule { siteCollection, inverterData }

/// Simple, modular SIYA ONE Web Data Collector Dashboard strictly scoped to
/// the Collector's assigned villages, supporting Customer Site Collection,
/// GPS capture/update, Direct Customer Call, and Inverter Data Upload.
class DataCollectorWebDashboardScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<ConsumerRecord>? initialGpsRecordsForTesting;
  final List<PmCompletedInstallationItem>? initialInverterItemsForTesting;
  final CollectorAssignedWorkspace? initialWorkspaceForTesting;

  const DataCollectorWebDashboardScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialGpsRecordsForTesting,
    this.initialInverterItemsForTesting,
    this.initialWorkspaceForTesting,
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
  static const Color _amber = Color(0xFFD97706);

  final TextEditingController _searchCtrl = TextEditingController();

  late _WebCollectorModule _activeModule;
  String _gpsFilter = 'all'; // 'all', 'pending', 'saved'
  String? _selectedVillageKey;
  String _query = '';
  bool _isLoading = true;
  String? _error;

  List<PmVillage> _assignedVillages = [];
  List<PmBranch> _branches = [];
  List<ConsumerRecord> _gpsRecords = [];
  Map<String, PmInverterRecord> _inverterByCustomerId = {};
  List<PmCompletedInstallationItem> _inverterItems = [];
  List<String> _manufacturers = List<String>.of(PmInverterManufacturer.defaultList);

  PmInverterRepository get _invRepo =>
      PmInverterRepository(SupabaseService.client);
  DataCollectorRepository get _dcRepo =>
      DataCollectorRepository(SupabaseService.client);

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
    _activeModule = _canViewGps
        ? _WebCollectorModule.siteCollection
        : _WebCollectorModule.inverterData;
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
      final uid = widget.userProfile?['id']?.toString() ??
          SupabaseService.currentUser?.id ??
          '';
      final results = await Future.wait<dynamic>([
        _canViewGps && uid.isNotEmpty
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
      final invItems = (results[1] as List<PmCompletedInstallationItem>)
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
        _inverterItems = invItems;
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
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.consumerNo.toLowerCase().contains(q) ||
          r.displayVillage.toLowerCase().contains(q) ||
          (r.mobile ?? '').toLowerCase().contains(q);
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

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openAddOrEditSiteDialog({ConsumerRecord? existing}) async {
    if (_assignedVillages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No villages assigned to your account. Contact Admin.'),
        ),
      );
      return;
    }

    final existingInv =
        existing?.id != null ? _inverterByCustomerId[existing!.id!] : null;

    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final mobileCtrl = TextEditingController(text: existing?.mobile ?? '');
    final cnoCtrl = TextEditingController(text: existing?.consumerNo ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final latCtrl = TextEditingController(
      text: existing?.siteLatitude != null
          ? SiteGpsHelper.formatCoordinate(existing!.siteLatitude!)
          : '',
    );
    final lngCtrl = TextEditingController(
      text: existing?.siteLongitude != null
          ? SiteGpsHelper.formatCoordinate(existing!.siteLongitude!)
          : '',
    );
    final capCtrl = TextEditingController(
      text: (existingInv?.systemCapacity.trim().isNotEmpty == true)
          ? existingInv!.systemCapacity.trim()
          : (existing?.systemCapacity ?? ''),
    );
    final serialCtrl = TextEditingController(text: existingInv?.serialNumber ?? '');

    String? manufacturer = (existingInv != null && existingInv.manufacturerName.trim().isNotEmpty)
        ? existingInv.manufacturerName
        : null;
    var manufacturers = PmInverterManufacturer.mergeOptions(_manufacturers, manufacturer);
    Uint8List? newJpegBytes;
    String? newJpegName;

    String villageId = _assignedVillages.first.id;
    if (existing != null) {
      final exKey = DataCollectorEngine.recordVillageKey(existing);
      for (final v in _assignedVillages) {
        if (DataCollectorEngine.normalizeVillageKey(v.name) == exKey) {
          villageId = v.id;
          break;
        }
      }
    }

    bool saving = false;
    String? dialogError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null
              ? 'Collect Customer Site (GPS & Inverter)'
              : 'Update Customer Site (GPS & Inverter)'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (dialogError != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(dialogError!, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
                      ),
                    Text(
                      existing == null
                          ? '1. Customer Details'
                          : '1. Customer Details (Locked — Read Only)',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: _navy),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: villageId,
                      decoration: InputDecoration(
                        labelText: 'Assigned Village *',
                        border: const OutlineInputBorder(),
                        filled: existing != null,
                        fillColor: existing != null ? const Color(0xFFF8FAFC) : null,
                      ),
                      items: _assignedVillages
                          .map((v) => DropdownMenuItem(value: v.id, child: Text(v.name)))
                          .toList(),
                      onChanged: (saving || existing != null)
                          ? null
                          : (v) {
                              if (v != null) setS(() => villageId = v);
                            },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: nameCtrl,
                      readOnly: existing != null,
                      enabled: existing == null,
                      decoration: InputDecoration(
                        labelText: 'Customer Name *',
                        border: const OutlineInputBorder(),
                        filled: existing != null,
                        fillColor: existing != null ? const Color(0xFFF8FAFC) : null,
                      ),
                      validator: (v) => existing != null
                          ? null
                          : ((v == null || v.trim().isEmpty) ? 'Required' : null),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: mobileCtrl,
                            readOnly: existing != null,
                            enabled: existing == null,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: 'Mobile Number *',
                              border: const OutlineInputBorder(),
                              filled: existing != null,
                              fillColor: existing != null ? const Color(0xFFF8FAFC) : null,
                            ),
                            validator: (v) {
                              if (existing != null) return null;
                              final d = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                              return d.length < 10 ? 'Enter valid 10-digit mobile' : null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: cnoCtrl,
                            readOnly: existing != null,
                            enabled: existing == null,
                            decoration: InputDecoration(
                              labelText: 'Consumer Number *',
                              border: const OutlineInputBorder(),
                              filled: existing != null,
                              fillColor: existing != null ? const Color(0xFFF8FAFC) : null,
                            ),
                            validator: (v) => existing != null
                                ? null
                                : (ConsumerNoNormalizer.normalize(v).isEmpty ? 'Required' : null),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: addressCtrl,
                      readOnly: existing != null,
                      enabled: existing == null,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: 'Site Address',
                        border: const OutlineInputBorder(),
                        filled: existing != null,
                        fillColor: existing != null ? const Color(0xFFF8FAFC) : null,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _canEditGps ? '2. GPS Details * (Compulsory)' : '2. GPS Details',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: _sky),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: latCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Latitude',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: lngCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Longitude',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_canEditInverter && existingInv == null) ...[
                      const SizedBox(height: 14),
                      const Text(
                        '3. Inverter Details (Optional — leave empty if pending)',
                        style: TextStyle(fontWeight: FontWeight.w800, color: _emerald),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: manufacturer,
                              decoration: const InputDecoration(
                                labelText: 'Manufacturer Name',
                                border: OutlineInputBorder(),
                              ),
                              items: manufacturers
                                  .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                  .toList(),
                              onChanged: saving
                                  ? null
                                  : (v) => setS(() => manufacturer = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: capCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Inverter Capacity (kW)',
                                hintText: 'e.g. 3 kW, 5 kW',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: serialCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Inverter Serial Number',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: saving
                                ? null
                                : () async {
                                    final picked = await FilePicker.platform.pickFiles(
                                      type: FileType.image,
                                      withData: true,
                                    );
                                    final f = picked?.files.firstOrNull;
                                    if (f == null || f.bytes == null) return;
                                    final jpg = normalizeToJpegBytes(f.bytes!, f.name);
                                    if (jpg == null) {
                                      setS(() => dialogError = 'Invalid photo format.');
                                      return;
                                    }
                                    setS(() {
                                      newJpegBytes = jpg;
                                      newJpegName = f.name;
                                      dialogError = null;
                                    });
                                  },
                            icon: const Icon(Icons.upload_file_rounded, size: 17),
                            label: Text(newJpegName ?? (existingInv != null ? 'Replace JPEG' : 'Upload JPEG')),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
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
                      if (!formKey.currentState!.validate()) return;
                      final localDup = DataCollectorEngine.findDuplicateByConsumerNo(
                        _gpsRecords,
                        cnoCtrl.text.trim(),
                        excludeCustomerId: existing?.id,
                      );
                      if (localDup != null) {
                        setS(() => dialogError =
                            'Duplicate blocked: Consumer Number already belongs to ${localDup.name}. Open that site instead.');
                        return;
                      }
                      final latText = latCtrl.text.trim();
                      final lngText = lngCtrl.text.trim();
                      if (_canEditGps && (latText.isEmpty || lngText.isEmpty)) {
                        setS(() => dialogError =
                            'Site GPS Location is compulsory. Please enter valid Latitude and Longitude.');
                        return;
                      }
                      double? lat;
                      double? lng;
                      if (latText.isNotEmpty || lngText.isNotEmpty) {
                        lat = double.tryParse(latText);
                        lng = double.tryParse(lngText);
                        final err = SiteGpsHelper.validateCoordinates(
                          latitude: lat,
                          longitude: lng,
                          isManual: true,
                        );
                        if (err != null) {
                          setS(() => dialogError = err);
                          return;
                        }
                      }

                      final saveInv = _canEditInverter &&
                          existingInv == null &&
                          (manufacturer != null ||
                              serialCtrl.text.trim().isNotEmpty ||
                              newJpegBytes != null);
                      if (saveInv) {
                        final invErr = PmInverterEngine.validateSubmission(
                          customerId: existing?.id ?? 'pending-new',
                          manufacturerName: manufacturer,
                          serialNumber: serialCtrl.text.trim(),
                          newPhotoBytes: newJpegBytes,
                          newPhotoFileName: newJpegName,
                          existingPhotoStoragePath: existingInv?.photoStoragePath,
                        );
                        if (invErr != null) {
                          setS(() => dialogError = invErr);
                          return;
                        }
                      }

                      setS(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        final savedCustomer = await _dcRepo.upsertCollectedSite(
                          name: nameCtrl.text.trim(),
                          mobile: mobileCtrl.text.trim(),
                          consumerNo: cnoCtrl.text.trim(),
                          villageId: villageId,
                          address: addressCtrl.text.trim(),
                          latitude: lat,
                          longitude: lng,
                          gpsSource: 'manual',
                          existingCustomerId: existing?.id,
                          systemCapacity: capCtrl.text.trim(),
                        );
                        if (saveInv && savedCustomer.id != null) {
                          final vName = _assignedVillages
                              .firstWhere((v) => v.id == villageId, orElse: () => _assignedVillages.first)
                              .name;
                          await _invRepo.saveInverterRecord(
                            customer: PmCompletedInstallationItem(
                              customerId: savedCustomer.id!,
                              consumerNo: savedCustomer.consumerNo,
                              customerName: savedCustomer.name,
                              mobile: savedCustomer.mobile ?? '',
                              villageName: vName,
                              address: savedCustomer.address ?? '',
                              systemCapacity: capCtrl.text.trim(),
                              inverterRecord: existingInv,
                            ),
                            manufacturerName: manufacturer!,
                            serialNumber: serialCtrl.text.trim(),
                            isAdmin: false,
                            newJpegBytes: newJpegBytes,
                            newFileName: newJpegName,
                            overrideCapacityKw: capCtrl.text.trim(),
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadAll();
                      } catch (e) {
                        setS(() {
                          saving = false;
                          dialogError = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Site'),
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
    final gpsSaved = scopedGpsRecords.where((r) => r.hasSiteGps).length;
    final gpsPending = scopedGpsRecords.length - gpsSaved;
    final sitesPending = scopedGpsRecords
        .where((r) => !DataCollectorEngine.isSiteCollected(
              r,
              inverterByCustomerId: _inverterByCustomerId,
            ))
        .length;
    final invDone = scopedInverterItems.where((i) => i.inverterRecord != null).length;
    final invPending = scopedInverterItems.length - invDone;
    final totalSites = scopedGpsRecords.isNotEmpty || scopedInverterItems.isNotEmpty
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

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                      'Assigned Villages: ${_assignedVillages.length} • Field Data Collection (Site Collection, GPS & Inverter Data)',
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
              if (_canEditGps && _assignedVillages.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _emerald),
                    onPressed: () => _openAddOrEditSiteDialog(),
                    icon: const Icon(Icons.add_location_alt_rounded, size: 18),
                    label: const Text('Collect New Site'),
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
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _kpiCard('Assigned Villages', '${_assignedVillages.length}', Icons.location_city_rounded, _navy),
                _kpiCard('Total Loaded Sites', '$totalSites', Icons.domain_rounded, _navy),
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
            if (villageStats.isNotEmpty) ...[
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: villageStats.map((vs) {
                    final k = DataCollectorEngine.normalizeVillageKey(vs.villageName);
                    final selected = _selectedVillageKey == k;
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: InkWell(
                        onTap: () => setState(() {
                          _selectedVillageKey = selected ? null : k;
                        }),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 240,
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
                                style: const TextStyle(fontWeight: FontWeight.w800, color: _navy),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Total: ${vs.totalSitesLabel} • Collected: ${vs.sitesCollected}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              Text(
                                'Sites Pending: ${vs.sitesPendingLabel}',
                                style: const TextStyle(fontSize: 11.5, color: _amber, fontWeight: FontWeight.w600),
                              ),
                              Text(
                                'GPS Done: ${vs.gpsCollected} • Pending: ${vs.gpsPendingLabel}',
                                style: const TextStyle(fontSize: 11.5, color: _sky),
                              ),
                              Text(
                                'Inverter Done: ${vs.inverterCollected} • Pending: ${vs.inverterPendingLabel}',
                                style: const TextStyle(fontSize: 11.5, color: _emerald),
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
            const SizedBox(height: 14),

            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                if (_canViewGps)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.location_on_rounded,
                      size: 18,
                      color: _activeModule == _WebCollectorModule.siteCollection
                          ? Colors.white
                          : _sky,
                    ),
                    label: Text('Site Collection & GPS (${scopedGpsRecords.length})'),
                    selected: _activeModule == _WebCollectorModule.siteCollection,
                    selectedColor: _sky,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _activeModule == _WebCollectorModule.siteCollection
                          ? Colors.white
                          : _navy,
                    ),
                    onSelected: (_) => setState(
                        () => _activeModule = _WebCollectorModule.siteCollection),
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
                    label: Text('Inverter Data (${scopedInverterItems.length})'),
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
                      : (_activeModule == _WebCollectorModule.siteCollection && _canViewGps)
                          ? _buildGpsTableView(scopedGpsRecords.length, sitesPending, gpsSaved, gpsPending)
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

  Widget _buildGpsTableView(int scopedTotal, int sitesPending, int gpsSaved, int gpsPending) {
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
              width: 320,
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
              label: Text('All Sites ($scopedTotal)'),
              selected: _gpsFilter == 'all',
              onSelected: (_) => setState(() => _gpsFilter = 'all'),
            ),
            ChoiceChip(
              label: Text('Sites Pending ($sitesPending)'),
              selected: _gpsFilter == 'site_pending',
              onSelected: (_) => setState(() => _gpsFilter = 'site_pending'),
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
          child: _assignedVillages.isEmpty && !_isTestMode
              ? const Center(
                  child: Text(
                    'No villages assigned to your account yet. Please ask Admin to assign villages.',
                    style: TextStyle(color: Colors.black54),
                  ),
                )
              : rows.isEmpty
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
                          final inv = r.id != null ? _inverterByCustomerId[r.id!] : null;
                          final dialUrl = SiteGpsHelper.buildPhoneDialUrl(r.mobile);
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
                              '${hasGps ? " • GPS: Completed (${SiteGpsHelper.formatCoordinates(r.siteLatitude!, r.siteLongitude!)})" : " • GPS: Pending"}'
                              '${inv != null ? "\nInverter: Completed (${inv.manufacturerName} • ${inv.serialNumber})" : "\nInverter: Pending"}',
                            ),
                            isThreeLine: true,
                            trailing: Wrap(
                              spacing: 8,
                              children: [
                                if (dialUrl != null)
                                  OutlinedButton.icon(
                                    onPressed: () => _openUrl(dialUrl),
                                    icon: const Icon(Icons.call, size: 16, color: _emerald),
                                    label: const Text('Call'),
                                  ),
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
      width: 210,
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
