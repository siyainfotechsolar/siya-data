import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_notification_service.dart';
import '../services/bank_loan_quotation_service.dart';
import '../services/margin_money_receipt_service.dart';
import '../services/msedcl_change_of_name_service.dart';
import '../services/push_notification_service.dart';
import '../services/sub_vendor_realtime_sync.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import '../utils/back_navigation_helper.dart';
import '../utils/notification_router.dart';
import '../utils/tap_guard.dart';
import '../widgets/material_date_group_header.dart';
import 'login_screen.dart';
import 'notification_center_screen.dart';
import 'pm_inverter_upload_screen.dart';
import 'pm_surya_ghar_mobile_screen.dart';
import 'sub_vendor_change_of_name_screen.dart';
import 'sub_vendor_quotations_margin_screen.dart';

final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _dateFormat = DateFormat('dd-MM-yyyy');

/// Android Mobile Sub-Vendor Portal (SIYA ONE Final Development Specification)
/// - Read-only access isolated strictly to the logged-in Sub-Vendor's own data.
/// - Simple My Sites list ONLY (No Site Details Screen, no drill-down, no installation tracking).
/// - Synchronized Dashboard, Material Outward + GST Breakdown, Payments Received,
///   Separated Account Ledger (A/B/C), Monthly Statements (PDF + Excel .xlsx),
///   In-app Notifications, Disputes/Queries, Marathi & English language support, and Realtime updates.
class SubVendorMobileDashboardScreen extends StatefulWidget {
  final SubVendor? preloadedVendor;
  final VendorFinancialSummary? preloadedSummary;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorMaterialTransaction>? preloadedMaterials;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final List<VendorPayout>? preloadedPayouts;
  final List<VendorCustomerPayment>? preloadedCustomerPayments;
  final List<SubVendorAccountLedgerEntry>? preloadedLedgerEntries;
  final List<SubVendorNotification>? preloadedNotifications;
  final List<SubVendorQuery>? preloadedQueries;
  final List<SubVendorTransactionAudit>? preloadedAudits;
  final List<CustomerMarginReceipt>? preloadedMarginReceipts;
  final int initialTabIndex;

  const SubVendorMobileDashboardScreen({
    super.key,
    this.preloadedVendor,
    this.preloadedSummary,
    this.preloadedAssignments,
    this.preloadedMaterials,
    this.preloadedOutwards,
    this.preloadedPayouts,
    this.preloadedCustomerPayments,
    this.preloadedLedgerEntries,
    this.preloadedNotifications,
    this.preloadedQueries,
    this.preloadedAudits,
    this.preloadedMarginReceipts,
    this.initialTabIndex = 0,
  });

  @override
  State<SubVendorMobileDashboardScreen> createState() => _SubVendorMobileDashboardScreenState();
}

