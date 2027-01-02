import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/push_notification_service.dart';
import '../services/site_gps_capture_service.dart';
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
  String? _savingGpsCustomerId;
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
          requireSiteGps: _isInverterCollector,
        ),
      ),
    );
    if (saved == true) _loadAll();
  }

  Future<void> _deleteInverter(PmCompletedInstallationItem item) async {
    if (!_isAdmin || item.inverterRecord == null) return;
    final inv = item.inverterRecord!;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Invalid Inverter Data?'),
        content: Text(
          'Customer: ${item.customerName}\n'
          'Serial No: ${inv.serialNumber}\n'
          'Manufacturer: ${inv.manufacturerName}\n\n'
          'This will remove the invalid inverter record and move the customer back to Pending so a fresh photo & serial number can be uploaded.',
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

  Future<void> _copySerial(String serial) async {
    final clean = serial.trim();
    if (clean.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Serial Number copied: $clean'),
        backgroundColor: const Color(0xFF059669),
      ),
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

  Future<void> _captureAndSaveGps(PmCompletedInstallationItem item) async {
    if (_savingGpsCustomerId != null) return;
    setState(() => _savingGpsCustomerId = item.customerId);
    try {
      final res = await SiteGpsCaptureService.captureLiveGps();
      if (!mounted) return;
      await _repo.saveCustomerSiteGps(
        customerId: item.customerId,
        latitude: res.latitude,
        longitude: res.longitude,
        accuracyMeters: res.accuracyMeters,
        source: 'gps',
      );
      if (!mounted) return;
      setState(() {
        _items = _items
            .map((e) => e.customerId == item.customerId
                ? e.copyWith(
                    siteLatitude: res.latitude,
                    siteLongitude: res.longitude,
                    siteGpsAccuracyMeters: res.accuracyMeters,
                    siteGpsSource: 'gps',
                  )
                : e)
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'GPS saved for ${item.customerName}: ${SiteGpsHelper.formatCoordinates(res.latitude, res.longitude)}',
          ),
          backgroundColor: const Color(0xFF059669),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('GPS save failed: ${e.toString().replaceAll("Exception: ", "")}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingGpsCustomerId = null);
    }
  }

  Future<void> _downloadPhoto(PmCompletedInstallationItem item) async {
    final inv = item.inverterRecord;
    if (inv == null) return;
    try {
      final bytes = await _repo.downloadPhotoBytes(inv);
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Inverter photo file not found.'),
              backgroundColor: Colors.red,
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
      await MobilePmSuryaGharService.exportAndShareBytes(
        bytes: bytes,
        fileName: fileName,
        subject: 'SIYA ONE - Inverter Photo ($fileName)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo download failed: $e'), backgroundColor: Colors.red),
        );
      }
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
            Row(
              children: [
                Expanded(child: Text('Serial Number: ${inv.serialNumber}')),
                IconButton(
                  tooltip: 'Copy Serial No',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _copySerial(inv.serialNumber),
                  icon: const Icon(Icons.copy_rounded, size: 17),
                ),
              ],
            ),
            Text('Consumer No: ${item.normalizedConsumerNo}'),
            Text('Village: ${item.displayVillage}'),
            if (inv.uploadedByName != null && inv.uploadedByName!.trim().isNotEmpty)
              Text('Uploaded By: ${inv.uploadedByName}'),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _downloadPhoto(item),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Download Photo'),
          ),
          if (_isAdmin)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _openForm(item);
              },
              child: const Text('Edit'),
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
          final mobile = item.mobile.trim();
          final dialUrl = SiteGpsHelper.buildPhoneDialUrl(mobile);
          final isSavingThisGps = _savingGpsCustomerId == item.customerId;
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
                    if (mobile.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Text(
                            'Mobile: $mobile',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (dialUrl != null) ...[
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _openUrl(dialUrl, 'Unable to open phone dialer.'),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: const Color(0xFF059669)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.call_rounded, size: 13, color: Color(0xFF059669)),
                                    SizedBox(width: 4),
                                    Text(
                                      'Call',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF059669),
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
                    if (item.hasSiteGps) ...[
                      const SizedBox(height: 4),
                      Text(
                        'GPS: ${SiteGpsHelper.formatCoordinates(item.siteLatitude!, item.siteLongitude!)} '
                        '(${SiteGpsHelper.accuracyQualityLabel(item.siteGpsAccuracyMeters, source: item.siteGpsSource)})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0284C7),
                        ),
                      ),
                    ],
                    if (inv != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${inv.manufacturerName} • S/N: ${inv.serialNumber}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy Serial No',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _copySerial(inv.serialNumber),
                            icon: const Icon(Icons.copy_rounded, size: 17, color: Color(0xFF0F2D69)),
                          ),
                        ],
                      ),
                      if (inv.updatedAt != null)
                        Text(
                          'Updated: ${_df.format(inv.updatedAt!.toLocal())}'
                          '${inv.uploadedByName != null && inv.uploadedByName!.trim().isNotEmpty ? " • ${inv.uploadedByName}" : ""}',
                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                        ),
                    ],
                    if (_canEdit || inv != null || item.hasSiteGps) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        alignment: WrapAlignment.end,
                        children: [
                          if (_canEdit)
                            OutlinedButton.icon(
                              onPressed: isSavingThisGps ? null : () => _captureAndSaveGps(item),
                              icon: isSavingThisGps
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Icon(
                                      item.hasSiteGps
                                          ? Icons.edit_location_alt_outlined
                                          : Icons.add_location_alt_rounded,
                                      size: 16,
                                    ),
                              label: Text(
                                isSavingThisGps
                                    ? 'Capturing...'
                                    : (item.hasSiteGps ? 'Update GPS' : 'Add GPS'),
                              ),
                            ),
                          if (item.hasSiteGps)
                            TextButton.icon(
                              onPressed: () => _openUrl(
                                item.googleMapsNavigateUrl!,
                                'Unable to launch Google Maps.',
                              ),
                              icon: const Icon(Icons.directions_rounded, size: 16),
                              label: const Text('Navigate'),
                            ),
                          if (inv != null) ...[
                            TextButton.icon(
                              onPressed: () => _copySerial(inv.serialNumber),
                              icon: const Icon(Icons.copy_rounded, size: 15),
                              label: const Text('Copy S/N'),
                            ),
                            TextButton.icon(
                              onPressed: () => _downloadPhoto(item),
                              icon: const Icon(Icons.download_rounded, size: 16),
                              label: const Text('Download Photo'),
                            ),
                            TextButton.icon(
                              onPressed: () => _showPhotoDialog(item),
                              icon: const Icon(Icons.photo_outlined, size: 16),
                              label: const Text('Preview Photo'),
                            ),
                          ],
                          if (_canEdit && (isPending || _isAdmin))
                            FilledButton.tonalIcon(
                              onPressed: () => _openForm(item),
                              icon: Icon(
                                isPending ? Icons.upload_rounded : Icons.edit_outlined,
                                size: 16,
                              ),
                              label: Text(isPending ? 'Upload Inverter' : 'Edit'),
                            )
                          else if (inv != null)
                            const Chip(
                              avatar: Icon(Icons.lock_outline_rounded, size: 14, color: Color(0xFF065F46)),
                              label: Text('Uploaded (Locked)', style: TextStyle(fontSize: 11.5)),
                              visualDensity: VisualDensity.compact,
                            ),
                          if (_isAdmin && inv != null)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red,
                                side: const BorderSide(color: Colors.redAccent),
                              ),
                              onPressed: () => _deleteInverter(item),
                              icon: const Icon(Icons.delete_outline_rounded, size: 16),
                              label: const Text('Delete'),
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