class _SubVendorMobileDashboardScreenState extends State<SubVendorMobileDashboardScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  static const Color _gold = Color(0xFFF59E0B);
  static const Color _red = Color(0xFFDC2626);
  static const String _prefLangKey = 'sub_vendor_mobile_language';
  static const String _prefCachePrefix = 'sv_mobile_offline_cache_';
  static const String _prefLastVendorPrefix = 'sv_mobile_last_vendor_';

  SubVendor? _vendor;
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _siteMaterials = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<VendorPayout> _payouts = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<CustomerMarginReceipt> _marginReceipts = [];
  List<SolarQuotation> _quotations = [];
  List<MsedclChangeOfNameApplication> _nameChangeApps = [];
  List<VendorGstRecovery> _gstRecoveries = [];
  List<SubVendorNotification> _notifications = [];
  List<AppNotificationItem> _unifiedNotifications = [];
  List<SubVendorQuery> _queries = [];
  List<SubVendorTransactionAudit> _audits = [];
  List<CompanyBankAccount> _companyBanks = [];
  SubVendorRealtimeSyncManager? _realtimeSync;
  bool _realtimeLive = false;
  DateTime? _lastSyncedAt;

  final TextEditingController _sitesSearchCtrl = TextEditingController();
  final TextEditingController _materialSearchCtrl = TextEditingController();
  final TextEditingController _custPaySearchCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isExporting = false;
  DateTime? _lastBackPressTime;
  String? _errorMessage;
  String _searchQuery = '';
  String _materialSearchQuery = '';
  String _custPaySearchQuery = '';
  DateTime? _materialFromDate;
  DateTime? _materialToDate;
  String _siteTypeFilter = 'All'; // 'All', 'Cash', 'Loan'
  String _materialStatusFilter = 'All';
  String _materialSiteFilter = 'All'; // 'All', 'Unassigned', or assignmentId
  String _materialViewMode = 'history'; // 'history', 'site_issues', 'material_wise', 'monthly'
  bool _materialDateDescending = true;
  String _paymentFilter = 'All'; // 'All', 'MATERIAL_PAYMENT', 'ADVANCE_REFUND', 'ADVANCE_GIVEN'
  String _ledgerModeFilter = 'All'; // 'All' or paymentMode / 'BANK_ONLY'
  String _custPaySiteFilter = 'All';
  String _custPayStatusFilter = 'All';
  CustomerReceivableCategory? _custPayCategoryFilter;
  DateTime? _custPayFromDate;
  DateTime? _custPayToDate;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  SubVendorLanguage _language = SubVendorLanguage.english;

  late TabController _tabController;

  SubVendorStrings get _s => SubVendorStrings(_language);

  bool get _hasPreloadedData =>
      widget.preloadedVendor != null &&
      (widget.preloadedSummary != null ||
          widget.preloadedAssignments != null ||
          widget.preloadedMaterials != null ||
          widget.preloadedOutwards != null ||
          widget.preloadedPayouts != null ||
          widget.preloadedCustomerPayments != null ||
          widget.preloadedLedgerEntries != null ||
          widget.preloadedNotifications != null ||
          widget.preloadedQueries != null ||
          widget.preloadedAudits != null ||
          widget.preloadedMarginReceipts != null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(
      length: 9,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 8),
    );
    _vendor = widget.preloadedVendor;
    _loadLanguagePref();
    if (_hasPreloadedData) {
      _assignments = (widget.preloadedAssignments ?? [])
          .where((a) => a.vendorId == _vendor!.id && a.status.toLowerCase() != 'cancelled')
          .toList();
      _siteMaterials = _enrichSiteMaterials(
        (widget.preloadedMaterials ?? []).where((m) => m.vendorId == _vendor!.id).toList(),
        _assignments,
      );
      _ledgerEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        widget.preloadedLedgerEntries ?? [],
        vendorId: _vendor!.id,
        includeCancelled: true,
      );
      _outwards = _enrichOutwardsWithSites(
        (widget.preloadedOutwards ?? []).where((o) => o.vendorId == _vendor!.id).toList(),
        _assignments,
        ledgerEntries: _ledgerEntries,
      );
      _payouts = (widget.preloadedPayouts ?? []).where((p) => p.vendorId == _vendor!.id).toList();
      _customerPayments = (widget.preloadedCustomerPayments ?? [])
          .where((p) => p.vendorId == _vendor!.id)
          .toList();
      _marginReceipts = widget.preloadedMarginReceipts ?? [];
      _quotations = SubVendorCustomerReceivablesSummary.withMissingSiteQuotations(
        existing: const [],
        assignments: _assignments,
      );
      _notifications = widget.preloadedNotifications ?? [];
      _unifiedNotifications = _notifications
          .map(AppNotificationItem.fromSubVendorNotification)
          .toList();
      _queries = widget.preloadedQueries ?? [];
      _audits = widget.preloadedAudits ?? [];
      _isLoading = false;
    } else {
      _loadDashboardData();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_hasPreloadedData) return;
    if (state == AppLifecycleState.resumed) {
      _realtimeSync?.setAppActive(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _realtimeSync?.setAppActive(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeSync?.dispose();
    _realtimeSync = null;
    _sitesSearchCtrl.dispose();
    _materialSearchCtrl.dispose();
    _custPaySearchCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadLanguagePref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_prefLangKey);
      if (mounted && code != null) {
        setState(() => _language = SubVendorLanguage.fromCode(code));
      }
    } catch (_) {}
  }

  Future<void> _toggleLanguage(SubVendorLanguage lang) async {
    setState(() => _language = lang);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefLangKey, lang.code);
    } catch (_) {}
  }

  void _subscribeRealtime(String vendorId) {
    if (_hasPreloadedData) return;
    _realtimeSync ??= SubVendorRealtimeSyncManager(
      onSyncRequested: () => _loadDashboardData(silent: true),
      onStatusChanged: (isLive, _) {
        if (mounted && _realtimeLive != isLive) {
          setState(() => _realtimeLive = isLive);
        }
      },
    );
    _realtimeSync!.start(
      channelPrefix: 'sub_vendor_mobile',
      vendorId: vendorId,
    );
  }

  Future<void> _saveOfflineSnapshot(SubVendor vendor) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final authUid = SupabaseService.currentUser?.id;
      if (authUid != null && authUid.isNotEmpty) {
        await prefs.setString('$_prefLastVendorPrefix$authUid', vendor.id);
      }
      await prefs.setString(
        '$_prefCachePrefix${vendor.id}',
        jsonEncode({
          'vendor': vendor.toJson(),
          'assignments': _assignments.map((a) => a.toJson()).toList(),
          'site_materials': _siteMaterials.map((m) => m.toJson()).toList(),
          'outwards': _outwards.map((o) => o.toJson()).toList(),
          'payouts': _payouts.map((p) => p.toJson()).toList(),
          'customer_payments': _customerPayments.map((c) => c.toJson()).toList(),
          'margin_receipts': _marginReceipts.map((m) => m.toJson()).toList(),
          'quotations': _quotations.map((q) => q.toJson()).toList(),
          'gst_recoveries': _gstRecoveries.map((g) => g.toJson()).toList(),
          'ledger': _ledgerEntries.map((e) => e.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<bool> _restoreOfflineSnapshot(String? vendorId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var resolvedVendorId = vendorId;
      if (resolvedVendorId == null || resolvedVendorId.isEmpty) {
        final authUid = SupabaseService.currentUser?.id;
        if (authUid != null && authUid.isNotEmpty) {
          resolvedVendorId = prefs.getString('$_prefLastVendorPrefix$authUid');
        }
      }
      if (resolvedVendorId == null || resolvedVendorId.isEmpty) return false;
      final raw = prefs.getString('$_prefCachePrefix$resolvedVendorId');
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _vendor = SubVendor.fromJson(Map<String, dynamic>.from(decoded['vendor'] as Map));
      _assignments = (decoded['assignments'] as List? ?? [])
          .map((e) => VendorSiteAssignment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _siteMaterials = (decoded['site_materials'] as List? ?? [])
          .map((e) => VendorMaterialTransaction.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _outwards = (decoded['outwards'] as List? ?? [])
          .map((e) => SubVendorMaterialOutward.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _payouts = (decoded['payouts'] as List? ?? [])
          .map((e) => VendorPayout.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _customerPayments = (decoded['customer_payments'] as List? ?? [])
          .map((e) => VendorCustomerPayment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _marginReceipts = (decoded['margin_receipts'] as List? ?? [])
          .map((e) => CustomerMarginReceipt.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _quotations = (decoded['quotations'] as List? ?? [])
          .map((e) => SolarQuotation.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _gstRecoveries = (decoded['gst_recoveries'] as List? ?? [])
          .map((e) => VendorGstRecovery.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _ledgerEntries = (decoded['ledger'] as List? ?? [])
          .map((e) => SubVendorAccountLedgerEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadDashboardData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final v = await SubVendorService.fetchCurrentVendorProfile(rethrowOnError: true);
      if (v == null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'No active Sub-Vendor profile linked to this login.';
          });
        }
        return;
      }

      if (v.isBlocked) {
        await _realtimeSync?.dispose();
        _realtimeSync = null;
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
        return;
      }

      _vendor = v;
      await SubVendorService.recordLastLogin();
      _subscribeRealtime(v.id);

      final assignmentsRaw = await SubVendorService.fetchAssignments(
        vendorId: v.id,
        rethrowOnError: true,
      );
      final assignments = assignmentsRaw
          .where((a) => a.vendorId == v.id && a.status.toLowerCase() != 'cancelled')
          .toList();
      final materialsRaw = await SubVendorService.fetchVendorMaterials(
        v.id,
        rethrowOnError: true,
      );
      final payoutsRaw = await SubVendorService.fetchVendorPayouts(v.id);
      final companyBanks = await SubVendorService.fetchCompanyBankAccounts();
      final customerPayments = await SubVendorService.fetchCustomerPayments(
        v.id,
        assignments: assignments,
        rethrowOnError: true,
      );
      final marginReceipts = await SubVendorService.fetchMarginReceiptsForSites(
        assignments: assignments,
        subVendorId: v.id,
      );
      final quotations = await SubVendorService.fetchQuotationsForSites(
        assignments: assignments,
        subVendorId: v.id,
      );
      final nameChangeApps = await MobileMsedclChangeOfNameService.fetchApplications(
        subVendorId: v.id,
      ).catchError((_) => <MsedclChangeOfNameApplication>[]);
      final outwardsRaw = await SubVendorService.fetchVendorMaterialOutwards(
        v.id,
        rethrowOnError: true,
      );
      final gstRecoveries = await SubVendorService.fetchVendorGstRecoveries(v.id);
      final ledgerRaw = await SubVendorService.fetchVendorLedgerEntries(
        v.id,
        preloadedOutwards: outwardsRaw,
        rethrowOnError: true,
      );
      final notifications = await SubVendorService.fetchNotifications(v.id);
      final unifiedNotifications = await AppNotificationService.fetchMyNotifications(vendorId: v.id);
      final queries = await SubVendorService.fetchQueries(v.id);
      final audits = await SubVendorService.fetchTransactionAudits(v.id);

      final ledgerEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        ledgerRaw,
        vendorId: v.id,
        includeCancelled: true,
      );
      final outwards = _enrichOutwardsWithSites(
        outwardsRaw.where((o) => o.vendorId == v.id).toList(),
        assignments,
        ledgerEntries: ledgerEntries,
      );
      final siteMaterials = _enrichSiteMaterials(
        materialsRaw.where((m) => m.vendorId == v.id).toList(),
        assignments,
      );

      if (mounted) {
        setState(() {
          _assignments = assignments;
          _siteMaterials = siteMaterials;
          _payouts = payoutsRaw.where((p) => p.vendorId == v.id).toList();
          _companyBanks = companyBanks;
          _customerPayments = customerPayments;
          _marginReceipts = marginReceipts;
          _quotations = quotations;
          _nameChangeApps = nameChangeApps;
          _gstRecoveries = gstRecoveries;
          _outwards = outwards;
          _ledgerEntries = ledgerEntries;
          _notifications = notifications;
          _unifiedNotifications = unifiedNotifications.isNotEmpty
              ? unifiedNotifications
              : notifications.map(AppNotificationItem.fromSubVendorNotification).toList();
          _queries = queries;
          _audits = audits;
          _errorMessage = null;
          _lastSyncedAt = DateTime.now();
          _isLoading = false;
        });
      }
      await _saveOfflineSnapshot(v);
    } catch (e) {
      final restored = await _restoreOfflineSnapshot(_vendor?.id);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = restored
              ? 'Offline / sync issue: showing cached snapshot. Pull to refresh.'
              : e.toString();
        });
      }
    }
  }

  SubVendorSeparatedBalances get _balances => SubVendorFinancialEngine.calculatePassbookBalances(
        _ledgerEntries,
        vendorId: _vendor?.id,
      );

  VendorFinancialSummary get _financialSummary => VendorFinancialSummary.compute(
        vendorId: _vendor?.id ?? '',
        vendorCode: _vendor?.vendorCode ?? '',
        vendorName: _vendor?.name ?? '',
        assignments: _assignments,
        allMaterials: _siteMaterials,
        allPayouts: _payouts,
        customerPayments: _customerPayments,
        gstRecoveries: _gstRecoveries,
        materialOutwards: _outwards,
        accountLedgerEntries: _ledgerEntries,
      );

  SubVendorCustomerReceivablesSummary get _customerReceivables =>
      SubVendorFinancialEngine.computeCustomerReceivables(
        assignments: _assignments,
        customerPayments: _customerPayments,
        marginReceipts: _marginReceipts,
        vendorId: _vendor?.id,
      );

  SubVendorCumulativeMaterialCounts get _cumulativeMaterialCounts =>
      SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
        siteMaterials: _siteMaterials,
        materialOutwards: _outwards,
        vendorId: _vendor?.id,
      );

  List<SubVendorMaterialOutward> get _activeOutwards => _outwards.where((o) => o.isActive).toList();
  double get _totalMaterialQty => SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalQuantity);
  double get _totalMaterialValue => SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalValue);
  double get _totalGst => SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalGst);
  double get _totalPaymentReceived =>
      SubVendorFinancialEngine.round2(_balances.totalMaterialPaymentsReceived + _balances.totalAdvanceRefundReceived);
  int get _unreadCount => _unifiedNotifications.where((n) => !n.isRead).length;

  Future<void> _handleLogout({bool confirm = true}) async {
    if (confirm) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Logout'),
          content: const Text('Are you sure you want to sign out of Sub Vendor Portal?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _red),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Logout'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _realtimeSync?.dispose();
    _realtimeSync = null;
    await PushNotificationService.deactivateOnLogout();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (key.startsWith(_prefCachePrefix) || key.startsWith(_prefLastVendorPrefix)) {
          await prefs.remove(key);
        }
      }
    } catch (_) {}
    await SupabaseService.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MobileLoginScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _saveAndOpenOrShareBytes(List<int> bytes, String fileName) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    try {
      final res = await OpenFilex.open(file.path);
      if (res.type != ResultType.done) {
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: fileName));
      }
    } catch (_) {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: fileName));
    }
  }

  String _maskAccountNumber(String? acc) {
    final cleaned = acc?.trim() ?? '';
    if (cleaned.isEmpty) return '—';
    if (cleaned.length <= 4) return cleaned;
    return '${'*' * (cleaned.length - 4)}${cleaned.substring(cleaned.length - 4)}';
  }

  Future<void> _openReceiptAttachment(String storagePath) async {
    try {
      final url = await SubVendorService.getSignedAttachmentUrl(storagePath);
      if (url == null || url.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Attachment URL unavailable.'), backgroundColor: _amber),
          );
        }
        return;
      }
      final uri = Uri.tryParse(url);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to open attachment on this device.'), backgroundColor: _red),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open receipt: $e'), backgroundColor: _red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        SafeNav.dismissKeyboard(context);
        if (_tabController.index != 0) {
          _tabController.animateTo(0);
          return;
        }
        BackNavigationHelper.handleDoubleBackPress(
          context: context,
          lastBackPressTime: _lastBackPressTime,
          onTimeUpdated: (t) => _lastBackPressTime = t,
        );
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.solar_power, color: _gold, size: 18),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _vendor?.name ?? 'Sub Vendor Portal',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Flexible(
                  child: Text(
                    'SIYA ONE • ${_vendor?.vendorCode ?? ''} • ${s.portalSubtitle}',
                    style: const TextStyle(fontSize: 9.5, color: Color(0xFFBAE6FD)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!_hasPreloadedData) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: (_realtimeLive ? _green : _amber).withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (_realtimeLive ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24)).withValues(alpha: 0.7),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: _realtimeLive ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          _realtimeLive
                              ? (_lastSyncedAt != null ? 'Live ${DateFormat('HH:mm').format(_lastSyncedAt!)}' : 'Live')
                              : 'Auto-Sync',
                          style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        actions: [
          PopupMenuButton<SubVendorLanguage>(
            icon: const Icon(Icons.translate, size: 20),
            tooltip: 'Language (EN / मराठी)',
            onSelected: _toggleLanguage,
            itemBuilder: (_) => const [
              PopupMenuItem(value: SubVendorLanguage.english, child: Text('English')),
              PopupMenuItem(value: SubVendorLanguage.marathi, child: Text('मराठी')),
            ],
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: _unreadCount > 0,
              label: Text('$_unreadCount'),
              child: const Icon(Icons.notifications_outlined, size: 21),
            ),
            onPressed: () => _tabController.animateTo(7),
          ),
          IconButton(
            icon: const Icon(Icons.refresh, size: 21),
            onPressed: () => _loadDashboardData(),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: _gold,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(icon: const Icon(Icons.dashboard_outlined, size: 16), text: s.dashboard),
            Tab(icon: const Icon(Icons.location_on_outlined, size: 16), text: '${s.mySites} (${_assignments.length})'),
            Tab(icon: const Icon(Icons.inventory_2_outlined, size: 16), text: s.materialOutward),
            Tab(icon: const Icon(Icons.payments_outlined, size: 16), text: s.payments),
            Tab(icon: const Icon(Icons.account_balance_wallet_outlined, size: 16), text: s.customerPayments),
            Tab(icon: const Icon(Icons.menu_book_outlined, size: 16), text: s.ledger),
            Tab(icon: const Icon(Icons.calendar_month_outlined, size: 16), text: s.monthlyStatement),
            Tab(
              icon: Badge(
                isLabelVisible: _unreadCount > 0,
                label: Text('$_unreadCount'),
                child: const Icon(Icons.notifications_active_outlined, size: 16),
              ),
              text: s.notifications,
            ),
            Tab(icon: const Icon(Icons.person_outline, size: 16), text: s.myProfile),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null && _vendor == null
              ? _buildErrorState()
              : Column(
                  children: [
                    if (_errorMessage != null)
                      MaterialBanner(
                        backgroundColor: const Color(0xFFFEF3C7),
                        leading: const Icon(Icons.wifi_off, color: _amber, size: 18),
                        content: Text(
                          _errorMessage!,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => _loadDashboardData(),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: () => _loadDashboardData(),
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            _buildDashboardTab(),
                            _buildSitesTab(),
                            _buildMaterialsTab(),
                            _buildPaymentsTab(),
                            _buildCustomerPaymentsTab(),
                            _buildLedgerTab(),
                            _buildMonthlyStatementTab(),
                            _buildNotificationsTab(),
                            _buildProfileAndQueriesTab(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: _red, size: 48),
            const SizedBox(height: 12),
            Text(_errorMessage ?? 'Unable to load portal data.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _loadDashboardData(),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: DASHBOARD (7 CLICKABLE KPI CARDS + CASH/LOAN SITES + RECENT DETAILS)
  // ===========================================================================
  Widget _buildDashboardTab() {
    final s = _s;
    final b = _balances;
    final f = _financialSummary;
    final payments = _ledgerEntries
        .where((e) =>
            e.isActive &&
            (e.transactionType.toUpperCase() == 'MATERIAL_PAYMENT' ||
                e.transactionType.toUpperCase() == 'ADVANCE_REFUND'))
        .toList()
      ..sort((a, c) => c.transactionDate.compareTo(a.transactionDate));
    final recentOutwards = List<SubVendorMaterialOutward>.from(_outwards)
      ..sort((a, c) => c.outwardDate.compareTo(a.outwardDate));
    final cashSitesCount = _assignments.where((a) => !a.isBankLoan).length;
    final loanSitesCount = _assignments.where((a) => a.isBankLoan).length;

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        _buildPmSuryaGharTopCard(),
        const SizedBox(height: 10),
        _buildSubVendorQuickServicesRow(),
        const SizedBox(height: 8),
        _buildInverterDataQuickCard(),
        const SizedBox(height: 10),
        _buildPendingBalanceHeroCard(s, b, f),
        const SizedBox(height: 12),
        _buildCustomerReceivablesHomeSection(s, _customerReceivables),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 2.1,
          children: [
            _kpiTile(
              s.totalAssignedSites,
              '${_assignments.length} ($cashSitesCount Cash • $loanSitesCount Loan)',
              Icons.location_on,
              _navy,
              onTap: () => _openSitesTabWithFilter('All'),
            ),
            _kpiTile(
              s.totalMaterialReceived,
              '${_totalMaterialQty.toStringAsFixed(2)} Qty',
              Icons.inventory_2,
              _amber,
              onTap: () => _tabController.animateTo(2),
            ),
            _kpiTile(
              s.totalMaterialValue,
              _currency.format(_totalMaterialValue),
              Icons.receipt_long,
              _navy,
              onTap: () => _tabController.animateTo(2),
            ),
            _kpiTile(
              s.totalGst,
              _currency.format(_totalGst),
              Icons.percent,
              const Color(0xFF0284C7),
              onTap: () => _tabController.animateTo(2),
            ),
            _kpiTile(
              s.totalPaymentReceived,
              _currency.format(_totalPaymentReceived),
              Icons.payments,
              _green,
              onTap: () => _tabController.animateTo(3),
            ),
            _kpiTile(
              s.materialReceivableBalance,
              _currency.format(b.materialReceivableBalance.abs()),
              Icons.account_balance_wallet,
              b.materialReceivableBalance > 0.01 ? _red : _green,
              onTap: () => _tabController.animateTo(5),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _kpiTile(
          s.advanceDepositBalance,
          _currency.format(b.advanceBalance.abs()),
          Icons.savings,
          b.advanceBalance > 0.01 ? _amber : _green,
          onTap: () => _tabController.animateTo(5),
        ),
        const SizedBox(height: 12),
        _buildIssuedMaterialCountsCard(s, _cumulativeMaterialCounts),
        const SizedBox(height: 12),
        _sectionCard(
          title: 'Assigned Sites (Cash vs Loan)',
          onMore: () => _openSitesTabWithFilter('All'),
          emptyText: 'No assigned sites found.',
          headerExtra: _assignments.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.payments_outlined, size: 14, color: _green),
                        label: Text('Cash: $cashSitesCount', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        backgroundColor: _green.withValues(alpha: 0.08),
                        onPressed: () => _openSitesTabWithFilter('Cash'),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.account_balance_outlined, size: 14, color: _navy),
                        label: Text('Bank Loan: $loanSitesCount', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        backgroundColor: _navy.withValues(alpha: 0.08),
                        onPressed: () => _openSitesTabWithFilter('Loan'),
                      ),
                    ],
                  ),
                ),
          items: _assignments.take(4).map((site) {
            final isLoan = site.isBankLoan;
            final typeColor = isLoan ? _navy : _green;
            final typeLabel = _siteTypeBadgeLabel(site);
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              onTap: () => _showDashboardSiteSheet(site),
              leading: CircleAvatar(
                radius: 15,
                backgroundColor: typeColor.withValues(alpha: 0.12),
                child: Icon(isLoan ? Icons.account_balance : Icons.payments, size: 15, color: typeColor),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      site.customerName ?? 'Customer Site',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: typeColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      typeLabel,
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: typeColor),
                    ),
                  ),
                ],
              ),
              subtitle: Text(
                'Consumer: ${site.consumerNo ?? 'N/A'} • ${site.siteCapacityKw} kW'
                '${isLoan && (site.loanBankName?.trim().isNotEmpty ?? false) ? ' • ${site.loanBankName}' : ''}',
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: const Icon(Icons.chevron_right, size: 18, color: Color(0xFF64748B)),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ActionChip(
                avatar: const Icon(Icons.wb_sunny_outlined, size: 15, color: Color(0xFFD97706)),
                label: const Text('PM Surya Ghar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
                backgroundColor: const Color(0xFFFEF3C7),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PmSuryaGharMobileScreen(
                        userRole: 'sub_vendor',
                        isSubVendor: true,
                        subVendorId: _vendor?.id,
                        subVendorName: _vendor?.name,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.account_balance_wallet_outlined, size: 15, color: _navy),
                label: Text('${s.customerPayments} (${_customerPayments.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                onPressed: () => _tabController.animateTo(4),
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.menu_book_outlined, size: 15, color: _navy),
                label: Text(s.ledger, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                onPressed: () => _tabController.animateTo(5),
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.calendar_month_outlined, size: 15, color: _navy),
                label: Text(s.monthlyStatement, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                onPressed: () => _tabController.animateTo(6),
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.notifications_active_outlined, size: 15, color: _navy),
                label: Text('${s.notifications}${_unreadCount > 0 ? ' ($_unreadCount)' : ''}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                onPressed: () => _tabController.animateTo(7),
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.person_outline, size: 15, color: _navy),
                label: Text(s.myProfile, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                onPressed: () => _tabController.animateTo(8),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildGstInputOutputDashboardCard(s, f),
        const SizedBox(height: 12),
        _buildPerKwChargesDashboardCard(s, f),
        const SizedBox(height: 12),
        _sectionCard(
          title: s.materialOutward,
          onMore: () => _tabController.animateTo(2),
          emptyText: 'No material transactions yet.',
          items: recentOutwards.take(4).map((o) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                onTap: () => _showMaterialOutwardDetailSheet(o),
                title: Text(
                  '${_dateFormat.format(o.outwardDate)} • ${o.outwardNumber}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                subtitle: Text(
                  '${_outwardSiteLabel(o)} • ${SubVendorMaterialDateGrouper.summarizeOutwardItems(o)} • ${o.status}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _currency.format(o.totalValue),
                      style: TextStyle(fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _navy),
                    ),
                    const Text('Details ›', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                  ],
                ),
              )).toList(),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: s.payments,
          onMore: () => _tabController.animateTo(3),
          emptyText: 'No payment entries yet.',
          items: payments.take(4).map((p) {
            final bankName = _bankNameForLedgerEntry(p);
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              onTap: () => _showPaymentDetailSheet(p),
              title: Text('${p.typeLabel} • ${p.referenceNumber}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              subtitle: Text(
                '${_dateFormat.format(p.transactionDate)} • ${p.paymentMode}'
                '${bankName != null ? ' • $bankName' : ''}'
                ' • ${p.status}',
              ),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _currency.format(p.creditAmount),
                    style: TextStyle(fontWeight: FontWeight.bold, color: p.isCancelled ? _red : _green),
                  ),
                  const Text('Details ›', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                ],
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: s.notifications,
          onMore: () => _tabController.animateTo(7),
          emptyText: 'No notifications yet.',
          items: _unifiedNotifications.take(3).map((n) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                onTap: () => _showNotificationDetailSheet(n),
                leading: Icon(
                  n.isRead ? Icons.notifications_none : Icons.notifications_active,
                  color: n.isRead ? Colors.grey : _amber,
                  size: 18,
                ),
                title: Text(n.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                subtitle: Text(n.message, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                trailing: const Icon(Icons.chevron_right, size: 16, color: Color(0xFF94A3B8)),
              )).toList(),
        ),
        ],
      ),
    );
  }

  Widget _kpiTile(String label, String value, IconData icon, Color color, {VoidCallback? onTap}) {
    final box = Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)), maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (onTap != null) const Icon(Icons.open_in_new, size: 13, color: Color(0xFF94A3B8)),
        ],
      ),
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: box,
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required VoidCallback onMore,
    required String emptyText,
    required List<Widget> items,
    Widget? headerExtra,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(onPressed: onMore, child: const Text('View All')),
              ],
            ),
            if (headerExtra != null) headerExtra,
            const Divider(height: 8),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(child: Text(emptyText, style: const TextStyle(color: Colors.grey, fontSize: 12))),
              )
            else
              ...items,
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 2: MY SITES — FLAT READ-ONLY SITE LIST WITH CASH vs BANK LOAN CLARITY
  // (No Site Details Screen, No drill-down navigation, No installation tracking)
  // ===========================================================================
  Widget _buildSitesTab() {
    final cashCount = _assignments.where((a) => !a.isBankLoan).length;
    final loanCount = _assignments.where((a) => a.isBankLoan).length;
    final unissuedCount = _assignments
        .where((a) => !SubVendorFinancialEngine.hasSiteMaterialIssued(a, materials: _siteMaterials, outwards: _outwards))
        .length;
    final filtered = _assignments.where((a) {
      if (_siteTypeFilter == 'Cash' && a.isBankLoan) return false;
      if (_siteTypeFilter == 'Loan' && !a.isBankLoan) return false;
      if (_siteTypeFilter == 'Unissued' &&
          SubVendorFinancialEngine.hasSiteMaterialIssued(a, materials: _siteMaterials, outwards: _outwards)) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      return q.isEmpty ||
          (a.customerName?.toLowerCase().contains(q) ?? false) ||
          (a.consumerNo?.toLowerCase().contains(q) ?? false) ||
          (a.customerAddress?.toLowerCase().contains(q) ?? false) ||
          (a.loanBankName?.toLowerCase().contains(q) ?? false) ||
          a.paymentType.toLowerCase().contains(q) ||
          a.id.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _sitesSearchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search Site ID, Customer Name, Consumer No, Bank...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _sitesSearchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  border: const OutlineInputBorder(),
                  filled: true,
                  fillColor: Colors.white,
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: Text('All (${_assignments.length})'),
                      selected: _siteTypeFilter == 'All',
                      onSelected: (_) => setState(() => _siteTypeFilter = 'All'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('Cash ($cashCount)'),
                      selected: _siteTypeFilter == 'Cash',
                      onSelected: (_) => setState(() => _siteTypeFilter = 'Cash'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('Bank Loan ($loanCount)'),
                      selected: _siteTypeFilter == 'Loan',
                      onSelected: (_) => setState(() => _siteTypeFilter = 'Loan'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('No Material ($unissuedCount)'),
                      selected: _siteTypeFilter == 'Unissued',
                      onSelected: (_) => setState(() => _siteTypeFilter = 'Unissued'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No assigned sites found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final site = filtered[i];
                    final shortId = site.id.length > 8 ? site.id.substring(0, 8).toUpperCase() : site.id;
                    final isLoan = site.isBankLoan;
                    final typeColor = isLoan ? _navy : _green;
                    final typeLabel = _siteTypeBadgeLabel(site);
                    final hasMat = SubVendorFinancialEngine.hasSiteMaterialIssued(
                      site,
                      materials: _siteMaterials,
                      outwards: _outwards,
                    );
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: isLoan ? _navy.withValues(alpha: 0.25) : const Color(0xFFE2E8F0)),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _showDashboardSiteSheet(site),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      site.customerName ?? 'Customer Site',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: typeColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: typeColor.withValues(alpha: 0.35)),
                                    ),
                                    child: Text(
                                      typeLabel,
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: typeColor),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: _green.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${site.siteCapacityKw} kW',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _green),
                                    ),
                                  ),
                                ],
                              ),
                              if (!hasMat) ...[
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: Colors.amber.shade300),
                                  ),
                                  child: Text(
                                    'No Material Issued',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Text('Site ID: $shortId • Payment Type: ${site.paymentType}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              Text('Consumer Number: ${site.consumerNo ?? 'N/A'}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              if (site.customerAddress != null && site.customerAddress!.isNotEmpty)
                                Text('Site Address: ${site.customerAddress}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              Text('Assigned Date: ${_dateFormat.format(site.assignedDate)}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              if (isLoan) ...[
                                const SizedBox(height: 6),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Text(
                                    'Bank: ${site.loanBankName?.trim().isNotEmpty == true ? site.loanBankName : 'Bank Loan'}'
                                    ' • Loan Status: ${site.loanStatus}'
                                    '${site.loanApplicationId != null && site.loanApplicationId!.trim().isNotEmpty ? ' • App ID: ${site.loanApplicationId}' : ''}'
                                    '${site.loanSanctionedAmount > 0 ? '\nSanctioned: ${_currency.format(site.loanSanctionedAmount)} • Loan Credited: ${_currency.format(site.totalLoanCredited)}' : ''}',
                                    style: const TextStyle(fontSize: 11.5, color: _navy, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                              if (site.effectiveSiteAmount > 0) ...[
                                const SizedBox(height: 6),
                                if (site.refQuotationNo != null && site.refQuotationNo!.trim().isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Text(
                                      'Quotation Ref: ${site.refQuotationNo}',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _navy),
                                    ),
                                  ),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    Text('Site Amt: ${_currency.format(site.effectiveSiteAmount)}',
                                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                                    Text('Received: ${_currency.format(site.effectiveReceivedAmount)}',
                                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _green)),
                                    Text('Balance: ${_currency.format(site.effectiveCustomerOutstanding)}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: site.effectiveCustomerOutstanding > 0.01 ? _amber : _green,
                                        )),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Taxable (70:30): ${_currency.format(site.gstBreakdown.totalTaxableValue)} • GST: ${_currency.format(site.gstBreakdown.totalGstIncluded)}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Icon(Icons.description_outlined, size: 14, color: _navy),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      isLoan
                                          ? 'Tap for Details, Quotation & Margin Receipt'
                                          : 'Tap for Details & Customer Quotation',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: _navy,
                                      ),
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right, size: 16, color: _navy),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 3: MATERIAL OUTWARD / SITE ISSUES (ISSUE SITE + GST BREAKUP + SUMMARIES)
  // ===========================================================================
  Widget _buildMaterialsTab() {
    final s = _s;
    final filtered = _outwards.where((o) {
      if (_materialStatusFilter != 'All' && o.status.toLowerCase() != _materialStatusFilter.toLowerCase()) {
        return false;
      }
      if (_materialSiteFilter == 'Unassigned') {
        if ((o.assignmentId != null && o.assignmentId!.isNotEmpty) ||
            (o.customerName != null && o.customerName!.trim().isNotEmpty)) {
          return false;
        }
      } else if (_materialSiteFilter != 'All') {
        if (o.assignmentId != _materialSiteFilter) return false;
      }
      if (!SubVendorFinancialEngine.isWithinDateRange(
        o.outwardDate,
        fromDate: _materialFromDate,
        toDate: _materialToDate,
      )) {
        return false;
      }
      final q = _materialSearchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final hdr = o.outwardNumber.toLowerCase().contains(q) ||
            (o.customerName?.toLowerCase().contains(q) ?? false) ||
            (o.consumerNo?.toLowerCase().contains(q) ?? false) ||
            (o.remarks?.toLowerCase().contains(q) ?? false);
        final itemMatch = o.items.any((it) => it.materialName.toLowerCase().contains(q));
        if (!hdr && !itemMatch) return false;
      }
      return true;
    }).toList();

    final filteredSiteIssues = _siteMaterials.where((m) {
      if (!m.isActive || m.isReceiptAck) return false;
      if (_materialStatusFilter.toLowerCase() == 'cancelled') return false;
      if (_materialSiteFilter == 'Unassigned') {
        if (m.assignmentId.isNotEmpty) return false;
      } else if (_materialSiteFilter != 'All') {
        if (m.assignmentId != _materialSiteFilter) return false;
      }
      if (!SubVendorFinancialEngine.isWithinDateRange(
        m.transactionDate,
        fromDate: _materialFromDate,
        toDate: _materialToDate,
      )) {
        return false;
      }
      final q = _materialSearchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final blob = '${m.itemName} ${m.customerName ?? ''} ${m.consumerNo ?? ''} ${m.challanNumber ?? ''} ${m.remarks ?? ''}'.toLowerCase();
        if (!blob.contains(q)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));

    final siteLinkedOutwards = filtered
        .where((o) =>
            (o.assignmentId != null && o.assignmentId!.isNotEmpty) ||
            (o.customerName != null && o.customerName!.trim().isNotEmpty))
        .toList()
      ..sort((a, b) => b.outwardDate.compareTo(a.outwardDate));
    final knownOutIds = _outwards.map((o) => o.id).toSet();
    final knownOutRefs = _outwards.map((o) => o.outwardNumber.trim().toUpperCase()).toSet();
    final knownSiteIds = _siteMaterials.map((m) => m.id).toSet();
    final ledgerSiteIssues = _ledgerEntries.where((e) {
      if (!e.isActive) return false;
      final isMat = e.transactionType.toUpperCase() == 'MATERIAL_OUTWARD' ||
          e.particulars.toLowerCase().contains('site material');
      if (!isMat) return false;
      if (e.id.startsWith('mo_') || e.id.startsWith('vmt_')) return false;
      if (e.referenceId != null && (knownOutIds.contains(e.referenceId) || knownSiteIds.contains(e.referenceId))) {
        return false;
      }
      if (e.referenceNumber.trim().isNotEmpty && knownOutRefs.contains(e.referenceNumber.trim().toUpperCase())) {
        return false;
      }
      final matchedSite = _matchAssignmentInText('${e.particulars} ${e.remarks ?? ''}', _assignments);
      if (_materialSiteFilter == 'Unassigned') return matchedSite == null;
      if (_materialSiteFilter != 'All') return matchedSite?.id == _materialSiteFilter;
      if (_materialSearchQuery.trim().isNotEmpty) {
        final q = _materialSearchQuery.trim().toLowerCase();
        if (!'${e.particulars} ${e.referenceNumber} ${e.remarks ?? ''} ${matchedSite?.customerName ?? ''}'.toLowerCase().contains(q)) {
          return false;
        }
      }
      return matchedSite != null || e.particulars.toLowerCase().contains('site');
    }).toList();
    final totalSiteIssuesCount = filteredSiteIssues.length + siteLinkedOutwards.length + ledgerSiteIssues.length;

    final Map<String, Map<String, dynamic>> matSummaryMap = {};
    for (final o in filtered.where((e) => e.isActive)) {
      if (o.items.isEmpty && o.totalValue > 0) {
        const key = 'Header-Only Material Outward (LOT)';
        final cur = matSummaryMap.putIfAbsent(key, () => {
              'name': 'Material Outward (Consolidated)',
              'unit': 'LOT',
              'qtyP': 0,
              'taxP': 0,
              'gstP': 0,
              'totP': 0,
            });
        cur['qtyP'] = (cur['qtyP'] as int) + SubVendorFinancialEngine.toPaise(o.totalQuantity > 0 ? o.totalQuantity : 1.0);
        cur['taxP'] = (cur['taxP'] as int) + SubVendorFinancialEngine.toPaise(o.subtotal > 0 ? o.subtotal : o.totalValue);
        cur['gstP'] = (cur['gstP'] as int) + SubVendorFinancialEngine.toPaise(o.totalGst);
        cur['totP'] = (cur['totP'] as int) + SubVendorFinancialEngine.toPaise(o.totalValue);
        continue;
      }
      for (final it in o.items) {
        final calc = SubVendorFinancialEngine.calculateOutwardRow(
          quantity: it.quantity,
          ratePerUnit: it.unitRate,
          gstPercentage: it.gstPercentage,
          gstMode: it.gstMode.trim().isNotEmpty ? it.gstMode : o.gstMode,
          taxSupplyType: it.taxSupplyType.trim().isNotEmpty ? it.taxSupplyType : o.taxSupplyType,
          taxCategory: it.taxCategory,
        );
        final hasSnap = it.id.isNotEmpty && (it.baseAmount > 0 || it.totalPrice > 0);
        final key = '${it.materialName.trim()} (${it.unit})';
        final cur = matSummaryMap.putIfAbsent(key, () => {
              'name': it.materialName,
              'unit': it.unit,
              'qtyP': 0,
              'taxP': 0,
              'gstP': 0,
              'totP': 0,
            });
        cur['qtyP'] = (cur['qtyP'] as int) + SubVendorFinancialEngine.toPaise(it.quantity);
        cur['taxP'] = (cur['taxP'] as int) + SubVendorFinancialEngine.toPaise(hasSnap ? it.baseAmount : calc.baseAmount);
        cur['gstP'] = (cur['gstP'] as int) + SubVendorFinancialEngine.toPaise(hasSnap ? it.gstAmount : calc.gstAmount);
        cur['totP'] = (cur['totP'] as int) + SubVendorFinancialEngine.toPaise(hasSnap ? it.totalPrice : calc.finalAmount);
      }
    }
    final monthlyList = SubVendorFinancialEngine.buildOutwardPeriodSummary(filtered, grouping: 'MONTHLY');
    final dateGroups = SubVendorMaterialDateGrouper.groupByDate(
      outwards: filtered,
      siteMaterials: filteredSiteIssues,
      descending: _materialDateDescending,
    );
    final activeFilteredTotal = SubVendorFinancialEngine.fromPaise(
      dateGroups.fold<int>(0, (sum, g) => sum + SubVendorFinancialEngine.toPaise(g.activeTotalAmount)),
    );
    final validSiteValues = <String>{'All', 'Unassigned', ..._assignments.map((a) => a.id)};
    final activeSiteFilter = validSiteValues.contains(_materialSiteFilter) ? _materialSiteFilter : 'All';

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Date-wise'),
                      selected: _materialViewMode == 'history',
                      onSelected: (_) => setState(() => _materialViewMode = 'history'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('Site Issues ($totalSiteIssuesCount)'),
                      selected: _materialViewMode == 'site_issues',
                      onSelected: (_) => setState(() => _materialViewMode = 'site_issues'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Material Summary'),
                      selected: _materialViewMode == 'material_wise',
                      onSelected: (_) => setState(() => _materialViewMode = 'material_wise'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Monthly Summary'),
                      selected: _materialViewMode == 'monthly',
                      onSelected: (_) => setState(() => _materialViewMode = 'monthly'),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _materialStatusFilter,
                      items: const [
                        DropdownMenuItem(value: 'All', child: Text('All')),
                        DropdownMenuItem(value: 'Active', child: Text('Active')),
                        DropdownMenuItem(value: 'Cancelled', child: Text('Cancelled')),
                      ],
                      onChanged: (v) => setState(() => _materialStatusFilter = v ?? 'All'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: activeSiteFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Issue Site Filter',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: 'All', child: Text('All Sites + General Stock')),
                        const DropdownMenuItem(value: 'Unassigned', child: Text('General / Warehouse Stock')),
                        ..._assignments.map((a) => DropdownMenuItem(
                              value: a.id,
                              child: Text('${a.customerName ?? 'Site'} (${a.consumerNo ?? '—'})', overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => setState(() => _materialSiteFilter = v ?? 'All'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _materialSearchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Search material, issue site or voucher no...',
                        prefixIcon: const Icon(Icons.search, size: 16),
                        suffixIcon: _materialSearchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  _materialSearchCtrl.clear();
                                  setState(() => _materialSearchQuery = '');
                                },
                              )
                            : null,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _materialSearchQuery = v),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(
                      Icons.date_range,
                      color: (_materialFromDate != null || _materialToDate != null) ? _green : _navy,
                    ),
                    tooltip: 'Filter Dates',
                    onPressed: () async {
                      final picked = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2030),
                        initialDateRange: (_materialFromDate != null && _materialToDate != null)
                            ? DateTimeRange(start: _materialFromDate!, end: _materialToDate!)
                            : null,
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _materialFromDate = picked.start;
                          _materialToDate = picked.end;
                        });
                      }
                    },
                  ),
                  if (_materialFromDate != null || _materialToDate != null)
                    IconButton(
                      icon: const Icon(Icons.clear, size: 18, color: _red),
                      tooltip: 'Clear Date Filter',
                      onPressed: () => setState(() {
                        _materialFromDate = null;
                        _materialToDate = null;
                      }),
                    ),
                  IconButton(
                    icon: const Icon(Icons.picture_as_pdf, color: _navy),
                    tooltip: s.downloadPdf,
                    onPressed: _downloadCurrentMonthlyPdf,
                  ),
                  IconButton(
                    icon: const Icon(Icons.table_view, color: _green),
                    tooltip: 'Export Filtered Materials (CSV)',
                    onPressed: () => _exportFilteredMaterialsCsv(filtered),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(s.gstDisclaimer, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontStyle: FontStyle.italic)),
        ),
        Expanded(
          child: _materialViewMode == 'material_wise'
              ? (matSummaryMap.isEmpty
                  ? const Center(child: Text('No material summary records found.'))
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: matSummaryMap.values.map((m) => Card(
                            child: ListTile(
                              onTap: () => _showMaterialSummaryBreakdownSheet(
                                m['name'].toString(),
                                m['unit'].toString(),
                                filtered,
                              ),
                              title: Text('${m['name']} (${m['unit']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                'Qty: ${SubVendorFinancialEngine.fromPaise(m['qtyP'] as int).toStringAsFixed(2)} • Basic: ${_currency.format(SubVendorFinancialEngine.fromPaise(m['taxP'] as int))} • GST: ${_currency.format(SubVendorFinancialEngine.fromPaise(m['gstP'] as int))}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _currency.format(SubVendorFinancialEngine.fromPaise(m['totP'] as int)),
                                    style: const TextStyle(fontWeight: FontWeight.bold, color: _navy),
                                  ),
                                  const Icon(Icons.chevron_right, size: 16, color: Color(0xFF94A3B8)),
                                ],
                              ),
                            ),
                          )).toList(),
                    ))
              : _materialViewMode == 'monthly'
                  ? (monthlyList.isEmpty
                      ? const Center(child: Text('No monthly material summary found.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: monthlyList.length,
                          itemBuilder: (ctx, i) {
                            final p = monthlyList[i];
                            return Card(
                              child: ListTile(
                                onTap: () => _showMonthlySummaryBreakdownSheet(p, filtered),
                                title: Text(p.periodLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('${p.entryCount} entries • Taxable: ${_currency.format(p.subtotal)} • GST: ${_currency.format(p.totalGst)}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(_currency.format(p.grandTotal), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                                    const Icon(Icons.chevron_right, size: 16, color: Color(0xFF94A3B8)),
                                  ],
                                ),
                              ),
                            );
                          },
                        ))
                  : _materialViewMode == 'site_issues'
                      ? (totalSiteIssuesCount == 0
                          ? const Center(child: Text('No site material issue entries found.'))
                          : ListView(
                              padding: const EdgeInsets.all(12),
                              children: [
                                if (filteredSiteIssues.isNotEmpty) ...[
                                  Text(
                                    'Direct Site Material Issues (${filteredSiteIssues.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                                  ),
                                  const SizedBox(height: 6),
                                  ...filteredSiteIssues.map(_buildSiteIssueCard),
                                ],
                                if (siteLinkedOutwards.isNotEmpty) ...[
                                  if (filteredSiteIssues.isNotEmpty) const SizedBox(height: 12),
                                  Text(
                                    'Site Material Outwards (${siteLinkedOutwards.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                                  ),
                                  const SizedBox(height: 6),
                                  ...siteLinkedOutwards.map((o) {
                                    final siteObj = _assignmentForId(o.assignmentId, o.customerId);
                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: ListTile(
                                        onTap: () => _showMaterialOutwardDetailSheet(o),
                                        leading: CircleAvatar(
                                          backgroundColor: _navy.withValues(alpha: 0.1),
                                          child: const Icon(Icons.location_on_outlined, color: _navy, size: 18),
                                        ),
                                        title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}',
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                        subtitle: Text(
                                          '${_dateFormat.format(o.outwardDate)} • ${o.totalItems} items (${o.totalQuantity} Qty)'
                                          '${siteObj != null ? ' • ${_siteTypeBadgeLabel(siteObj)}' : ''}'
                                          ' • ${o.status}',
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                        trailing: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(_currency.format(o.totalValue),
                                                style: TextStyle(fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _navy)),
                                            const Text('Details ›', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                                if (ledgerSiteIssues.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    'Ledger Site Material Entries (${ledgerSiteIssues.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                                  ),
                                  const SizedBox(height: 6),
                                  ...ledgerSiteIssues.map((e) => Card(
                                        margin: const EdgeInsets.only(bottom: 8),
                                        child: ListTile(
                                          onTap: () => _showLedgerEntryDetailSheet(e),
                                          title: Text('${e.particulars} (${e.referenceNumber})',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                          subtitle: Text('${_dateFormat.format(e.transactionDate)} • ${e.status}'),
                                          trailing: Text(_currency.format(e.debitAmount > 0 ? e.debitAmount : e.creditAmount),
                                              style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                                        ),
                                      )),
                                ],
                              ],
                            ))
                      : dateGroups.isEmpty
                          ? const Center(child: Text('No material outward entries found.'))
                          : ListView(
                              padding: const EdgeInsets.all(12),
                              children: [
                                MaterialDateTimelineBar(
                                  summaryText: filteredSiteIssues.isNotEmpty
                                      ? 'Outwards (${filtered.length}) • Direct Site Material Issues (${filteredSiteIssues.length})'
                                      : 'Material Outwards (${filtered.length}) • ${dateGroups.length} Date(s)',
                                  secondaryText: 'Active Total (${dateGroups.length} days): ${_currency.format(activeFilteredTotal)}',
                                  descending: _materialDateDescending,
                                  onToggleOrder: () => setState(() => _materialDateDescending = !_materialDateDescending),
                                  accentColor: _navy,
                                ),
                                ...dateGroups.expand((group) => [
                                      MaterialDateGroupHeader(
                                        group: group,
                                        currency: _currency,
                                        accentColor: _navy,
                                      ),
                                      ...group.items.map((item) => item.isOutward
                                          ? _buildDateWiseOutwardCard(item.outward!)
                                          : _buildSiteIssueCard(item.siteMaterial!)),
                                    ]),
                              ],
                            ),
        ),
      ],
    );
  }

  Widget _buildDateWiseOutwardCard(SubVendorMaterialOutward o) {
    final siteObj = _assignmentForId(o.assignmentId, o.customerId);
    final siteLabel = _outwardSiteLabel(o);
    final itemPreview = SubVendorMaterialDateGrouper.summarizeOutwardItems(o);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: o.isCancelled ? _red.withValues(alpha: 0.4) : const Color(0xFFE2E8F0)),
      ),
      child: ExpansionTile(
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: _navy.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'OUTWARD',
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: _navy),
              ),
            ),
            Expanded(
              child: Text(
                o.outwardNumber,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: o.isCancelled ? _red : _navy,
                  fontSize: 13.5,
                  decoration: o.isCancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: o.isCancelled ? _red.withValues(alpha: 0.1) : _green.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                o.status,
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _green),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              itemPreview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
            ),
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: siteObj != null ? const Color(0xFFEFF6FF) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Issue Site: $siteLabel${siteObj != null ? ' • ${_siteTypeBadgeLabel(siteObj)}' : ''}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: siteObj != null ? _navy : const Color(0xFF475569),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${o.isInterState ? 'IGST' : 'CGST+SGST'} • Basic: ${_currency.format(o.subtotal)} • GST: ${_currency.format(o.totalGst)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _currency.format(o.totalValue),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: o.isCancelled ? _red : _navy,
                    decoration: o.isCancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ],
            ),
            if (o.isCancelled && o.cancellationReason != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Cancelled: ${o.cancellationReason}',
                  style: const TextStyle(fontSize: 11, color: _red),
                ),
              ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...o.items.map((item) => Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(item.materialName,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                              ),
                              Text(_currency.format(item.totalPrice),
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                            ],
                          ),
                          Text(
                            '${item.quantity} ${item.unit} @ ${_currency.format(item.unitRate)} • Basic: ${_currency.format(item.baseAmount)} • ${item.taxCategory}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                          ),
                          Text(
                            o.isInterState
                                ? 'GST ${item.gstPercentage.toStringAsFixed(0)}%: IGST ${_currency.format(item.igstAmount)}'
                                : 'GST ${item.gstPercentage.toStringAsFixed(0)}%: CGST ${_currency.format(item.cgstAmount)} + SGST ${_currency.format(item.sgstAmount)}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7)),
                          ),
                        ],
                      ),
                    )),
                if (o.remarks != null && o.remarks!.isNotEmpty)
                  Text('Remarks: ${o.remarks}', style: const TextStyle(fontSize: 11.5)),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('Full Voucher & Site Details'),
                    onPressed: () => _showMaterialOutwardDetailSheet(o),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSiteIssueCard(VendorMaterialTransaction m) {
    final siteObj = _assignmentForId(m.assignmentId, m.customerId);
    final siteLabel = (m.customerName?.trim().isNotEmpty ?? false)
        ? '${m.customerName}${m.consumerNo != null && m.consumerNo!.isNotEmpty ? ' (${m.consumerNo})' : ''}'
        : (siteObj != null
            ? '${siteObj.customerName ?? 'Site'}${siteObj.consumerNo != null ? ' (${siteObj.consumerNo})' : ''}'
            : 'Site ID: ${m.assignmentId.length > 8 ? m.assignmentId.substring(0, 8) : m.assignmentId}');
    final color = m.isReturn ? _green : _amber;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _showSiteMaterialDetailSheet(m),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(m.isReturn ? Icons.keyboard_return : Icons.local_shipping_outlined, color: color, size: 18),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                m.isReturn ? 'RETURN' : 'SITE ISSUE',
                style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
              ),
            ),
            Expanded(
              child: Text('${m.itemName} (${m.transactionType})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ],
        ),
        subtitle: Text(
          'Issue Site: $siteLabel${siteObj != null ? ' • ${_siteTypeBadgeLabel(siteObj)}' : ''}\n'
          '${_dateFormat.format(m.transactionDate)} • ${m.quantity} ${m.unit} @ ${_currency.format(m.unitRate)} • GST ${m.gstRate.toStringAsFixed(0)}%',
          style: const TextStyle(fontSize: 11.5),
        ),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(_currency.format(m.totalAmount), style: TextStyle(fontWeight: FontWeight.bold, color: color)),
            const Text('Details ›', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 4: PAYMENT RECEIVED HISTORY (MATERIAL PAYMENT vs ADVANCE REFUND)
  // ===========================================================================
  Widget _buildPaymentsTab() {
    final rows = _ledgerEntries
        .where((e) =>
            e.isActive &&
            (e.transactionType.toUpperCase() == 'MATERIAL_PAYMENT' ||
                e.transactionType.toUpperCase() == 'ADVANCE_REFUND' ||
                e.transactionType.toUpperCase() == 'ADVANCE_GIVEN'))
        .where((e) => _paymentFilter == 'All' || e.transactionType.toUpperCase() == _paymentFilter)
        .toList()
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));
    final b = _balances;

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _kpiTile('Material Payment', _currency.format(b.totalMaterialPaymentsReceived), Icons.check_circle, _green)),
                  const SizedBox(width: 8),
                  Expanded(child: _kpiTile('Advance Refund', _currency.format(b.totalAdvanceRefundReceived), Icons.replay, const Color(0xFF0284C7))),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in const {
                      'All': 'All',
                      'MATERIAL_PAYMENT': 'Material Payments',
                      'ADVANCE_REFUND': 'Advance Refunds',
                      'ADVANCE_GIVEN': 'Advance Given',
                    }.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(opt.value),
                          selected: _paymentFilter == opt.key,
                          onSelected: (_) => setState(() => _paymentFilter = opt.key),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No payment records yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: rows.length,
                  itemBuilder: (ctx, i) {
                    final p = rows[i];
                    final amt = p.creditAmount > 0 ? p.creditAmount : p.debitAmount;
                    final bankName = _bankNameForLedgerEntry(p);
                    final payout = _payoutForLedgerEntry(p);
                    final siteObj = payout != null ? _assignmentForId(payout.assignmentId, null) : null;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => _showPaymentDetailSheet(p),
                        title: Text('${p.typeLabel} • ${p.referenceNumber}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ID: ${p.id.length > 8 ? p.id.substring(0, 8) : p.id} • ${_dateFormat.format(p.transactionDate)} • ${p.paymentMode}'
                              '${bankName != null ? ' • $bankName' : ''} • ${p.status}',
                            ),
                            if (siteObj != null)
                              Text('Site: ${siteObj.customerName ?? 'Assigned Site'} (${siteObj.consumerNo ?? '—'})',
                                  style: const TextStyle(fontSize: 11.5, color: _navy, fontWeight: FontWeight.w500)),
                            if (p.remarks != null && p.remarks!.isNotEmpty) Text('Remarks: ${p.remarks}'),
                            if (p.isCancelled && p.cancellationReason != null)
                              Text('Cancel Reason: ${p.cancellationReason}', style: const TextStyle(color: _red)),
                            if (p.attachmentUrl != null && p.attachmentUrl!.isNotEmpty)
                              InkWell(
                                onTap: () => _openReceiptAttachment(p.attachmentUrl!),
                                child: Text('📎 View Receipt (${p.attachmentName ?? 'Download'})',
                                    style: const TextStyle(color: _navy, decoration: TextDecoration.underline)),
                              ),
                          ],
                        ),
                        trailing: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _currency.format(amt),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: p.isCancelled ? _red : _navy,
                                decoration: p.isCancelled ? TextDecoration.lineThrough : null,
                              ),
                            ),
                            const Text('Details ›', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 5: CUSTOMER PAYMENTS (READ-ONLY FOR ASSIGNED SITES ONLY)
  // ===========================================================================
  bool _isValidCustomerPayment(VendorCustomerPayment p) {
    return p.isApproved;
  }

  Widget _buildCustomerPaymentsTab() {
    final s = _s;
    final validCustSiteIds = <String>{'All', ..._assignments.map((a) => a.id)};
    final activeCustSiteFilter =
        validCustSiteIds.contains(_custPaySiteFilter) ? _custPaySiteFilter : 'All';
    final filtered = _customerPayments.where((p) {
      if (activeCustSiteFilter != 'All' && p.assignmentId != activeCustSiteFilter) return false;
      final st = p.status.trim().toLowerCase();
      if (_custPayStatusFilter == 'Approved' && !p.isApproved) return false;
      if (_custPayStatusFilter == 'Pending' && st != 'pending') return false;
      if (_custPayStatusFilter == 'Cancelled' && st != 'cancelled' && st != 'rejected' && st != 'void') return false;
      if (_custPayCategoryFilter != null) {
        final cls = SubVendorCustomerReceivablesSummary.classifyPayment(
          p,
          site: _assignmentForId(p.assignmentId, p.customerId),
        );
        if (cls.category != _custPayCategoryFilter) return false;
      }
      if (!SubVendorFinancialEngine.isWithinDateRange(
        p.paymentDate,
        fromDate: _custPayFromDate,
        toDate: _custPayToDate,
      )) {
        return false;
      }
      if (_custPaySearchQuery.trim().isNotEmpty) {
        final q = _custPaySearchQuery.trim().toLowerCase();
        final blob = '${p.customerName ?? ''} ${p.consumerNo ?? ''} ${p.assignmentId} ${p.id} ${p.referenceNumber ?? ''} ${p.remarks ?? ''}'.toLowerCase();
        if (!blob.contains(q)) return false;
      }
      return true;
    }).toList();

    final overallTotal = SubVendorFinancialEngine.sumPaise(
      _customerPayments.where(_isValidCustomerPayment).toList(),
      (p) => p.amount,
    );
    final selectedTotal = SubVendorFinancialEngine.sumPaise(
      filtered.where(_isValidCustomerPayment).toList(),
      (p) => p.amount,
    );

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _kpiTile('Overall Total', _currency.format(overallTotal), Icons.account_balance_wallet, _navy)),
                  const SizedBox(width: 8),
                  Expanded(child: _kpiTile('Site / Filtered', _currency.format(selectedTotal), Icons.filter_alt_outlined, _green)),
                ],
              ),
              const SizedBox(height: 6),
              Text(s.customerPaymentsReadOnlyNote, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
              const SizedBox(height: 8),
              TextField(
                controller: _custPaySearchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search customer, site, receipt, UTR...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _custPaySearchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _custPaySearchCtrl.clear();
                            setState(() => _custPaySearchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _custPaySearchQuery = v),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    SizedBox(
                      width: 190,
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: activeCustSiteFilter,
                        items: [
                          const DropdownMenuItem(
                            value: 'All',
                            child: Text('All Assigned Sites', overflow: TextOverflow.ellipsis),
                          ),
                          ..._assignments.map(
                            (a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(a.customerName ?? a.id, overflow: TextOverflow.ellipsis),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _custPaySiteFilter = v ?? 'All'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _custPayStatusFilter,
                      items: const [
                        DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                        DropdownMenuItem(value: 'Approved', child: Text('Approved / Valid')),
                        DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                        DropdownMenuItem(value: 'Cancelled', child: Text('Cancelled / Rejected')),
                      ],
                      onChanged: (v) => setState(() => _custPayStatusFilter = v ?? 'All'),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<CustomerReceivableCategory?>(
                      value: _custPayCategoryFilter,
                      items: const [
                        DropdownMenuItem(value: null, child: Text('All Categories')),
                        DropdownMenuItem(value: CustomerReceivableCategory.marginReceipt, child: Text('Margin Receipt')),
                        DropdownMenuItem(value: CustomerReceivableCategory.customerCash, child: Text('Customer Cash')),
                        DropdownMenuItem(value: CustomerReceivableCategory.loanAccount, child: Text('Loan Account')),
                        DropdownMenuItem(value: CustomerReceivableCategory.otherReceivable, child: Text('Other Receivables')),
                        DropdownMenuItem(value: CustomerReceivableCategory.unclassified, child: Text('Admin Review')),
                      ],
                      onChanged: (v) => setState(() => _custPayCategoryFilter = v),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final r = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now().add(const Duration(days: 365)),
                          initialDateRange: (_custPayFromDate != null && _custPayToDate != null)
                              ? DateTimeRange(start: _custPayFromDate!, end: _custPayToDate!)
                              : null,
                        );
                        if (r != null) {
                          setState(() {
                            _custPayFromDate = r.start;
                            _custPayToDate = r.end;
                          });
                        }
                      },
                      icon: const Icon(Icons.date_range, size: 15),
                      label: Text(_custPayFromDate == null ? 'Dates' : '${_dateFormat.format(_custPayFromDate!)} - ${_dateFormat.format(_custPayToDate!)}'),
                    ),
                    if (_custPayFromDate != null || _custPayToDate != null)
                      IconButton(
                        icon: const Icon(Icons.clear, size: 18, color: _red),
                        tooltip: 'Clear Date Filter',
                        onPressed: () => setState(() {
                          _custPayFromDate = null;
                          _custPayToDate = null;
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No customer payments found for assigned sites.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final p = filtered[i];
                    final isValid = _isValidCustomerPayment(p);
                    final receiptId = p.id.startsWith('cpt_') ? p.id.substring(4) : p.id;
                    final siteObj = _assignmentForId(p.assignmentId, p.customerId);
                    final resolvedName = p.customerName?.trim().isNotEmpty == true
                        ? p.customerName!
                        : (siteObj?.customerName ?? 'Customer');
                    final resolvedConsumer = p.consumerNo?.trim().isNotEmpty == true
                        ? p.consumerNo!
                        : (siteObj?.consumerNo ?? '—');
                    final isLoanPay = p.isLoan || (siteObj?.isBankLoan ?? false);
                    final typeColor = isLoanPay ? _navy : _green;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => _showCustomerPaymentDetailSheet(p),
                        leading: CircleAvatar(
                          backgroundColor: (isValid ? typeColor : _red).withValues(alpha: 0.12),
                          child: Icon(
                            isValid ? (p.isLoan ? Icons.account_balance : Icons.receipt_long) : Icons.cancel_outlined,
                            color: isValid ? typeColor : _red,
                            size: 18,
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$resolvedName • $resolvedConsumer',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: typeColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                p.isLoan ? 'Bank Loan' : (siteObj != null ? _siteTypeBadgeLabel(siteObj) : 'Cash'),
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: typeColor),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Receipt/Txn: ${receiptId.length > 10 ? receiptId.substring(0, 10) : receiptId} • ${_dateFormat.format(p.paymentDate)}'
                              '${p.bankName != null && p.bankName!.isNotEmpty ? ' • ${p.bankName}' : ''}',
                            ),
                            Text('${p.paymentMode}${p.referenceNumber != null ? ' • Ref: ${p.referenceNumber}' : ''} • Status: ${p.status}'),
                            if (p.remarks != null && p.remarks!.trim().isNotEmpty) Text('Remarks: ${p.remarks}'),
                          ],
                        ),
                        trailing: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _currency.format(p.amount),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isValid ? _green : _red,
                                decoration: isValid ? null : TextDecoration.lineThrough,
                              ),
                            ),
                            const Text('Details ›', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 6: ACCOUNT LEDGER + BANK MASTER LEDGER (A / B / C + MODE PASSBOOK)
  // ===========================================================================
  Widget _buildLedgerTab() {
    final s = _s;
    final b = _balances;
    final filteredEntries = _ledgerEntries.reversed.where((e) {
      if (_ledgerModeFilter == 'BANK_ONLY') {
        final mode = e.paymentMode.toLowerCase();
        return mode.contains('bank') || mode.contains('neft') || mode.contains('rtgs') || mode.contains('upi') || mode.contains('cheque');
      }
      if (_ledgerModeFilter != 'All') {
        return e.paymentMode.toLowerCase() == _ledgerModeFilter.toLowerCase();
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _ledgerSectionCard(
          s.materialAccount,
          _navy,
          {
            s.openingMaterialReceivable: _currency.format(b.openingMaterialReceivable),
            s.materialOutward: _currency.format(b.totalMaterialOutward),
            s.totalGst: _currency.format(_totalGst),
            s.totalPaymentReceived: _currency.format(b.totalMaterialPaymentsReceived),
            s.closingMaterialReceivable: _currency.format(b.closingMaterialReceivable),
          },
        ),
        const SizedBox(height: 10),
        _ledgerSectionCard(
          s.advanceAccount,
          _amber,
          {
            s.openingAdvanceBalance: _currency.format(b.openingAdvanceBalance),
            s.advanceGiven: _currency.format(b.totalAdvanceGiven),
            s.advanceRefundReceived: _currency.format(b.totalAdvanceRefundReceived),
            s.closingAdvanceBalance: _currency.format(b.closingAdvanceBalance),
          },
        ),
        const SizedBox(height: 10),
        _ledgerSectionCard(
          s.netOutstanding,
          b.isPayable ? _green : _red,
          {
            b.isPayable ? s.payableLabel : s.receivableLabel: _currency.format(b.netBalance.abs()),
            'Formula': 'Credits (${_currency.format(b.totalCredit)}) - Debits (${_currency.format(b.totalDebit)})',
            'Separation Note': 'Material Account and Advance Account are never mixed.',
          },
        ),
        const SizedBox(height: 12),
        _buildBankMasterLedgerCard(),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Chronological Ledger (${filteredEntries.length})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
            if (_ledgerModeFilter != 'All')
              TextButton(
                onPressed: () => setState(() => _ledgerModeFilter = 'All'),
                child: const Text('Show All Modes'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (filteredEntries.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: Text('No ledger entries match this filter.')),
          )
        else
          ...filteredEntries.map((e) {
            final bankName = _bankNameForLedgerEntry(e);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => _showLedgerEntryDetailSheet(e),
                title: Text('${e.particulars} (${e.referenceNumber})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  'Ref ID: ${e.id.length > 8 ? e.id.substring(0, 8) : e.id} • ${_dateFormat.format(e.transactionDate)} • ${e.category} • ${e.paymentMode}'
                  '${bankName != null ? ' • $bankName' : ''}'
                  ' • ${e.status}'
                  '${e.isCancelled && e.cancellationReason != null ? '\nCancelled: ${e.cancellationReason}' : ''}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      e.creditAmount > 0 ? '+ ${_currency.format(e.creditAmount)} Cr' : '- ${_currency.format(e.debitAmount)} Dr',
                      style: TextStyle(fontWeight: FontWeight.bold, color: e.isCancelled ? _red : (e.creditAmount > 0 ? _green : _amber)),
                    ),
                    Text('Bal: ${_currency.format(e.runningBalance.abs())} ${e.runningBalance >= 0 ? 'Cr' : 'Dr'}',
                        style: const TextStyle(fontSize: 11, color: _navy)),
                  ],
                ),
              ),
            );
          }),
        if (_audits.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Audit History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
          const SizedBox(height: 6),
          ..._audits.take(15).map((a) => Card(
                child: ListTile(
                  dense: true,
                  onTap: () => _showAuditDetailSheet(a),
                  title: Text('${a.action} • ${a.entityType} (${a.referenceNumber ?? a.entityId})'),
                  subtitle: Text('${a.reason ?? 'Recorded'} • ${DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal())}'),
                  trailing: const Icon(Icons.chevron_right, size: 16, color: Color(0xFF94A3B8)),
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildBankMasterLedgerCard() {
    final activeEntries = _ledgerEntries.where((e) => e.isActive).toList();
    final Map<String, Map<String, int>> modeStatsPaise = {};
    for (final e in activeEntries) {
      final modeKey = e.paymentMode.trim().isNotEmpty ? e.paymentMode.trim() : 'Bank Transfer';
      final bucket = modeStatsPaise.putIfAbsent(modeKey, () => {'cr': 0, 'dr': 0, 'cnt': 0});
      bucket['cr'] = (bucket['cr'] ?? 0) + SubVendorFinancialEngine.toPaise(e.creditAmount);
      bucket['dr'] = (bucket['dr'] ?? 0) + SubVendorFinancialEngine.toPaise(e.debitAmount);
      bucket['cnt'] = (bucket['cnt'] ?? 0) + 1;
    }

    final v = _vendor;
    final hasVendorBank = (v?.bankName?.trim().isNotEmpty ?? false) ||
        (v?.accountNumber?.trim().isNotEmpty ?? false) ||
        (v?.ifscCode?.trim().isNotEmpty ?? false);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: _navy.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.account_balance, size: 18, color: _navy),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Bank Master Ledger & Mode Summary',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                  ),
                ),
              ],
            ),
            const Divider(),
            if (hasVendorBank) ...[
              Text(
                'Vendor Bank: ${v?.bankName ?? 'Registered'} • A/C: ${_maskAccountNumber(v?.accountNumber)} • IFSC: ${v?.ifscCode ?? '—'}'
                '${v?.upiId != null && v!.upiId!.trim().isNotEmpty ? ' • UPI: ${v.upiId}' : ''}',
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
              ),
              const SizedBox(height: 6),
            ],
            if (_companyBanks.isNotEmpty) ...[
              ..._companyBanks.take(3).map((cb) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Company Bank: ${cb.bankName}${cb.isDefault ? ' (Primary)' : ''} • A/C: ${cb.maskedAccountNo} • IFSC: ${cb.ifscCode}',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                    ),
                  )),
              const SizedBox(height: 6),
            ],
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('All Entries'),
                    selected: _ledgerModeFilter == 'All',
                    onSelected: (_) => setState(() => _ledgerModeFilter = 'All'),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('Bank / UPI / Cheque'),
                    selected: _ledgerModeFilter == 'BANK_ONLY',
                    onSelected: (_) => setState(() => _ledgerModeFilter = 'BANK_ONLY'),
                  ),
                  ...modeStatsPaise.keys.map((mode) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text('$mode (${modeStatsPaise[mode]!['cnt']})'),
                          selected: _ledgerModeFilter == mode,
                          onSelected: (_) => setState(() => _ledgerModeFilter = mode),
                        ),
                      )),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (modeStatsPaise.isEmpty)
              const Text('No cleared mode-wise bank ledger entries yet.', style: TextStyle(fontSize: 12, color: Colors.grey))
            else
              ...modeStatsPaise.entries.map((entry) {
                final cr = SubVendorFinancialEngine.fromPaise(entry.value['cr'] ?? 0);
                final dr = SubVendorFinancialEngine.fromPaise(entry.value['dr'] ?? 0);
                final cnt = entry.value['cnt'] ?? 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('${entry.key} ($cnt txns)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                      Text(
                        'Cr: ${_currency.format(cr)} | Dr: ${_currency.format(dr)}',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: _navy),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  void _openSitesTabWithFilter(String typeFilter) {
    setState(() => _siteTypeFilter = typeFilter);
    _tabController.animateTo(1);
  }

  String _siteTypeBadgeLabel(VendorSiteAssignment site) {
    final pt = site.paymentType.toLowerCase();
    if (pt.contains('part') || (site.isBankLoan && site.totalCashReceived > 0)) {
      return 'Part Cash + Loan';
    }
    if (site.isBankLoan) return 'Bank Loan';
    return 'Cash';
  }

  VendorSiteAssignment? _matchAssignmentInText(String text, List<VendorSiteAssignment> assignments) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty || assignments.isEmpty) return null;
    for (final a in assignments) {
      final cNo = a.consumerNo?.trim().toLowerCase() ?? '';
      if (cNo.length >= 4 && lower.contains(cNo)) return a;
    }
    for (final a in assignments) {
      final name = a.customerName?.trim().toLowerCase() ?? '';
      if (name.length >= 4 && lower.contains(name)) return a;
    }
    return null;
  }

  List<SubVendorMaterialOutward> _enrichOutwardsWithSites(
    List<SubVendorMaterialOutward> raw,
    List<VendorSiteAssignment> assignments, {
    List<SubVendorAccountLedgerEntry> ledgerEntries = const [],
  }) {
    if (assignments.isEmpty && ledgerEntries.isEmpty) return raw;
    final byId = {for (final a in assignments) a.id: a};
    final byCust = {for (final a in assignments) a.customerId: a};
    final ledgerByOutId = <String, SubVendorAccountLedgerEntry>{};
    final ledgerByRefNo = <String, SubVendorAccountLedgerEntry>{};
    for (final le in ledgerEntries) {
      if (le.referenceId != null && le.referenceId!.isNotEmpty) {
        ledgerByOutId[le.referenceId!] = le;
      }
      if (le.referenceNumber.trim().isNotEmpty) {
        ledgerByRefNo[le.referenceNumber.trim().toUpperCase()] = le;
      }
    }
    return raw.map((o) {
      if ((o.assignmentId?.isNotEmpty ?? false) &&
          (o.customerName?.trim().isNotEmpty ?? false) &&
          (o.consumerNo?.trim().isNotEmpty ?? false)) {
        return o;
      }
      final le = ledgerByOutId[o.id] ?? ledgerByRefNo[o.outwardNumber.trim().toUpperCase()];
      final ledgerText = le != null ? '${le.particulars} ${le.remarks ?? ''}' : '';
      final match = (o.assignmentId != null ? byId[o.assignmentId!] : null) ??
          (o.customerId != null ? byCust[o.customerId!] : null) ??
          _matchAssignmentInText('${o.customerName ?? ''} ${o.consumerNo ?? ''} ${o.remarks ?? ''} $ledgerText', assignments);
      if (match == null) return o;
      return o.copyWith(
        assignmentId: (o.assignmentId?.isNotEmpty ?? false) ? o.assignmentId : match.id,
        customerId: (o.customerId?.isNotEmpty ?? false) ? o.customerId : match.customerId,
        customerName: (o.customerName?.trim().isNotEmpty ?? false) ? o.customerName : match.customerName,
        consumerNo: (o.consumerNo?.trim().isNotEmpty ?? false) ? o.consumerNo : match.consumerNo,
      );
    }).toList();
  }

  List<VendorMaterialTransaction> _enrichSiteMaterials(
    List<VendorMaterialTransaction> raw,
    List<VendorSiteAssignment> assignments,
  ) {
    if (assignments.isEmpty) return raw;
    final byId = {for (final a in assignments) a.id: a};
    final byCust = {for (final a in assignments) a.customerId: a};
    return raw.map((m) {
      if (m.customerName != null && m.customerName!.trim().isNotEmpty) return m;
      final match = byId[m.assignmentId] ?? byCust[m.customerId];
      if (match == null) return m;
      return VendorMaterialTransaction(
        id: m.id,
        assignmentId: m.assignmentId,
        vendorId: m.vendorId,
        customerId: m.customerId,
        transactionType: m.transactionType,
        transactionDate: m.transactionDate,
        itemName: m.itemName,
        itemCategory: m.itemCategory,
        gstRate: m.gstRate,
        quantity: m.quantity,
        unit: m.unit,
        unitRate: m.unitRate,
        taxableAmount: m.taxableAmount,
        gstAmount: m.gstAmount,
        totalAmount: m.totalAmount,
        challanNumber: m.challanNumber,
        serialNumbers: m.serialNumbers,
        remarks: m.remarks,
        supplierName: m.supplierName,
        invoiceNumber: m.invoiceNumber,
        isItcEligible: m.isItcEligible,
        customerName: match.customerName,
        consumerNo: match.consumerNo,
        createdAt: m.createdAt,
        createdBy: m.createdBy,
      );
    }).toList();
  }

  VendorSiteAssignment? _assignmentForId(String? assignmentId, String? customerId) {
    if (assignmentId != null && assignmentId.isNotEmpty) {
      for (final a in _assignments) {
        if (a.id == assignmentId) return a;
      }
    }
    if (customerId != null && customerId.isNotEmpty) {
      for (final a in _assignments) {
        if (a.customerId == customerId) return a;
      }
    }
    return null;
  }

  String _outwardSiteLabel(SubVendorMaterialOutward o) {
    final name = o.customerName?.trim();
    final cNo = o.consumerNo?.trim();
    if (name != null && name.isNotEmpty) {
      return cNo != null && cNo.isNotEmpty ? '$name ($cNo)' : name;
    }
    if (o.assignmentId != null && o.assignmentId!.isNotEmpty) {
      return 'Site ${o.assignmentId!.length > 8 ? o.assignmentId!.substring(0, 8) : o.assignmentId}';
    }
    return 'General / Warehouse Stock';
  }

  VendorPayout? _payoutForLedgerEntry(SubVendorAccountLedgerEntry e) {
    for (final vp in _payouts) {
      if (e.referenceId != null && e.referenceId == vp.id) return vp;
      if (e.id == 'vp_${vp.id}') return vp;
      if (e.referenceNumber.trim().isNotEmpty &&
          vp.referenceNumber != null &&
          e.referenceNumber.trim().toUpperCase() == vp.referenceNumber!.trim().toUpperCase()) {
        return vp;
      }
    }
    return null;
  }

  String? _bankNameForLedgerEntry(SubVendorAccountLedgerEntry e) {
    final payout = _payoutForLedgerEntry(e);
    if (payout?.bankName != null && payout!.bankName!.trim().isNotEmpty) {
      return payout.bankName!.trim();
    }
    final mode = e.paymentMode.toLowerCase();
    if ((mode.contains('bank') || mode.contains('neft') || mode.contains('rtgs')) &&
        _vendor?.bankName != null &&
        _vendor!.bankName!.trim().isNotEmpty) {
      return _vendor!.bankName!.trim();
    }
    return null;
  }

  Widget _detailKvRow(String label, String value, {Color? valueColor, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                color: valueColor ?? const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailSheetShell({
    required String title,
    String? subtitle,
    required Color accent,
    required List<Widget> body,
    List<Widget> actions = const [],
  }) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: accent)),
                        if (subtitle != null && subtitle.isNotEmpty)
                          Text(subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(),
              ...body,
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _siteDocumentActionCard({
    required String title,
    required String docNumber,
    required Color accent,
    required IconData icon,
    required List<Widget> metaRows,
    required bool busy,
    required void Function(String action) onAction,
  }) {
    Widget btn(IconData btnIcon, String label, String action, {bool isWhatsApp = false}) {
      if (isWhatsApp) {
        return FilledButton.icon(
          onPressed: busy ? null : () => onAction(action),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(btnIcon, size: 14),
          label: Text(label, style: const TextStyle(fontSize: 11.5)),
        );
      }
      return OutlinedButton.icon(
        onPressed: busy ? null : () => onAction(action),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(btnIcon, size: 14),
        label: Text(label, style: const TextStyle(fontSize: 11.5)),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.8, color: accent),
                ),
              ),
              Text(
                docNumber,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5, color: accent),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...metaRows,
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              btn(Icons.visibility, 'View', 'view'),
              btn(Icons.download, 'Download', 'download'),
              btn(Icons.print, 'Print', 'print'),
              btn(Icons.share, 'WhatsApp PDF', 'whatsapp_pdf', isWhatsApp: true),
            ],
          ),
        ],
      ),
    );
  }

  void _showDashboardSiteSheet(VendorSiteAssignment site) {
    final isLoan = site.isBankLoan;
    final siteOutwards = _outwards.where((o) => o.assignmentId == site.id || o.customerId == site.customerId).toList();
    final sitePays = _customerPayments.where((p) => p.assignmentId == site.id || p.customerId == site.customerId).toList();
    final siteQuote = SubVendorCustomerReceivablesSummary.findOrSynthesizeQuotationForSite(
      site: site,
      quotations: _quotations,
    );
    final siteMarginItem = SubVendorCustomerReceivablesSummary.findOrSynthesizeMarginReceiptForSite(
      site: site,
      marginReceipts: _marginReceipts,
      receivables: _customerReceivables,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        bool sheetBusy = false;
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            Future<void> handleQuoteAction(SolarQuotation q, String action) async {
              if (sheetBusy) return;
              setSheetState(() => sheetBusy = true);
              try {
                if (action == 'print') {
                  await BankLoanQuotationService.printQuotationPdf(q);
                } else {
                  final file = await BankLoanQuotationService.generateQuotationPdf(quotation: q);
                  if (!sheetCtx.mounted) return;
                  if (action == 'view') {
                    await BankLoanQuotationService.previewQuotation(file);
                  } else if (action == 'download') {
                    final saved = await BankLoanQuotationService.downloadQuotation(file, q);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Saved: ${saved.path}'), backgroundColor: _green),
                      );
                    }
                  } else if (action == 'whatsapp_pdf') {
                    await BankLoanQuotationService.shareQuotation(file, q);
                  }
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Action failed: $e'), backgroundColor: _red),
                  );
                }
              } finally {
                if (sheetCtx.mounted) setSheetState(() => sheetBusy = false);
              }
            }

            Future<void> handleMarginAction(CustomerMarginReceipt r, String action) async {
              if (sheetBusy) return;
              setSheetState(() => sheetBusy = true);
              try {
                if (action == 'print') {
                  await MarginMoneyReceiptService.printReceiptPdf(r);
                } else {
                  final file = await MarginMoneyReceiptService.generateReceiptPdf(receipt: r);
                  if (!sheetCtx.mounted) return;
                  if (action == 'view') {
                    await MarginMoneyReceiptService.previewReceipt(file);
                  } else if (action == 'download') {
                    final saved = await MarginMoneyReceiptService.downloadReceipt(file, r);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Saved: ${saved.path}'), backgroundColor: _green),
                      );
                    }
                  } else if (action == 'whatsapp_pdf') {
                    await MarginMoneyReceiptService.shareReceipt(file, r);
                  }
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Action failed: $e'), backgroundColor: _red),
                  );
                }
              } finally {
                if (sheetCtx.mounted) setSheetState(() => sheetBusy = false);
              }
            }

            return _detailSheetShell(
              title: site.customerName ?? 'Assigned Site Overview',
              subtitle: 'Consumer: ${site.consumerNo ?? 'N/A'} • ${_siteTypeBadgeLabel(site)}',
              accent: isLoan ? _navy : _green,
              body: [
                if (sheetBusy) const LinearProgressIndicator(minHeight: 2),
                _detailKvRow('Payment Type', site.paymentType, bold: true, valueColor: isLoan ? _navy : _green),
                _detailKvRow('Capacity', '${site.siteCapacityKw} kW'),
                if (site.customerAddress != null && site.customerAddress!.isNotEmpty)
                  _detailKvRow('Address', site.customerAddress!),
                _detailKvRow('Assigned Date', _dateFormat.format(site.assignedDate)),
                if (isLoan) ...[
                  _detailKvRow('Loan Bank', site.loanBankName?.trim().isNotEmpty == true ? site.loanBankName! : 'Bank Loan'),
                  _detailKvRow('Loan Status', site.loanStatus),
                  if (site.loanApplicationId != null && site.loanApplicationId!.isNotEmpty)
                    _detailKvRow('Loan App ID', site.loanApplicationId!),
                  _detailKvRow('Loan Sanctioned', _currency.format(site.loanSanctionedAmount)),
                  _detailKvRow('Loan Credited', _currency.format(site.totalLoanCredited), valueColor: _navy),
                  _detailKvRow('Cash Margin Paid', _currency.format(site.totalCashReceived), valueColor: _green),
                ],
                if (site.effectiveSiteAmount > 0) ...[
                  const Divider(),
                  if (site.refQuotationNo != null && site.refQuotationNo!.trim().isNotEmpty)
                    _detailKvRow('Quotation Ref', site.refQuotationNo!, bold: true),
                  _detailKvRow('Total Site Quotation', _currency.format(site.effectiveSiteAmount), bold: true),
                  _detailKvRow('Taxable Value (70:30)', _currency.format(site.gstBreakdown.totalTaxableValue)),
                  _detailKvRow('Statutory GST (5% / 18%)', _currency.format(site.gstBreakdown.totalGstIncluded)),
                  _detailKvRow('Customer Received', _currency.format(site.effectiveReceivedAmount), valueColor: _green),
                  _detailKvRow(
                    'Balance Receivable',
                    _currency.format(site.effectiveCustomerOutstanding),
                    valueColor: site.effectiveCustomerOutstanding > 0.01 ? _amber : _green,
                    bold: true,
                  ),
                ],
                if (siteQuote != null || siteMarginItem != null) ...[
                  const Divider(),
                  const Text(
                    'Quotation & Margin Receipt',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                  ),
                  if (siteQuote != null)
                    _siteDocumentActionCard(
                      title: 'Customer Quotation',
                      docNumber: siteQuote.quotationNo,
                      accent: _navy,
                      icon: Icons.description_outlined,
                      busy: sheetBusy,
                      metaRows: [
                        _detailKvRow('Quotation Date', _dateFormat.format(siteQuote.quotationDate)),
                        _detailKvRow('System Capacity', siteQuote.systemCapacity),
                        _detailKvRow('Total Quotation', _currency.format(siteQuote.grandTotal), bold: true, valueColor: _green),
                      ],
                      onAction: (act) => handleQuoteAction(siteQuote, act),
                    ),
                  if (siteMarginItem != null)
                    _siteDocumentActionCard(
                      title: 'Margin Money Receipt',
                      docNumber: siteMarginItem.receipt.receiptNo,
                      accent: const Color(0xFF047857),
                      icon: Icons.receipt_long_outlined,
                      busy: sheetBusy,
                      metaRows: [
                        _detailKvRow('Date / Mode', '${_dateFormat.format(siteMarginItem.receipt.paymentDate)} • ${siteMarginItem.receipt.paymentMode}'),
                        _detailKvRow('Total Margin', _currency.format(siteMarginItem.totalMarginAmount), bold: true, valueColor: _navy),
                        _detailKvRow('Margin Received', _currency.format(siteMarginItem.amountReceived), valueColor: _green),
                        _detailKvRow(
                          'Margin Pending',
                          _currency.format(siteMarginItem.pendingAmount),
                          bold: true,
                          valueColor: siteMarginItem.pendingAmount > 0.01 ? _red : _green,
                        ),
                      ],
                      onAction: (act) => handleMarginAction(siteMarginItem.receipt, act),
                    ),
                ],
                const Divider(),
                _detailKvRow('Material Outwards Linked', '${siteOutwards.length}'),
                _detailKvRow('Customer Receipts', '${sitePays.length}'),
              ],
              actions: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                  icon: const Icon(Icons.bolt_rounded, size: 16),
                  label: const Text('Inverter Data Upload'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PmInverterUploadScreen(
                          userRole: 'sub_vendor',
                          initialCustomerId: site.customerId,
                        ),
                      ),
                    );
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.location_on_outlined, size: 16),
                  label: const Text('Open Assigned Sites'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _openSitesTabWithFilter('All');
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: const Text('Site Materials'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    setState(() => _materialSiteFilter = site.id);
                    _tabController.animateTo(2);
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_long_outlined, size: 16),
                  label: const Text('Customer Receipts'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    setState(() => _custPaySiteFilter = site.id);
                    _tabController.animateTo(4);
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showMaterialOutwardDetailSheet(SubVendorMaterialOutward o) {
    final siteObj = _assignmentForId(o.assignmentId, o.customerId);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: 'Outward Voucher: ${o.outwardNumber}',
        subtitle: '${_dateFormat.format(o.outwardDate)} • ${o.status}',
        accent: o.isCancelled ? _red : _navy,
        body: [
          _detailKvRow('Issue Site', _outwardSiteLabel(o), bold: true, valueColor: _navy),
          if (siteObj != null) _detailKvRow('Site Payment Type', _siteTypeBadgeLabel(siteObj)),
          _detailKvRow('Supply Type', '${o.isInterState ? 'Inter-State (IGST)' : 'Intra-State (CGST+SGST)'} • ${o.gstMode}'),
          _detailKvRow('Total Items / Qty', '${o.totalItems} items • ${o.totalQuantity} Qty'),
          _detailKvRow('Taxable Value', _currency.format(o.subtotal)),
          if (o.isInterState)
            _detailKvRow('IGST Amount', _currency.format(o.totalIgst))
          else ...[
            _detailKvRow('CGST Amount', _currency.format(o.totalCgst)),
            _detailKvRow('SGST Amount', _currency.format(o.totalSgst)),
          ],
          _detailKvRow('Total GST', _currency.format(o.totalGst), valueColor: const Color(0xFF0284C7)),
          _detailKvRow('Final Material Amount', _currency.format(o.totalValue), bold: true, valueColor: _navy),
          if (o.remarks != null && o.remarks!.trim().isNotEmpty) _detailKvRow('Remarks', o.remarks!),
          if (o.isCancelled && o.cancellationReason != null)
            _detailKvRow('Cancellation Reason', o.cancellationReason!, valueColor: _red),
          if (o.items.isNotEmpty) ...[
            const Divider(),
            const Text('Itemized Materials', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _navy)),
            const SizedBox(height: 6),
            ...o.items.map((it) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text(it.materialName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                          Text(_currency.format(it.totalPrice), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _navy)),
                        ],
                      ),
                      Text(
                        '${it.quantity} ${it.unit} @ ${_currency.format(it.unitRate)} • Basic ${_currency.format(it.baseAmount)} • GST ${_currency.format(it.gstAmount)}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }

  void _showMaterialSummaryBreakdownSheet(String name, String unit, List<SubVendorMaterialOutward> filtered) {
    final matches = filtered.where((o) => o.isActive && o.items.any((it) => it.materialName == name && it.unit == unit)).toList();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: '$name ($unit)',
        subtitle: 'Issued across ${matches.length} outward voucher(s)',
        accent: _navy,
        body: matches.map((o) {
          final itemSum = o.items.where((it) => it.materialName == name && it.unit == unit).toList();
          final qty = SubVendorFinancialEngine.sumPaise(itemSum, (e) => e.quantity);
          final tot = SubVendorFinancialEngine.sumPaise(itemSum, (e) => e.totalPrice);
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
            subtitle: Text('${_dateFormat.format(o.outwardDate)} • Qty: $qty $unit'),
            trailing: Text(_currency.format(tot), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
          );
        }).toList(),
      ),
    );
  }

  void _showMonthlySummaryBreakdownSheet(PeriodReconciliationSummary p, List<SubVendorMaterialOutward> filtered) {
    final matches = filtered
        .where((o) =>
            o.isActive &&
            DateFormat('MMM yyyy').format(SubVendorFinancialEngine.normalizeDate(o.outwardDate)) ==
                p.periodLabel)
        .toList();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: '${p.periodLabel} — Material Summary',
        subtitle: '${p.entryCount} entries • Total ${_currency.format(p.grandTotal)}',
        accent: _navy,
        body: [
          _detailKvRow('Taxable Value', _currency.format(p.subtotal)),
          _detailKvRow('Total GST', _currency.format(p.totalGst)),
          _detailKvRow('Grand Total', _currency.format(p.grandTotal), bold: true, valueColor: _navy),
          const Divider(),
          ...matches.map((o) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                subtitle: Text('${_dateFormat.format(o.outwardDate)} • ${o.totalItems} items • ${o.status}'),
                trailing: Text(_currency.format(o.totalValue), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
              )),
        ],
      ),
    );
  }

  void _showSiteMaterialDetailSheet(VendorMaterialTransaction m) {
    final siteObj = _assignmentForId(m.assignmentId, m.customerId);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: m.itemName,
        subtitle: '${m.transactionType} • ${_dateFormat.format(m.transactionDate)}',
        accent: m.isReturn ? _green : _amber,
        body: [
          _detailKvRow(
            'Issue Site',
            m.customerName ?? siteObj?.customerName ?? 'Site ${m.assignmentId}',
            bold: true,
            valueColor: _navy,
          ),
          if (m.consumerNo != null || siteObj?.consumerNo != null)
            _detailKvRow('Consumer No', m.consumerNo ?? siteObj?.consumerNo ?? '—'),
          if (siteObj != null) _detailKvRow('Site Payment Type', _siteTypeBadgeLabel(siteObj)),
          _detailKvRow('Item Category', m.itemCategory),
          _detailKvRow('Quantity & Rate', '${m.quantity} ${m.unit} @ ${_currency.format(m.unitRate)}'),
          _detailKvRow('Taxable Amount', _currency.format(m.taxableAmount)),
          _detailKvRow('GST (${m.gstRate.toStringAsFixed(0)}%)', _currency.format(m.gstAmount)),
          _detailKvRow('Total Value', _currency.format(m.totalAmount), bold: true, valueColor: _navy),
          if (m.challanNumber != null && m.challanNumber!.isNotEmpty) _detailKvRow('Challan No', m.challanNumber!),
          if (m.invoiceNumber != null && m.invoiceNumber!.isNotEmpty) _detailKvRow('Invoice No', m.invoiceNumber!),
          if (m.supplierName != null && m.supplierName!.isNotEmpty) _detailKvRow('Supplier', m.supplierName!),
          if (m.serialNumbers != null && m.serialNumbers!.isNotEmpty) _detailKvRow('Serial Numbers', m.serialNumbers!),
          if (m.remarks != null && m.remarks!.isNotEmpty) _detailKvRow('Remarks', m.remarks!),
        ],
      ),
    );
  }

  void _showPaymentDetailSheet(SubVendorAccountLedgerEntry p) {
    final amt = p.creditAmount > 0 ? p.creditAmount : p.debitAmount;
    final payout = _payoutForLedgerEntry(p);
    final bankName = _bankNameForLedgerEntry(p);
    final siteObj = payout != null ? _assignmentForId(payout.assignmentId, null) : null;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: p.typeLabel,
        subtitle: 'Ref/UTR: ${p.referenceNumber} • ${p.status}',
        accent: p.isCancelled ? _red : _green,
        body: [
          _detailKvRow('Amount', _currency.format(amt), bold: true, valueColor: p.isCancelled ? _red : _green),
          _detailKvRow('Accounting Effect', p.creditAmount > 0 ? 'Credit (+ Cr)' : 'Debit (- Dr)'),
          _detailKvRow('Payment Date', _dateFormat.format(p.transactionDate)),
          _detailKvRow('Category', p.category),
          _detailKvRow('Payment Mode', p.paymentMode),
          if (bankName != null) _detailKvRow('Bank Name', bankName, valueColor: _navy, bold: true),
          _detailKvRow('Transaction ID', p.id),
          if (siteObj != null)
            _detailKvRow('Linked Site', '${siteObj.customerName ?? 'Site'} (${siteObj.consumerNo ?? '—'})'),
          _detailKvRow(
            'Running Balance After',
            '${_currency.format(p.runningBalance.abs())} ${p.runningBalance >= 0 ? 'Cr' : 'Dr'}',
            bold: true,
          ),
          _detailKvRow('Particulars', p.particulars),
          if (p.remarks != null && p.remarks!.trim().isNotEmpty) _detailKvRow('Remarks', p.remarks!),
          if (p.isCancelled && p.cancellationReason != null)
            _detailKvRow('Cancellation Reason', p.cancellationReason!, valueColor: _red),
        ],
        actions: [
          if (p.attachmentUrl != null && p.attachmentUrl!.isNotEmpty)
            ElevatedButton.icon(
              icon: const Icon(Icons.attachment, size: 16),
              label: Text('Open ${p.attachmentName ?? 'Receipt'}'),
              onPressed: () => _openReceiptAttachment(p.attachmentUrl!),
            ),
        ],
      ),
    );
  }

  void _showCustomerPaymentDetailSheet(VendorCustomerPayment p) {
    final isValid = _isValidCustomerPayment(p);
    final receiptId = p.id.startsWith('cpt_') ? p.id.substring(4) : p.id;
    final siteObj = _assignmentForId(p.assignmentId, p.customerId);
    final custName = p.customerName?.trim().isNotEmpty == true ? p.customerName! : (siteObj?.customerName ?? 'Customer');
    final consNo = p.consumerNo?.trim().isNotEmpty == true ? p.consumerNo! : (siteObj?.consumerNo ?? '—');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: custName,
        subtitle: 'Consumer: $consNo • ${p.isLoan ? 'Bank Loan Credit' : 'Customer Cash Payment'}',
        accent: isValid ? (p.isLoan ? _navy : _green) : _red,
        body: [
          _detailKvRow('Amount', _currency.format(p.amount), bold: true, valueColor: isValid ? _green : _red),
          _detailKvRow('Status', p.status, bold: true, valueColor: isValid ? _green : _red),
          _detailKvRow('Payment Date', _dateFormat.format(p.paymentDate)),
          _detailKvRow('Payment Type / Stage', '${p.paymentType} • ${p.paymentStage}'),
          _detailKvRow('Payment Mode', p.paymentMode),
          _detailKvRow('UTR / Ref No', p.referenceNumber ?? '—'),
          if (p.bankName != null && p.bankName!.isNotEmpty) _detailKvRow('Bank Name', p.bankName!, valueColor: _navy),
          if (p.loanApplicationId != null && p.loanApplicationId!.isNotEmpty)
            _detailKvRow('Loan Application ID', p.loanApplicationId!),
          _detailKvRow('Receipt / Txn ID', receiptId),
          if (siteObj != null) ...[
            const Divider(),
            _detailKvRow('Site Payment Mode', siteObj.paymentType, bold: true),
            if (siteObj.effectiveSiteAmount > 0) ...[
              _detailKvRow('Site Quotation Total', _currency.format(siteObj.effectiveSiteAmount)),
              _detailKvRow('Total Received on Site', _currency.format(siteObj.effectiveReceivedAmount), valueColor: _green),
              _detailKvRow('Site Balance Pending', _currency.format(siteObj.effectiveCustomerOutstanding)),
            ],
          ],
          if (p.remarks != null && p.remarks!.trim().isNotEmpty) _detailKvRow('Remarks', p.remarks!),
        ],
        actions: [
          if (p.attachmentUrl != null && p.attachmentUrl!.isNotEmpty)
            ElevatedButton.icon(
              icon: const Icon(Icons.attachment, size: 16),
              label: const Text('View Receipt'),
              onPressed: () => _openReceiptAttachment(p.attachmentUrl!),
            ),
        ],
      ),
    );
  }

  void _showLedgerEntryDetailSheet(SubVendorAccountLedgerEntry e) {
    final bankName = _bankNameForLedgerEntry(e);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: e.particulars,
        subtitle: '${e.typeLabel} • Ref: ${e.referenceNumber}',
        accent: e.isCancelled ? _red : (e.creditAmount > 0 ? _green : _navy),
        body: [
          _detailKvRow(
            e.creditAmount > 0 ? 'Credit (+ Cr)' : 'Debit (- Dr)',
            _currency.format(e.creditAmount > 0 ? e.creditAmount : e.debitAmount),
            bold: true,
            valueColor: e.isCancelled ? _red : (e.creditAmount > 0 ? _green : _amber),
          ),
          _detailKvRow(
            'Running Balance',
            '${_currency.format(e.runningBalance.abs())} ${e.runningBalance >= 0 ? 'Cr' : 'Dr'}',
            bold: true,
            valueColor: _navy,
          ),
          _detailKvRow('Transaction Date', _dateFormat.format(e.transactionDate)),
          _detailKvRow('Account Category', e.category),
          _detailKvRow('Payment / Channel Mode', e.paymentMode),
          if (bankName != null) _detailKvRow('Bank Name', bankName, valueColor: _navy),
          _detailKvRow('Entry ID', e.id),
          _detailKvRow('Status', e.status),
          if (e.taxableAmount > 0 || e.gstAmount > 0) ...[
            const Divider(),
            _detailKvRow('Taxable Value', _currency.format(e.taxableAmount)),
            if (e.cgstAmount > 0) _detailKvRow('CGST', _currency.format(e.cgstAmount)),
            if (e.sgstAmount > 0) _detailKvRow('SGST', _currency.format(e.sgstAmount)),
            if (e.igstAmount > 0) _detailKvRow('IGST', _currency.format(e.igstAmount)),
            _detailKvRow('Total GST', _currency.format(e.gstAmount)),
          ],
          if (e.remarks != null && e.remarks!.trim().isNotEmpty) _detailKvRow('Remarks', e.remarks!),
          if (e.editReason != null && e.editReason!.trim().isNotEmpty) _detailKvRow('Edit Reason', e.editReason!),
          if (e.isCancelled && e.cancellationReason != null)
            _detailKvRow('Cancel Reason', e.cancellationReason!, valueColor: _red),
        ],
        actions: [
          if (e.attachmentUrl != null && e.attachmentUrl!.isNotEmpty)
            ElevatedButton.icon(
              icon: const Icon(Icons.attachment, size: 16),
              label: Text('Open ${e.attachmentName ?? 'Attachment'}'),
              onPressed: () => _openReceiptAttachment(e.attachmentUrl!),
            ),
        ],
      ),
    );
  }

  void _showAuditDetailSheet(SubVendorTransactionAudit a) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: '${a.action} • ${a.entityType}',
        subtitle: DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal()),
        accent: _navy,
        body: [
          _detailKvRow('Reference No', a.referenceNumber ?? '—'),
          _detailKvRow('Entity ID', a.entityId),
          if (a.performedByName != null && a.performedByName!.isNotEmpty) _detailKvRow('Updated By', a.performedByName!),
          if (a.reason != null && a.reason!.isNotEmpty) _detailKvRow('Reason', a.reason!),
        ],
      ),
    );
  }

  Future<void> _showNotificationDetailSheet(AppNotificationItem n) async {
    if (!n.isRead) {
      await AppNotificationService.markRead(n);
      if (mounted) {
        await _loadDashboardData(silent: true);
      }
    }
    if (!mounted) return;
    final targetTab = MobileNotificationRouter.subVendorTabIndexForModule(n.moduleName);
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _detailSheetShell(
        title: n.title,
        subtitle: '${AppNotificationModules.label(n.moduleName)} • ${DateFormat('dd-MM-yyyy hh:mm a').format(n.createdAt.toLocal())}',
        accent: _navy,
        body: [
          Text(n.message, style: const TextStyle(fontSize: 13.5)),
          const SizedBox(height: 8),
          _detailKvRow('From', n.senderName),
          if (n.referenceType != null && n.referenceType!.isNotEmpty)
            _detailKvRow('Reference Type', n.referenceType!),
          if (n.referenceLabel != null && n.referenceLabel!.isNotEmpty)
            _detailKvRow('Reference', n.referenceLabel!),
          if (n.referenceId != null && n.referenceId!.isNotEmpty)
            _detailKvRow('Reference ID', n.referenceId!),
        ],
        actions: targetTab != 7 && targetTab != 0
            ? [
                ElevatedButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Open Section'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _tabController.animateTo(targetTab);
                  },
                ),
              ]
            : const [],
      ),
    );
  }

  Widget _ledgerSectionCard(String title, Color accent, Map<String, String> rows) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: accent.withValues(alpha: 0.35))),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: accent)),
            const Divider(),
            ...rows.entries.map((e) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(e.key, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 3,
                        child: Text(
                          e.value,
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: accent),
                        ),
                      ),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 6: MONTHLY STATEMENT + PDF & EXCEL DOWNLOAD
  // ===========================================================================
  Future<pw.ThemeData?> _tryLoadMobilePdfTheme() async {
    try {
      final regData = await rootBundle.load('assets/fonts/NotoSansDevanagari-Regular.ttf');
      final regular = pw.Font.ttf(regData);
      pw.Font bold = regular;
      try {
        final boldData = await rootBundle.load('assets/fonts/NotoSansDevanagari-Bold.ttf');
        bold = pw.Font.ttf(boldData);
      } catch (_) {}
      return pw.ThemeData.withFont(base: regular, bold: bold);
    } catch (_) {
      return null;
    }
  }

  Future<void> _exportFilteredMaterialsCsv(List<SubVendorMaterialOutward> filtered) async {
    if (_vendor == null) return;
    final buf = StringBuffer()
      ..writeln('Outward Number,Date,Site,Item Name,Unit,Qty,Base Amount,GST %,GST Amount,Total Amount,Status');
    for (final o in filtered.where((e) => e.isActive)) {
      if (o.items.isEmpty) {
        buf.writeln(
          '"${o.outwardNumber}","${_dateFormat.format(o.outwardDate)}","${_outwardSiteLabel(o).replaceAll('"', '""')}","Material Outward (${o.totalItems} items)","LOT",${o.totalQuantity},${o.subtotal},0,${o.totalGst},${o.totalValue},"${o.status}"',
        );
      } else {
        for (final it in o.items) {
          buf.writeln(
            '"${o.outwardNumber}","${_dateFormat.format(o.outwardDate)}","${_outwardSiteLabel(o).replaceAll('"', '""')}","${it.materialName.replaceAll('"', '""')}","${it.unit}",${it.quantity},${it.baseAmount},${it.gstPercentage},${it.gstAmount},${it.totalPrice},"${o.status}"',
          );
        }
      }
    }
    await _saveAndOpenOrShareBytes(
      Uint8List.fromList(utf8.encode(buf.toString())),
      'Materials_${_vendor!.vendorCode}_${DateTime.now().millisecondsSinceEpoch}.csv',
    );
  }

  Future<void> _downloadCurrentMonthlyPdf() async {
    if (_vendor == null) return;
    final stmt = SubVendorFinancialEngine.calculateMonthlyStatement(
      year: _selectedYear,
      month: _selectedMonth,
      vendorId: _vendor!.id,
      outwards: _outwards,
      ledgerEntries: _ledgerEntries,
    );
    final pdfTheme = await _tryLoadMobilePdfTheme();
    final bytes = await SubVendorStatementBuilder.buildMonthlyStatementPdf(
      vendor: _vendor!,
      statement: stmt,
      receivablesSummary: _customerReceivables,
      pdfTheme: pdfTheme,
    );
    await Printing.layoutPdf(
      onLayout: (_) => bytes,
      name: 'Statement_${_vendor!.vendorCode}_${_selectedYear}_$_selectedMonth.pdf',
    );
  }

  Future<void> _downloadCurrentMonthlyExcel() async {
    if (_vendor == null) return;
    final stmt = SubVendorFinancialEngine.calculateMonthlyStatement(
      year: _selectedYear,
      month: _selectedMonth,
      vendorId: _vendor!.id,
      outwards: _outwards,
      ledgerEntries: _ledgerEntries,
    );
    final bytes = SubVendorStatementBuilder.buildMonthlyStatementExcel(
      vendor: _vendor!,
      statement: stmt,
      receivablesSummary: _customerReceivables,
    );
    await _saveAndOpenOrShareBytes(
      bytes,
      'Statement_${_vendor!.vendorCode}_${_selectedYear}_${_selectedMonth.toString().padLeft(2, '0')}.xlsx',
    );
  }

  Widget _buildMonthlyStatementTab() {
    final s = _s;
    final stmt = SubVendorFinancialEngine.calculateMonthlyStatement(
      year: _selectedYear,
      month: _selectedMonth,
      vendorId: _vendor?.id,
      outwards: _outwards,
      ledgerEntries: _ledgerEntries,
    );

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _selectedMonth,
                decoration: const InputDecoration(labelText: 'Month', border: OutlineInputBorder(), isDense: true),
                items: List.generate(12, (i) {
                  final m = i + 1;
                  return DropdownMenuItem(value: m, child: Text(DateFormat('MMMM').format(DateTime(2026, m, 1))));
                }),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedMonth = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _selectedYear,
                decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder(), isDense: true),
                items: ({
                  ...List.generate(6, (i) => DateTime.now().year - 4 + i),
                  _selectedYear,
                }.toList()
                      ..sort())
                    .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedYear = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                icon: _isExporting
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.picture_as_pdf, size: 16),
                label: Text(_isExporting ? 'Generating...' : s.downloadPdf),
                onPressed: _isExporting
                    ? null
                    : () async {
                        setState(() => _isExporting = true);
                        try {
                          await _downloadCurrentMonthlyPdf();
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('PDF failed: $e'), backgroundColor: _red),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _isExporting = false);
                        }
                      },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.table_view, size: 16, color: _green),
                label: Text(s.downloadExcel, style: const TextStyle(color: _green)),
                onPressed: _isExporting
                    ? null
                    : () async {
                        setState(() => _isExporting = true);
                        try {
                          await _downloadCurrentMonthlyExcel();
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Excel export failed: $e'), backgroundColor: _red),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _isExporting = false);
                        }
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _ledgerSectionCard(
          '${s.monthlyStatement} — ${stmt.monthLabel}',
          _navy,
          {
            s.openingMaterialReceivable: _currency.format(stmt.openingMaterialReceivable),
            s.materialOutward: '${stmt.outwardCount} (${_currency.format(stmt.totalMaterialValue)})',
            s.taxableValue: _currency.format(stmt.totalTaxableAmount),
            'CGST / SGST / IGST': '${_currency.format(stmt.totalCgst)} / ${_currency.format(stmt.totalSgst)} / ${_currency.format(stmt.totalIgst)}',
            s.totalGst: _currency.format(stmt.totalGst),
            'Material Payment Received': _currency.format(stmt.totalMaterialPaymentReceived),
            s.closingMaterialReceivable: _currency.format(stmt.closingMaterialReceivable),
            s.openingAdvanceBalance: _currency.format(stmt.openingAdvanceBalance),
            s.advanceGiven: _currency.format(stmt.totalAdvanceGiven),
            s.advanceRefundReceived: _currency.format(stmt.totalAdvanceRefundReceived),
            s.closingAdvanceBalance: _currency.format(stmt.closingAdvanceBalance),
          },
        ),
        const SizedBox(height: 12),
        _buildGstInputOutputDashboardCard(s, _financialSummary),
        const SizedBox(height: 12),
        _buildPerKwChargesDashboardCard(s, _financialSummary, showAllRows: true),
      ],
    );
  }

  // ===========================================================================
  // TAB 7: NOTIFICATION CENTER
  // ===========================================================================
  Widget _buildNotificationsTab() {
    final s = _s;
    final items = _unifiedNotifications;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${s.notifications} (${items.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
              if (_unreadCount > 0 && _vendor != null)
                TextButton.icon(
                  icon: const Icon(Icons.done_all, size: 16),
                  label: Text(s.markAllRead),
                  onPressed: () async {
                    await AppNotificationService.markAllRead(vendorId: _vendor!.id);
                    await _loadDashboardData(silent: true);
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('No notifications yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  itemBuilder: (ctx, i) {
                    final n = items[i];
                    return Card(
                      color: n.isRead ? Colors.white : const Color(0xFFEFF6FF),
                      child: ListTile(
                        leading: Icon(n.isRead ? Icons.notifications_none : Icons.notifications_active,
                            color: n.isRead ? Colors.grey : _navy),
                        title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
                        subtitle: Text(
                          '${n.message}\n${AppNotificationModules.label(n.moduleName)} • ${DateFormat('dd-MM-yyyy hh:mm a').format(n.createdAt.toLocal())}',
                        ),
                        isThreeLine: true,
                        onTap: () => _showNotificationDetailSheet(n),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 8: MY PROFILE & DISPUTES / QUERIES
  // ===========================================================================
  Widget _buildProfileAndQueriesTab() {
    final s = _s;
    final v = _vendor;
    final cashSitesCount = _assignments.where((a) => !a.isBankLoan).length;
    final loanSitesCount = _assignments.where((a) => a.isBankLoan).length;
    final totalCapKw = _assignments.fold<double>(0.0, (sum, a) => sum + a.siteCapacityKw);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.myProfile, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy)),
                const Divider(),
                _kv('Sub Vendor Name', v?.name ?? '-'),
                _kv('Username / Code', v?.vendorCode ?? '-'),
                _kv('Contact Person', (v?.contactPerson?.trim().isNotEmpty ?? false) ? v!.contactPerson! : '-'),
                _kv('Mobile Number', v?.mobile ?? '-'),
                _kv('Email', (v?.email.trim().isNotEmpty ?? false) ? v!.email : '-'),
                _kv('Address', v?.address ?? '-'),
                _kv('PAN No.', (v?.panNumber?.trim().isNotEmpty ?? false) ? v!.panNumber! : '-'),
                _kv('GSTIN / GST No.', (v?.gstNumber?.trim().isNotEmpty ?? false) ? v!.gstNumber! : '-'),
                _kv('Default Rate / kW', _currency.format(v?.defaultRatePerKw ?? 1000.0)),
                _kv(
                  'Registered Bank',
                  '${v?.bankName ?? '—'} • A/C: ${_maskAccountNumber(v?.accountNumber)} • IFSC: ${v?.ifscCode ?? '—'}'
                  '${v?.upiId != null && v!.upiId!.trim().isNotEmpty ? ' • UPI: ${v.upiId}' : ''}',
                ),
                _kv(
                  'Assigned Sites Summary',
                  '${_assignments.length} Sites (${totalCapKw.toStringAsFixed(2)} kW • $cashSitesCount Cash • $loanSitesCount Loan)',
                ),
                _kv(s.accountStatus, v?.status ?? 'Active'),
                _kv(
                  s.lastLogin,
                  v?.lastLoginAt != null
                      ? DateFormat('dd-MM-yyyy hh:mm a').format(v!.lastLoginAt!.toLocal())
                      : 'Current Session',
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                      icon: const Icon(Icons.lock_reset, size: 16),
                      label: Text(s.changePassword),
                      onPressed: _showChangePasswordDialog,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.support_agent, size: 16),
                      label: Text(s.contactAdmin),
                      onPressed: _showRaiseQueryDialog,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: _red),
                      icon: const Icon(Icons.logout, size: 16),
                      label: Text(s.logout),
                      onPressed: _handleLogout,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      s.queries,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
                      icon: const Icon(Icons.add_comment, size: 16),
                      label: Text(s.raiseQuery),
                      onPressed: _showRaiseQueryDialog,
                    ),
                  ],
                ),
                const Divider(),
                if (_queries.isEmpty)
                  const Padding(padding: EdgeInsets.all(12), child: Center(child: Text('No queries raised yet.')))
                else
                  ..._queries.map((q) {
                    final sortedMsgs = List<SubVendorQueryMessage>.from(q.messages)
                      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ExpansionTile(
                        title: Text('${q.queryNumber} • ${q.subject}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text('${q.category} • ${q.status}${q.referenceNumber != null ? ' • Ref: ${q.referenceNumber}' : ''}'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(q.description),
                                if (q.adminResponse != null && q.adminResponse!.isNotEmpty) ...[
                                  const Divider(),
                                  Text('Admin Response: ${q.adminResponse}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, color: _green)),
                                ],
                                if (sortedMsgs.isNotEmpty) ...[
                                  const Divider(),
                                  const Text('Conversation Thread',
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _navy)),
                                  const SizedBox(height: 6),
                                  ...sortedMsgs.map((m) {
                                    final isAdminMsg = m.senderRole.toLowerCase() == 'admin';
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 6),
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isAdminMsg ? const Color(0xFFECFDF5) : const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isAdminMsg ? const Color(0xFFA7F3D0) : const Color(0xFFBFDBFE),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                '${isAdminMsg ? 'Admin' : (m.senderName.isNotEmpty ? m.senderName : 'You')}',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 11,
                                                  color: isAdminMsg ? _green : _navy,
                                                ),
                                              ),
                                              Text(
                                                DateFormat('dd-MM HH:mm').format(m.createdAt.toLocal()),
                                                style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(m.message, style: const TextStyle(fontSize: 12)),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton.icon(
                                    icon: const Icon(Icons.reply, size: 15),
                                    label: const Text('Reply'),
                                    onPressed: () => _showReplyQueryDialog(q),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showReplyQueryDialog(SubVendorQuery q) async {
    final msgCtrl = TextEditingController();
    bool isSubmitting = false;
    String? formError;

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) => PopScope(
            canPop: !isSubmitting,
            child: AlertDialog(
              title: Text('Reply to ${q.queryNumber}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: msgCtrl,
                    enabled: !isSubmitting,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Your Message *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 8),
                    Text(formError!, style: const TextStyle(color: _red, fontSize: 12)),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          if (msgCtrl.text.trim().isEmpty) {
                            setDlgState(() => formError = 'Please enter a message.');
                            return;
                          }
                          final v = _vendor;
                          if (v == null) return;
                          setDlgState(() {
                            isSubmitting = true;
                            formError = null;
                          });
                          try {
                            await SubVendorService.addQueryMessage(
                              queryId: q.id,
                              vendorId: v.id,
                              vendorName: v.name,
                              message: msgCtrl.text.trim(),
                            );
                            await _loadDashboardData(silent: true);
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Reply sent to Admin!'), backgroundColor: _green),
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDlgState(() {
                                isSubmitting = false;
                                formError = 'Failed: $e';
                              });
                            }
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Send Reply'),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      msgCtrl.dispose();
    }
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 120, child: Text(k, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
        ],
      ),
    );
  }

  Future<void> _showRaiseQueryDialog() async {
    String cat = 'MATERIAL';
    final refCtrl = TextEditingController();
    final subjCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    bool isSubmitting = false;
    String? formError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => PopScope(
          canPop: !isSubmitting,
          child: AlertDialog(
            title: Text(_s.raiseQuery),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: cat,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'SITE', child: Text('Site Assignment')),
                      DropdownMenuItem(value: 'MATERIAL', child: Text('Material Outward')),
                      DropdownMenuItem(value: 'GST', child: Text('GST Calculation')),
                      DropdownMenuItem(value: 'PAYMENT', child: Text('Payment Entry')),
                      DropdownMenuItem(value: 'LEDGER', child: Text('Ledger Balance')),
                      DropdownMenuItem(value: 'OTHER', child: Text('Other / Contact Admin')),
                    ],
                    onChanged: isSubmitting ? null : (v) => setDlgState(() => cat = v ?? 'MATERIAL'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: refCtrl,
                    enabled: !isSubmitting,
                    decoration: const InputDecoration(labelText: 'Reference No (Optional)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: subjCtrl,
                    enabled: !isSubmitting,
                    decoration: const InputDecoration(labelText: 'Subject *', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: descCtrl,
                    enabled: !isSubmitting,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Description *', border: OutlineInputBorder()),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 8),
                    Text(formError!, style: const TextStyle(color: _red, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (subjCtrl.text.trim().isEmpty || descCtrl.text.trim().isEmpty) {
                          setDlgState(() => formError = 'Subject and description are required.');
                          return;
                        }
                        setDlgState(() {
                          isSubmitting = true;
                          formError = null;
                        });
                        try {
                          await SubVendorService.submitQuery(
                            category: cat,
                            subject: subjCtrl.text.trim(),
                            description: descCtrl.text.trim(),
                            referenceNumber: refCtrl.text.trim().isNotEmpty ? refCtrl.text.trim() : null,
                          );
                          await _loadDashboardData(silent: true);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Query submitted to Admin!'), backgroundColor: _green),
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            setDlgState(() {
                              isSubmitting = false;
                              formError = 'Failed: $e';
                            });
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Submit'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showChangePasswordDialog() async {
    final p1 = TextEditingController();
    final p2 = TextEditingController();
    bool isSubmitting = false;
    String? formError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => PopScope(
          canPop: !isSubmitting,
          child: AlertDialog(
            title: Text(_s.changePassword),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: p1,
                    enabled: !isSubmitting,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'New Password (min 6 chars)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: p2,
                    enabled: !isSubmitting,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Confirm Password', border: OutlineInputBorder()),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 8),
                    Text(formError!, style: const TextStyle(color: _red, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
          TextButton(
            onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: isSubmitting
                ? null
                : () async {
                    if (p1.text.length < 6 || p1.text != p2.text) {
                      setDlgState(() => formError = 'Passwords must match and be at least 6 characters.');
                      return;
                    }
                    setDlgState(() {
                      isSubmitting = true;
                      formError = null;
                    });
                    try {
                      await SupabaseService.client.auth.updateUser(UserAttributes(password: p1.text));
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Password changed successfully!'), backgroundColor: _green),
                        );
                      }
                    } catch (e) {
                      if (ctx.mounted) {
                        setDlgState(() {
                          isSubmitting = false;
                          formError = 'Error: $e';
                        });
                      }
                    }
                  },
            child: isSubmitting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Update Password'),
          ),
        ],
      ),
    ),
    ),
  );
  }

  Widget _buildPmSuryaGharTopCard() {
    void openPortal({bool addLead = false}) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PmSuryaGharMobileScreen(
            userRole: 'sub_vendor',
            isSubVendor: true,
            subVendorId: _vendor?.id,
            subVendorName: _vendor?.name,
            openAddLead: addLead,
          ),
        ),
      );
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => openPortal(),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFF59E0B), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFD97706),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.wb_sunny_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PM Surya Ghar',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  SizedBox(height: 1),
                  Text(
                    'Add Lead • Upload Docs • Live Status',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => openPortal(addLead: true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB45309),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
              ),
              icon: const Icon(Icons.add, size: 15),
              label: const Text('Add Lead'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubVendorQuickServicesRow() {
    final v = _vendor;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: v == null
                ? null
                : () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SubVendorQuotationsMarginScreen(
                          vendor: v,
                          initialQuotations: _quotations,
                          initialMarginReceipts: _marginReceipts,
                          receivables: _customerReceivables,
                          assignments: _assignments,
                        ),
                      ),
                    );
                  },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: _navy,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.description_outlined, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Quotations & Margin',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: _navy,
                          ),
                        ),
                        Text(
                          '${_quotations.length} Quotes • ${_marginReceipts.length} Receipts',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: v == null
                ? null
                : () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SubVendorChangeOfNameScreen(
                          vendor: v,
                          initialApplications: _nameChangeApps,
                        ),
                      ),
                    );
                    if (mounted) {
                      _loadDashboardData(silent: true);
                    }
                  },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: _green,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.assignment_ind_outlined, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Change of Name',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF065F46),
                          ),
                        ),
                        Text(
                          '${_nameChangeApps.length} Apps • Docs & Status',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: _green,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInverterDataQuickCard() {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const PmInverterUploadScreen(
              userRole: 'sub_vendor',
            ),
          ),
        );
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDFA),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF99F6E4), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0F766E),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Inverter Data Upload',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF134E4A),
                    ),
                  ),
                  SizedBox(height: 1),
                  Text(
                    'My Customers • Scan Barcode • Serial Photo',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: Color(0xFF0F766E)),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingBalanceHeroCard(
    SubVendorStrings s,
    SubVendorSeparatedBalances b,
    VendorFinancialSummary f,
  ) {
    final isPayable = f.netSettlementPayable >= 0;
    final hasExcessCredit = f.excessInputGstCredit > 0.01;
    final matDueLabel = b.materialReceivableBalance > 0.01
        ? '${_currency.format(b.materialReceivableBalance)} Due'
        : 'Settled';

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _showBalanceBreakdownSheet(f, b),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isPayable
                ? const [Color(0xFF065F46), Color(0xFF047857)]
                : const [Color(0xFF991B1B), Color(0xFFDC2626)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isPayable ? Icons.account_balance_wallet : Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.pendingBalanceSummary,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                ),
                const Text('Details ›', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '${isPayable ? s.netPayableToVendor : s.recoverableFromVendor}: ${_currency.format(f.netSettlementPayable.abs())}',
              style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 5),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _heroMiniChip('Material Due', matDueLabel),
                  const SizedBox(width: 6),
                  _heroMiniChip('Advance', _currency.format(b.advanceBalance.abs())),
                  const SizedBox(width: 6),
                  _heroMiniChip('Customer Due', _currency.format(f.totalCustomerOutstanding)),
                  const SizedBox(width: 6),
                  _heroMiniChip('Output GST', _currency.format(f.totalOutputGst)),
                  const SizedBox(width: 6),
                  _heroMiniChip('Input GST', _currency.format(f.totalCombinedInputGst)),
                  const SizedBox(width: 6),
                  _heroMiniChip(
                    hasExcessCredit ? 'Input Credit' : 'GST Payable',
                    _currency.format(hasExcessCredit ? f.excessInputGstCredit : f.estimatedNetGstPayable),
                  ),
                  const SizedBox(width: 6),
                  _heroMiniChip('Per-kW Charges', _currency.format(f.totalVendorCharges)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroMiniChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildGstInputOutputDashboardCard(SubVendorStrings s, VendorFinancialSummary f) {
    final hasExcess = f.excessInputGstCredit > 0.01;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showGstInputOutputBreakdownSheet(f),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.calculate_outlined, size: 17, color: Color(0xFF7C3AED)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.gstInputVsOutputTitle,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                    ),
                  ),
                  const Text('Breakdown ›', style: TextStyle(fontSize: 11, color: _navy, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              _detailKvRow(s.outputGstLiability, _currency.format(f.totalOutputGst), bold: true),
              _detailKvRow(
                '  (70% @ 5%: ${_currency.format(f.totalOutputGst5On70)} + 30% @ 18%: ${_currency.format(f.totalOutputGst18On30)})',
                '',
              ),
              _detailKvRow(
                s.gstInputGiven,
                '- ${_currency.format(f.totalCombinedInputGst)}',
                valueColor: _green,
                bold: true,
              ),
              _detailKvRow(
                '  (Site ITC: ${_currency.format(f.totalEligibleInputGst)} + Outward GST: ${_currency.format(f.totalOutwardInputGst)})',
                '',
              ),
              const Divider(height: 12),
              _detailKvRow(
                hasExcess ? s.excessInputCredit : s.netGstToPay,
                _currency.format(hasExcess ? f.excessInputGstCredit : f.estimatedNetGstPayable),
                bold: true,
                valueColor: hasExcess ? _green : const Color(0xFFB45309),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPerKwChargesDashboardCard(
    SubVendorStrings s,
    VendorFinancialSummary f, {
    bool showAllRows = false,
  }) {
    final rows = showAllRows ? f.siteDetails : f.siteDetails.take(3).toList();
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showPerKwChargesStatementSheet(f),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.bolt, size: 17, color: _navy),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.perKwChargesStatement,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                    ),
                  ),
                  const Text('Full Statement ›', style: TextStyle(fontSize: 11, color: _navy, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              _detailKvRow(
                'Total Capacity (${f.totalCapacityKw.toStringAsFixed(2)} kW × ${_currency.format(f.averageRatePerKw)}/kW avg)',
                _currency.format(f.totalVendorCharges),
                bold: true,
                valueColor: _navy,
              ),
              if (rows.isNotEmpty) const Divider(height: 12),
              ...rows.map((d) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${d.customerName} (${d.capacityKw.toStringAsFixed(2)} kW × ${_currency.format(d.ratePerKw)})',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _currency.format(d.vendorCharges),
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: _navy),
                        ),
                      ],
                    ),
                  )),
              if (!showAllRows && f.siteDetails.length > 3)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '+ ${f.siteDetails.length - 3} more sites — tap for complete Per-kW Statement',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showBalanceBreakdownSheet(VendorFinancialSummary f, SubVendorSeparatedBalances b) {
    final isPayable = f.netSettlementPayable >= 0;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _detailSheetShell(
        title: _s.pendingBalanceSummary,
        subtitle: '${_vendor?.name ?? 'Sub-Vendor'} (${_vendor?.vendorCode ?? ''})',
        accent: isPayable ? _green : _red,
        body: [
          _detailKvRow(
            isPayable ? _s.netPayableToVendor : _s.recoverableFromVendor,
            _currency.format(f.netSettlementPayable.abs()),
            bold: true,
            valueColor: isPayable ? _green : _red,
          ),
          const Divider(),
          _detailKvRow('Customer Collections Realized (+)', _currency.format(f.effectiveTotalCollection), valueColor: _green),
          if (f.totalDirectVendorPayments > 0)
            _detailKvRow('Direct Material Payments Paid to SIYA (+)', _currency.format(f.totalDirectVendorPayments), valueColor: _green),
          if (f.totalDirectAdvanceRefunds > 0)
            _detailKvRow('Advance Refunds Received (+)', _currency.format(f.totalDirectAdvanceRefunds), valueColor: _green),
          _detailKvRow('Less: Site Material Cost (-)', _currency.format(f.totalMaterialCost), valueColor: _red),
          if (f.totalMaterialOutwardCost > 0)
            _detailKvRow('Less: Unallocated Material Outward (-)', _currency.format(f.totalMaterialOutwardCost), valueColor: _red),
          _detailKvRow('Less: SIYA Per-kW Charges (-)', _currency.format(f.totalVendorCharges), valueColor: _red),
          _detailKvRow('Less: Net GST Liability (-)', _currency.format(f.totalNetGstLiability), valueColor: _red),
          if (f.totalApprovedGstRecovery > 0)
            _detailKvRow('Less: Approved Contractual GST Recovery (-)', _currency.format(f.totalApprovedGstRecovery), valueColor: _red),
          if (f.totalOtherExpenses > 0)
            _detailKvRow('Less: Approved Expenses (-)', _currency.format(f.totalOtherExpenses), valueColor: _red),
          _detailKvRow('Less: Payouts & Advances Paid (-)', _currency.format(f.combinedPaidAndAdvances), valueColor: _red),
          const Divider(),
          _detailKvRow('Material Receivable Due', _currency.format(b.materialReceivableBalance.abs()), bold: true),
          _detailKvRow('Pure Advance Balance (Ledger)', _currency.format(b.pureAdvanceBalance.abs()), bold: true),
          _detailKvRow('Customer Site Pending (All Sites)', _currency.format(f.totalCustomerOutstanding), bold: true),
        ],
      ),
    );
  }

  void _showGstInputOutputBreakdownSheet(VendorFinancialSummary f) {
    final hasExcess = f.excessInputGstCredit > 0.01;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _detailSheetShell(
        title: _s.gstInputVsOutputTitle,
        subtitle: 'Formula: 70% Goods @ 5% + 30% Services @ 18% − Input GST (ITC)',
        accent: const Color(0xFF7C3AED),
        body: [
          _detailKvRow(_s.outputGstLiability, _currency.format(f.totalOutputGst), bold: true),
          _detailKvRow('  70% Supply Goods GST @ 5%', _currency.format(f.totalOutputGst5On70)),
          _detailKvRow('  30% Services / BOS GST @ 18%', _currency.format(f.totalOutputGst18On30)),
          const Divider(),
          _detailKvRow(_s.gstInputGiven, _currency.format(f.totalCombinedInputGst), bold: true, valueColor: _green),
          _detailKvRow('  Site-Allocated Material ITC', _currency.format(f.totalEligibleInputGst)),
          _detailKvRow('  Material Outward Input GST', _currency.format(f.totalOutwardInputGst)),
          const Divider(),
          _detailKvRow(
            hasExcess ? _s.excessInputCredit : _s.netGstToPay,
            _currency.format(hasExcess ? f.excessInputGstCredit : f.estimatedNetGstPayable),
            bold: true,
            valueColor: hasExcess ? _green : const Color(0xFFB45309),
          ),
          if (f.siteDetails.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Site-Wise GST Input vs Output:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: _navy)),
            const SizedBox(height: 6),
            ...f.siteDetails.map((d) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${d.customerName} (${d.consumerNo})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _navy)),
                      const SizedBox(height: 2),
                      Text(
                        'Output GST: ${_currency.format(d.outputGstLiability)}  |  Input ITC: ${_currency.format(d.eligibleInputGstCredit)}  |  Net GST: ${_currency.format(d.netGstLiability)}',
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF334155)),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }

  void _showPerKwChargesStatementSheet(VendorFinancialSummary f) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _detailSheetShell(
        title: _s.perKwChargesStatement,
        subtitle: '${f.totalAssignedSites} Sites • ${f.totalCapacityKw.toStringAsFixed(2)} kW • Avg ${_currency.format(f.averageRatePerKw)}/kW',
        accent: _navy,
        body: [
          _detailKvRow(_s.totalPerKwCharges, _currency.format(f.totalVendorCharges), bold: true, valueColor: _navy),
          _detailKvRow('Total Assigned Capacity', '${f.totalCapacityKw.toStringAsFixed(2)} kW'),
          _detailKvRow('Total Site Quotation', _currency.format(f.totalSiteAmount)),
          _detailKvRow('Customer Collected', _currency.format(f.totalCustomerCollection), valueColor: _green),
          _detailKvRow('Customer Balance Due', _currency.format(f.totalCustomerOutstanding), valueColor: _amber),
          const Divider(),
          if (f.siteDetails.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No assigned sites for Per-kW charges yet.'),
            )
          else
            ...f.siteDetails.map((d) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${d.customerName} (${d.consumerNo})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: _navy),
                            ),
                          ),
                          Text(
                            _currency.format(d.vendorCharges),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _navy),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${d.capacityKw.toStringAsFixed(2)} kW × ${_currency.format(d.ratePerKw)}/kW  •  Quote: ${_currency.format(d.totalSiteAmount)}  •  Due: ${_currency.format(d.customerOutstanding)}',
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                      ),
                    ],
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildCustomerReceivablesHomeSection(
    SubVendorStrings s,
    SubVendorCustomerReceivablesSummary r,
  ) {
    final hasAnyData =
        r.activeSitesCount > 0 || r.transactions.isNotEmpty || r.flaggedForAdminReviewCount > 0;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.account_balance_wallet_outlined, color: _navy, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.customerReceivablesSection,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
                  ),
                ),
                InkWell(
                  onTap: () => _showCustomerReceivablesDetailSheet(initialCategory: null),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'All Details ›',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _navy),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Card 1: Overall Total Receivables Summary (Pending & Overdue kept separate)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showCustomerReceivablesDetailSheet(initialCategory: null),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F4FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _navy.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.totalReceivables,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _navy),
                          ),
                        ),
                        Text(
                          _currency.format(r.totalPendingAmount),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: r.totalPendingAmount > 0.01 ? _red : _green,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        _miniMetricPair('Total', _currency.format(r.totalReceivablesContractValue), _navy),
                        _miniMetricPair('Received', _currency.format(r.totalAmountReceived), _green),
                        _miniMetricPair(
                          'Pending',
                          _currency.format(r.totalPendingAmount),
                          r.totalPendingAmount > 0.01 ? _amber : _green,
                        ),
                        _miniMetricPair(
                          s.totalOverdue,
                          _currency.format(r.totalOverdueAmount),
                          r.totalOverdueAmount > 0.01 ? _red : const Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (!hasAnyData) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 16, color: Color(0xFF64748B)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'No customer receivables recorded for assigned sites yet.',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _loadDashboardData(),
                      child: const Text('Refresh', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            // Separate Category Cards Row 1: Margin Receipt & Customer Cash
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _receivableCategoryCard(
                    title: s.marginReceipt,
                    catTotal: r.marginReceipt,
                    accent: const Color(0xFF7C3AED),
                    icon: Icons.receipt_long,
                    receivedLabel: 'Received',
                    onTap: () => _showCustomerReceivablesDetailSheet(
                      initialCategory: CustomerReceivableCategory.marginReceipt,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _receivableCategoryCard(
                    title: s.customerCash,
                    catTotal: r.customerCash,
                    accent: _green,
                    icon: Icons.payments_outlined,
                    receivedLabel: 'Received',
                    onTap: () => _showCustomerReceivablesDetailSheet(
                      initialCategory: CustomerReceivableCategory.customerCash,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Separate Category Cards Row 2: Loan Account & Other Receivables
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _receivableCategoryCard(
                    title: s.loanAccount,
                    catTotal: r.loanAccount,
                    accent: _navy,
                    icon: Icons.account_balance_outlined,
                    receivedLabel: s.loanDisbursed,
                    onTap: () => _showCustomerReceivablesDetailSheet(
                      initialCategory: CustomerReceivableCategory.loanAccount,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _receivableCategoryCard(
                    title: s.otherReceivables,
                    catTotal: r.otherReceivables,
                    accent: _amber,
                    icon: Icons.add_card_outlined,
                    receivedLabel: 'Received',
                    onTap: () => _showCustomerReceivablesDetailSheet(
                      initialCategory: CustomerReceivableCategory.otherReceivable,
                    ),
                  ),
                ),
              ],
            ),
            if (r.flaggedForAdminReviewCount > 0) ...[
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showCustomerReceivablesDetailSheet(
                  initialCategory: CustomerReceivableCategory.unclassified,
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFF59E0B)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB45309)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${r.flaggedForAdminReviewCount} payment record(s) ${s.adminReviewFlagged}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const Text('View ›', style: TextStyle(fontSize: 11, color: Color(0xFF92400E))),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniMetricPair(String label, String value, Color color) {
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
        children: [
          TextSpan(text: '$label: '),
          TextSpan(
            text: value,
            style: TextStyle(fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }

  Widget _receivableCategoryCard({
    required String title,
    required CustomerReceivableCategoryTotal catTotal,
    required Color accent,
    required IconData icon,
    required String receivedLabel,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: accent),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: accent),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.chevron_right, size: 15, color: accent),
              ],
            ),
            const SizedBox(height: 6),
            _catAmtLine('Total', _currency.format(catTotal.totalAmount), const Color(0xFF0F172A)),
            const SizedBox(height: 2),
            _catAmtLine(receivedLabel, _currency.format(catTotal.receivedAmount), _green),
            const SizedBox(height: 2),
            _catAmtLine(
              'Pending',
              _currency.format(catTotal.pendingAmount),
              catTotal.pendingAmount > 0.01 ? _red : _green,
            ),
          ],
        ),
      ),
    );
  }

  Widget _catAmtLine(String label, String amount, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          amount,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
        ),
      ],
    );
  }

  void _showCustomerReceivablesDetailSheet({
    CustomerReceivableCategory? initialCategory,
  }) {
    CustomerReceivableCategory? selectedCat = initialCategory;
    String statusFilter = 'All'; // All, Pending, Received, Overdue
    String searchQuery = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final r = _customerReceivables;
          final catTotal = selectedCat == null
              ? CustomerReceivableCategoryTotal(
                  category: CustomerReceivableCategory.customerCash,
                  totalAmount: r.totalReceivablesContractValue,
                  receivedAmount: r.totalAmountReceived,
                  pendingAmount: r.totalPendingAmount,
                  overdueAmount: r.totalOverdueAmount,
                  siteCount: r.activeSitesCount,
                  transactionCount: r.transactions.length,
                )
              : r.categoryTotal(selectedCat!);

          final q = searchQuery.trim().toLowerCase();

          final matchingSites = r.siteBreakdowns.where((sb) {
            if (selectedCat == CustomerReceivableCategory.unclassified) {
              return sb.unclassifiedCount > 0;
            }
            if (selectedCat != null) {
              final ct = sb.forCategory(selectedCat!);
              if (ct.totalAmount <= 0 && ct.receivedAmount <= 0 && ct.pendingAmount <= 0) {
                return false;
              }
              if (statusFilter == 'Pending' && ct.pendingAmount <= 0.01) return false;
              if (statusFilter == 'Received' && ct.receivedAmount <= 0.01) return false;
              if (statusFilter == 'Overdue' && (!sb.isOverdue || ct.pendingAmount <= 0.01)) {
                return false;
              }
            } else {
              if (statusFilter == 'Pending' && sb.pendingAmount <= 0.01) return false;
              if (statusFilter == 'Received' && sb.receivedAmount <= 0.01) return false;
              if (statusFilter == 'Overdue' && !sb.isOverdue) return false;
            }
            if (q.isEmpty) return true;
            final blob =
                '${sb.assignment.customerName ?? ''} ${sb.assignment.consumerNo ?? ''} ${sb.assignment.id}'
                    .toLowerCase();
            return blob.contains(q);
          }).toList();

          final matchingTxs = r.transactionsForCategory(selectedCat).where((t) {
            if (statusFilter == 'Pending' && !t.isPending && t.pendingAmount <= 0.01) return false;
            if (statusFilter == 'Received' && !t.isApproved) return false;
            if (statusFilter == 'Overdue' && !t.isOverdue) return false;
            if (q.isEmpty) return true;
            final blob =
                '${t.customerName} ${t.consumerNo} ${t.assignmentId} ${t.receiptOrTransactionId} ${t.referenceNumber} ${t.paymentMode}'
                    .toLowerCase();
            return blob.contains(q);
          }).toList();

          final titleText = selectedCat == null
              ? _s.totalReceivables
              : '${selectedCat!.label} Details';

          return DraggableScrollableSheet(
            initialChildSize: 0.85,
            minChildSize: 0.5,
            maxChildSize: 0.95,
            expand: false,
            builder: (_, scrollCtrl) => Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          titleText,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _navy,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('All Receivables'),
                          selected: selectedCat == null,
                          onSelected: (_) => setModalState(() => selectedCat = null),
                        ),
                        const SizedBox(width: 6),
                        for (final cat in [
                          CustomerReceivableCategory.marginReceipt,
                          CustomerReceivableCategory.customerCash,
                          CustomerReceivableCategory.loanAccount,
                          CustomerReceivableCategory.otherReceivable,
                          if (r.flaggedForAdminReviewCount > 0)
                            CustomerReceivableCategory.unclassified,
                        ]) ...[
                          ChoiceChip(
                            label: Text(cat.label),
                            selected: selectedCat == cat,
                            onSelected: (_) => setModalState(() => selectedCat = cat),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        _miniMetricPair('Total', _currency.format(catTotal.totalAmount), _navy),
                        _miniMetricPair(
                          selectedCat == CustomerReceivableCategory.loanAccount
                              ? _s.loanDisbursed
                              : 'Received',
                          _currency.format(catTotal.receivedAmount),
                          _green,
                        ),
                        _miniMetricPair(
                          'Pending',
                          _currency.format(catTotal.pendingAmount),
                          catTotal.pendingAmount > 0.01 ? _amber : _green,
                        ),
                        _miniMetricPair(
                          'Overdue',
                          _currency.format(catTotal.overdueAmount),
                          catTotal.overdueAmount > 0.01 ? _red : const Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Search Customer, Site ID, Consumer No, UTR...',
                            prefixIcon: Icon(Icons.search, size: 17),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => setModalState(() => searchQuery = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        value: statusFilter,
                        items: const [
                          DropdownMenuItem(value: 'All', child: Text('All')),
                          DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                          DropdownMenuItem(value: 'Received', child: Text('Received')),
                          DropdownMenuItem(value: 'Overdue', child: Text('Overdue')),
                        ],
                        onChanged: (v) => setModalState(() => statusFilter = v ?? 'All'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: (matchingSites.isEmpty && matchingTxs.isEmpty)
                        ? const Center(
                            child: Text('No records match this receivable category.'),
                          )
                        : ListView(
                            controller: scrollCtrl,
                            children: [
                              if (matchingSites.isNotEmpty) ...[
                                Text(
                                  'Customer-wise Balances (${matchingSites.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5,
                                    color: _navy,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                ...matchingSites.map((sb) {
                                  final a = sb.assignment;
                                  final metrics = selectedCat == null
                                      ? (total: sb.totalAmount, recv: sb.receivedAmount, pend: sb.pendingAmount)
                                      : () {
                                          final c = sb.forCategory(selectedCat!);
                                          return (total: c.totalAmount, recv: c.receivedAmount, pend: c.pendingAmount);
                                        }();
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '${a.customerName ?? 'Customer'} (${a.consumerNo ?? '—'})',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12.5,
                                                    color: _navy,
                                                  ),
                                                ),
                                              ),
                                              if (sb.isOverdue)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: _red.withValues(alpha: 0.1),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: const Text(
                                                    'Overdue',
                                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _red),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Site ID: ${a.id}${a.customerPaymentDueDate != null ? ' • Due: ${_dateFormat.format(a.customerPaymentDueDate!)}' : ''}',
                                            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 10,
                                            runSpacing: 2,
                                            children: [
                                              _miniMetricPair('Total', _currency.format(metrics.total), _navy),
                                              _miniMetricPair('Received', _currency.format(metrics.recv), _green),
                                              _miniMetricPair(
                                                'Pending',
                                                _currency.format(metrics.pend),
                                                metrics.pend > 0.01 ? _red : _green,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                                const SizedBox(height: 10),
                              ],
                              Text(
                                'Transactions (${matchingTxs.length})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                  color: _navy,
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (matchingTxs.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Text(
                                    'No payments or receipts recorded in this category yet.',
                                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                  ),
                                )
                              else
                                ...matchingTxs.map((tx) {
                                  final badgeColor = tx.needsAdminReview
                                      ? _amber
                                      : (tx.isApproved
                                          ? _green
                                          : (tx.isCancelled ? _red : _amber));
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(color: badgeColor.withValues(alpha: 0.35)),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  tx.customerName,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 13,
                                                    color: _navy,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                _currency.format(tx.transactionAmount),
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.5,
                                                  color: badgeColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          _detailKvRow('Site ID', tx.assignmentId),
                                          _detailKvRow('Consumer No', tx.consumerNo),
                                          _detailKvRow('Receipt / Txn ID', tx.receiptOrTransactionId),
                                          _detailKvRow('Payment Date', _dateFormat.format(tx.paymentDate)),
                                          _detailKvRow('Payment Mode', tx.paymentMode),
                                          _detailKvRow('Reference No', tx.referenceNumber),
                                          _detailKvRow('Payment Status', tx.paymentStatus, bold: true, valueColor: badgeColor),
                                          _detailKvRow('Total Amount', _currency.format(tx.totalAmount)),
                                          _detailKvRow('Received Amount', _currency.format(tx.receivedAmount), valueColor: _green),
                                          _detailKvRow(
                                            'Pending Amount',
                                            _currency.format(tx.pendingAmount),
                                            valueColor: tx.pendingAmount > 0.01 ? _red : _green,
                                          ),
                                          if (tx.reviewReason != null && tx.reviewReason!.isNotEmpty)
                                            Text(
                                              'Admin Review: ${tx.reviewReason}',
                                              style: const TextStyle(fontSize: 11, color: _amber, fontWeight: FontWeight.w600),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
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

  Widget _buildIssuedMaterialCountsCard(
    SubVendorStrings s,
    SubVendorCumulativeMaterialCounts counts,
  ) {
    final categories = [
      (s.catSolarPanels, counts.solarPanels, Icons.solar_power_rounded, const Color(0xFF0284C7)),
      (s.catInverters, counts.inverters, Icons.electric_bolt_rounded, const Color(0xFF7C3AED)),
      (s.catAcdbDcdb, counts.acdbDcdb, Icons.electrical_services_rounded, _amber),
      (s.catCables, counts.cables, Icons.cable_rounded, const Color(0xFF0D9488)),
      (s.catGiStructure, counts.giStructure, Icons.foundation_rounded, const Color(0xFF475569)),
      (s.catOtherMaterials, counts.otherMaterials, Icons.category_outlined, _navy),
    ];

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _tabController.animateTo(2),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: _navy.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.inventory_2_outlined, size: 18, color: _navy),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.issuedMaterialCountsTitle,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: _navy),
                        ),
                        Text(
                          s.issuedMaterialCountsSubtitle,
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
                ],
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.35,
                children: categories.map((cat) {
                  final color = cat.$4;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: color.withValues(alpha: 0.18)),
                    ),
                    child: Row(
                      children: [
                        Icon(cat.$3, size: 18, color: color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                cat.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
                              ),
                              Text(
                                SubVendorCumulativeMaterialCounts.formatQty(cat.$2),
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              if (counts.returnedTotal > 0) ...[
                const SizedBox(height: 8),
                Text(
                  'Gross Issued: ${SubVendorCumulativeMaterialCounts.formatQty(counts.grossIssuedTotal)} • Confirmed Returns (-): ${SubVendorCumulativeMaterialCounts.formatQty(counts.returnedTotal)}',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, fontWeight: FontWeight.w500),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
