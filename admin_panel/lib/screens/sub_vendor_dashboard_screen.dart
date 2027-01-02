import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_notification_service.dart';
import '../services/bank_loan_quotation_service.dart';
import '../services/margin_money_receipt_service.dart';
import '../services/settings_service.dart';
import '../services/solar_quotation_font_helper.dart';
import '../services/sub_vendor_account_ledger_pdf_service.dart';
import '../services/sub_vendor_account_ledger_service.dart';
import '../services/sub_vendor_material_outward_pdf_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_portal_service.dart';
import '../services/sub_vendor_realtime_sync.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import '../utils/universal_file_saver.dart';
import '../widgets/sub_vendor_change_of_name_dialog.dart';
import '../widgets/sub_vendor_quotations_margin_dialog.dart';
import 'login_screen.dart';
import 'pm_inverter_screen.dart';

final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _dateFormat = DateFormat('dd-MM-yyyy');

/// Web Sub-Vendor Portal (SIYA ONE Final Development Specification)
/// - Read-only access isolated strictly to the logged-in Sub-Vendor's own data.
/// - Simple My Sites list ONLY (No Site Details Screen, no drill-down, no installation tracking).
/// - Separated Material Account, Advance/Deposit Account & Net Outstanding using SubVendorFinancialEngine.
/// - Full GST breakdown (Taxable, CGST, SGST, IGST, Inclusive/Exclusive), Payments, Monthly Statement
///   (PDF + Excel .xlsx), Notification Center, Disputes/Queries, Marathi & English UI, and Supabase Realtime.
class SubVendorDashboardScreen extends StatefulWidget {
  final SubVendor? preloadedVendor;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorMaterialTransaction>? preloadedMaterials;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final List<SubVendorAccountLedgerEntry>? preloadedLedgerEntries;

  const SubVendorDashboardScreen({
    super.key,
    this.preloadedVendor,
    this.preloadedAssignments,
    this.preloadedMaterials,
    this.preloadedOutwards,
    this.preloadedLedgerEntries,
  });

  @override
  State<SubVendorDashboardScreen> createState() => _SubVendorDashboardScreenState();
}

class _SubVendorDashboardScreenState extends State<SubVendorDashboardScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  static const Color _gold = Color(0xFFF59E0B);
  static const Color _red = Color(0xFFDC2626);
  static const String _prefLangKey = 'sub_vendor_portal_language';

  SubVendor? _vendor;
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _siteMaterials = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<VendorPayout> _payouts = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<SubVendorNotification> _notifications = [];
  List<AppNotificationItem> _unifiedNotifications = [];
  List<SubVendorQuery> _queries = [];
  List<SubVendorTransactionAudit> _audits = [];
  List<SolarQuotation> _quotations = [];
  List<CustomerMarginReceipt> _marginReceipts = [];
  List<MsedclChangeOfNameApplication> _nameChangeApps = [];
  SubVendorRealtimeSyncManager? _realtimeSync;

  bool _isLoading = true;
  String? _errorMessage;
  String _searchQuery = '';
  String _siteTypeFilter = 'All'; // 'All', 'Cash', 'Loan'
  String _materialStatusFilter = 'All'; // 'All', 'Active', 'Cancelled'
  String _materialSiteFilter = 'All';
  String _materialViewMode = 'history'; // 'history', 'site_issues', 'material_wise', 'monthly'
  String _ledgerModeFilter = 'All';
  String _custPaySiteFilter = 'All';
  String _custPayStatusFilter = 'All';
  DateTime? _filterFromDate;
  DateTime? _filterToDate;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  SubVendorLanguage _language = SubVendorLanguage.english;

  late TabController _tabController;

  SubVendorStrings get _s => SubVendorStrings(_language);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 9, vsync: this);
    _vendor = widget.preloadedVendor;
    _loadLanguagePref();
    if (_vendor != null &&
        (widget.preloadedMaterials != null ||
            widget.preloadedOutwards != null ||
            widget.preloadedAssignments != null)) {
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
      _isLoading = false;
    } else {
      _loadDashboardData();
    }
  }

  @override
  void dispose() {
    _realtimeSync?.dispose();
    _realtimeSync = null;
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
    _realtimeSync ??= SubVendorRealtimeSyncManager(
      onSyncRequested: () => _loadDashboardData(silent: true),
    );
    _realtimeSync!.start(
      channelPrefix: 'sub_vendor_web',
      vendorId: vendorId,
    );
  }

  Future<void> _loadDashboardData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final v = _vendor ?? await SubVendorService.fetchCurrentVendorProfile();
      if (v == null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'No active Sub-Vendor profile linked to this account.';
          });
        }
        return;
      }
      if (v.isBlocked) {
        await SupabaseService.signOut();
        if (mounted) _handleLogout();
        return;
      }

      _vendor = v;
      await SubVendorPortalService.recordVendorLastLogin();
      _subscribeRealtime(v.id);

      final results = await Future.wait([
        SubVendorService.fetchAssignments(vendorId: v.id).catchError((_) => <VendorSiteAssignment>[]),
        SubVendorMaterialOutwardService.fetchOutwards().catchError((_) => <SubVendorMaterialOutward>[]),
        SubVendorAccountLedgerService.fetchLedgerEntries(vendorId: v.id, statusFilter: 'All')
            .catchError((_) => <SubVendorAccountLedgerEntry>[]),
        SubVendorPortalService.fetchNotifications(vendorId: v.id).catchError((_) => <SubVendorNotification>[]),
        SubVendorPortalService.fetchQueries(vendorId: v.id).catchError((_) => <SubVendorQuery>[]),
        SubVendorPortalService.fetchTransactionAudits(vendorId: v.id).catchError((_) => <SubVendorTransactionAudit>[]),
        SubVendorService.fetchVendorMaterials(v.id).catchError((_) => <VendorMaterialTransaction>[]),
        SubVendorService.fetchVendorPayouts(v.id).catchError((_) => <VendorPayout>[]),
        AppNotificationService.fetchMyNotifications(vendorId: v.id).catchError((_) => <AppNotificationItem>[]),
      ]);

      final assignments = (results[0] as List<VendorSiteAssignment>)
          .where((a) => a.vendorId == v.id && a.status.toLowerCase() != 'cancelled')
          .toList();
      final customerPayments = await SubVendorPortalService.fetchAssignedSiteCustomerPayments(
        v.id,
        assignments: assignments,
      ).catchError((_) => <VendorCustomerPayment>[]);
      final extraResults = await Future.wait([
        SubVendorPortalService.fetchQuotationsForSites(
          assignments: assignments,
          subVendorId: v.id,
        ).catchError((_) => <SolarQuotation>[]),
        SubVendorPortalService.fetchMarginReceiptsForSites(
          assignments: assignments,
          subVendorId: v.id,
        ).catchError((_) => <CustomerMarginReceipt>[]),
        SubVendorPortalService.fetchSubVendorNameChangeApplications()
            .catchError((_) => <MsedclChangeOfNameApplication>[]),
      ]);
      final ledgerEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        results[2] as List<SubVendorAccountLedgerEntry>,
        vendorId: v.id,
        includeCancelled: true,
      );
      final outwards = _enrichOutwardsWithSites(
        (results[1] as List<SubVendorMaterialOutward>).where((o) => o.vendorId == v.id).toList(),
        assignments,
        ledgerEntries: ledgerEntries,
      );
      final notifications = results[3] as List<SubVendorNotification>;
      final queries = results[4] as List<SubVendorQuery>;
      final audits = results[5] as List<SubVendorTransactionAudit>;
      final siteMaterials = _enrichSiteMaterials(
        (results[6] as List<VendorMaterialTransaction>).where((m) => m.vendorId == v.id).toList(),
        assignments,
      );
      final payouts = (results[7] as List<VendorPayout>).where((p) => p.vendorId == v.id).toList();
      final unifiedNotifications = results[8] as List<AppNotificationItem>;

      if (mounted) {
        setState(() {
          _assignments = assignments;
          _siteMaterials = siteMaterials;
          _payouts = payouts;
          _customerPayments = customerPayments;
          _outwards = outwards;
          _ledgerEntries = ledgerEntries;
          _notifications = notifications;
          _unifiedNotifications = unifiedNotifications.isNotEmpty
              ? unifiedNotifications
              : notifications.map(AppNotificationItem.fromSubVendorNotification).toList();
          _queries = queries;
          _audits = audits;
          _quotations = extraResults[0] as List<SolarQuotation>;
          _marginReceipts = extraResults[1] as List<CustomerMarginReceipt>;
          _nameChangeApps = extraResults[2] as List<MsedclChangeOfNameApplication>;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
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
        materialOutwards: _outwards,
        accountLedgerEntries: _ledgerEntries,
      );

  List<SubVendorMaterialOutward> get _activeOutwards =>
      _outwards.where((o) => o.isActive).toList();

  double get _totalMaterialQuantity =>
      SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalQuantity);
  double get _totalMaterialValue =>
      SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalValue);
  double get _totalGst =>
      SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalGst);
  double get _totalPaymentReceived =>
      SubVendorFinancialEngine.round2(_balances.totalMaterialPaymentsReceived + _balances.totalAdvanceRefundReceived);
  int get _unreadCount => _unifiedNotifications.where((n) => !n.isRead).length;

  SubVendorCumulativeMaterialCounts get _cumulativeMaterialCounts =>
      SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
        siteMaterials: _siteMaterials,
        materialOutwards: _outwards,
        vendorId: _vendor?.id,
      );

  SubVendorCustomerReceivablesSummary get _customerReceivables =>
      SubVendorCustomerReceivablesSummary.compute(
        vendorId: _vendor?.id ?? '',
        assignments: _assignments,
        customerPayments: _customerPayments,
        marginReceipts: _marginReceipts,
      );

  Future<void> _handleLogout() async {
    await _realtimeSync?.dispose();
    _realtimeSync = null;
    await SupabaseService.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.solar_power, size: 20, color: _gold),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _vendor?.name ?? 'Sub-Vendor Portal',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_vendor?.vendorCode.isNotEmpty == true) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(_vendor!.vendorCode, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
            Text(
              s.portalSubtitle,
              style: const TextStyle(fontSize: 9.5, color: Color(0xFFBAE6FD), letterSpacing: 0.5),
            ),
          ],
        ),
        actions: [
          SegmentedButton<SubVendorLanguage>(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.all(Colors.white),
              backgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? _gold.withValues(alpha: 0.35) : Colors.transparent),
              side: WidgetStateProperty.all(const BorderSide(color: Colors.white38)),
              padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 8, vertical: 0)),
            ),
            segments: const [
              ButtonSegment(value: SubVendorLanguage.english, label: Text('EN', style: TextStyle(fontSize: 11))),
              ButtonSegment(value: SubVendorLanguage.marathi, label: Text('मराठी', style: TextStyle(fontSize: 11))),
            ],
            selected: {_language},
            onSelectionChanged: (vals) => _toggleLanguage(vals.first),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Badge(
              isLabelVisible: _unreadCount > 0,
              label: Text('$_unreadCount'),
              child: const Icon(Icons.notifications_outlined),
            ),
            tooltip: s.notifications,
            onPressed: () => _tabController.animateTo(7),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => _loadDashboardData(),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: s.logout,
            onPressed: _handleLogout,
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
            Tab(icon: const Icon(Icons.dashboard_outlined, size: 17), text: s.dashboard),
            Tab(icon: const Icon(Icons.location_on_outlined, size: 17), text: '${s.mySites} (${_assignments.length})'),
            Tab(icon: const Icon(Icons.inventory_2_outlined, size: 17), text: s.materialOutward),
            Tab(icon: const Icon(Icons.payments_outlined, size: 17), text: s.payments),
            Tab(icon: const Icon(Icons.account_balance_wallet_outlined, size: 17), text: s.customerPayments),
            Tab(icon: const Icon(Icons.menu_book_outlined, size: 17), text: s.ledger),
            Tab(icon: const Icon(Icons.calendar_month_outlined, size: 17), text: s.monthlyStatement),
            Tab(
              icon: Badge(
                isLabelVisible: _unreadCount > 0,
                label: Text('$_unreadCount'),
                child: const Icon(Icons.notifications_active_outlined, size: 17),
              ),
              text: s.notifications,
            ),
            Tab(icon: const Icon(Icons.person_outline, size: 17), text: '${s.queries} / ${s.myProfile}'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null && _vendor == null
              ? _buildErrorView()
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildDashboardTab(),
                    _buildSimpleMySitesTab(),
                    _buildMaterialsTab(),
                    _buildPaymentsTab(),
                    _buildCustomerPaymentsTab(),
                    _buildLedgerTab(),
                    _buildMonthlyStatementTab(),
                    _buildNotificationsTab(),
                    _buildQueriesAndProfileTab(),
                  ],
                ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Card(
        margin: const EdgeInsets.all(24),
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
      ),
    );
  }

  // ===========================================================================
  // TAB 1: DASHBOARD (7 KPI CARDS + RECENT ACTIVITY)
  // ===========================================================================
  Widget _buildDashboardTab() {
    final s = _s;
    final b = _balances;
    final f = _financialSummary;
    final paymentEntries = _ledgerEntries
        .where((e) => e.transactionType == 'MATERIAL_PAYMENT' || e.transactionType == 'ADVANCE_REFUND')
        .toList()
      ..sort((a, c) => c.transactionDate.compareTo(a.transactionDate));
    final recentOutwards = List<SubVendorMaterialOutward>.from(_outwards)
      ..sort((a, c) => c.outwardDate.compareTo(a.outwardDate));
    final cashCount = _assignments.where((a) => !a.isBankLoan).length;
    final loanCount = _assignments.where((a) => a.isBankLoan).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPendingBalanceHeroBanner(s, b, f),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFFBFDBFE)),
                  ),
                  color: const Color(0xFFEFF6FF),
                  child: ListTile(
                    onTap: () => showDialog(
                      context: context,
                      builder: (_) => SubVendorQuotationsMarginDialog(
                        quotations: _quotations,
                        marginReceipts: _marginReceipts,
                        receivables: _customerReceivables,
                        assignments: _assignments,
                      ),
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF0D2B6F),
                      child: Icon(Icons.description_outlined, color: Colors.white, size: 19),
                    ),
                    title: const Text(
                      'Quotations & Margin Receipts',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF0D2B6F)),
                    ),
                    subtitle: Text(
                      '${_quotations.length} Quotations • ${_marginReceipts.length} Margin Receipts • Print & Share',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 18, color: Color(0xFF0D2B6F)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFFFDE68A)),
                  ),
                  color: const Color(0xFFFFFBEB),
                  child: ListTile(
                    onTap: _vendor == null
                        ? null
                        : () => showDialog(
                              context: context,
                              builder: (_) => SubVendorChangeOfNameDialog(
                                vendor: _vendor!,
                                initialApplications: _nameChangeApps,
                                onUpdated: () => _loadDashboardData(silent: true),
                              ),
                            ),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFD97706),
                      child: Icon(Icons.assignment_ind_outlined, color: Colors.white, size: 19),
                    ),
                    title: const Text(
                      'MSEDCL Change of Name',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF92400E)),
                    ),
                    subtitle: Text(
                      '${_nameChangeApps.length} Applications • Apply, Upload Docs & Track Status',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 18, color: Color(0xFFD97706)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFF99F6E4)),
                  ),
                  color: const Color(0xFFF0FDFA),
                  child: ListTile(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('SIYA ONE — Inverter Data Upload')),
                          body: const PmInverterScreen(userRole: 'sub_vendor'),
                        ),
                      ),
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF0F766E),
                      child: Icon(Icons.bolt_rounded, color: Colors.white, size: 19),
                    ),
                    title: const Text(
                      'Inverter Data Upload',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Color(0xFF134E4A)),
                    ),
                    subtitle: const Text(
                      'Add Serial No • Upload JPEG • Excel Export',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 18, color: Color(0xFF0F766E)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _kpiCard(
                s.totalAssignedSites,
                '${_assignments.length}',
                Icons.location_on,
                _navy,
                subtitle: '$cashCount Cash • $loanCount Bank Loan',
                onTap: () => _openSitesTabWithFilter('All'),
              ),
              _kpiCard(s.totalMaterialReceived, '${_totalMaterialQuantity.toStringAsFixed(2)} Qty', Icons.inventory_2, _amber,
                  onTap: () => _tabController.animateTo(2)),
              _kpiCard(s.totalMaterialValue, _currency.format(_totalMaterialValue), Icons.receipt_long, _navy,
                  onTap: () => _tabController.animateTo(2)),
              _kpiCard(s.totalGst, _currency.format(_totalGst), Icons.percent, const Color(0xFF0284C7),
                  onTap: () => _tabController.animateTo(2)),
              _kpiCard(s.totalPaymentReceived, _currency.format(_totalPaymentReceived), Icons.payments, _green,
                  onTap: () => _tabController.animateTo(3)),
              _kpiCard(
                s.materialReceivableBalance,
                _currency.format(b.materialReceivableBalance.abs()),
                Icons.account_balance_wallet,
                b.materialReceivableBalance > 0.01 ? _red : _green,
                subtitle: b.materialReceivableBalance > 0.01 ? 'Receivable' : 'Settled',
                onTap: () => _tabController.animateTo(5),
              ),
              _kpiCard(
                s.advanceDepositBalance,
                _currency.format(b.advanceBalance.abs()),
                Icons.savings,
                b.advanceBalance > 0.01 ? _amber : _green,
                onTap: () => _tabController.animateTo(5),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildWebIssuedMaterialCountsCard(s, _cumulativeMaterialCounts),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildWebGstInputOutputCard(s, f)),
              const SizedBox(width: 14),
              Expanded(child: _buildWebPerKwChargesCard(s, f)),
            ],
          ),
          const SizedBox(height: 18),
          _recentBox(
            title: 'Assigned Sites (Cash vs Loan)',
            onViewAll: () => _openSitesTabWithFilter('All'),
            headerExtra: _assignments.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          label: Text('Cash Sites: $cashCount'),
                          backgroundColor: _green.withValues(alpha: 0.08),
                          onPressed: () => _openSitesTabWithFilter('Cash'),
                        ),
                        ActionChip(
                          label: Text('Bank Loan Sites: $loanCount'),
                          backgroundColor: _navy.withValues(alpha: 0.08),
                          onPressed: () => _openSitesTabWithFilter('Loan'),
                        ),
                      ],
                    ),
                  ),
            children: _assignments.take(5).map((site) {
              final isLoan = site.isBankLoan;
              final typeColor = isLoan ? _navy : _green;
              return ListTile(
                dense: true,
                onTap: () => _showDashboardSiteDialog(site),
                leading: CircleAvatar(
                  radius: 15,
                  backgroundColor: typeColor.withValues(alpha: 0.12),
                  child: Icon(isLoan ? Icons.account_balance : Icons.payments, size: 15, color: typeColor),
                ),
                title: Text('${site.customerName ?? 'Customer Site'} (${site.consumerNo ?? 'N/A'})',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  '${_siteTypeBadgeLabel(site)} • ${site.siteCapacityKw} kW'
                  '${isLoan && (site.loanBankName?.trim().isNotEmpty ?? false) ? ' • Bank: ${site.loanBankName}' : ''}',
                ),
                trailing: const Icon(Icons.chevron_right, size: 18),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (ctx, c) {
              final twoCol = c.maxWidth >= 900;
              final matSection = _recentBox(
                title: s.materialOutward,
                onViewAll: () => _tabController.animateTo(2),
                children: recentOutwards.take(5).map((o) => ListTile(
                      dense: true,
                      onTap: () => _showMaterialOutwardDetailDialog(o),
                      title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text('${_dateFormat.format(o.outwardDate)} • ${o.totalItems} items • ${o.status}'),
                      trailing: Text(_currency.format(o.totalValue),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: o.isCancelled ? _red : _navy,
                            decoration: o.isCancelled ? TextDecoration.lineThrough : null,
                          )),
                    )).toList(),
              );
              final paySection = _recentBox(
                title: s.payments,
                onViewAll: () => _tabController.animateTo(3),
                children: paymentEntries.take(5).map((p) {
                  final bankName = _bankNameForLedgerEntry(p);
                  return ListTile(
                    dense: true,
                    onTap: () => _showPaymentDetailDialog(p),
                    title: Text('${p.typeLabel} (${p.referenceNumber})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: Text(
                      '${_dateFormat.format(p.transactionDate)} • ${p.paymentMode}'
                      '${bankName != null ? ' • $bankName' : ''} • ${p.status}',
                    ),
                    trailing: Text(_currency.format(p.creditAmount),
                        style: TextStyle(fontWeight: FontWeight.bold, color: p.isCancelled ? _red : _green)),
                  );
                }).toList(),
              );
              if (twoCol) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: matSection),
                    const SizedBox(width: 16),
                    Expanded(child: paySection),
                  ],
                );
              }
              return Column(children: [matSection, const SizedBox(height: 16), paySection]);
            },
          ),
          const SizedBox(height: 16),
          _recentBox(
            title: s.notifications,
            onViewAll: () => _tabController.animateTo(7),
            children: _notifications.take(4).map((n) => ListTile(
                  dense: true,
                  onTap: () => _showNotificationDetailDialog(n),
                  leading: Icon(
                    n.isRead ? Icons.notifications_none : Icons.notifications_active,
                    color: n.isRead ? Colors.grey : _amber,
                  ),
                  title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
                  subtitle: Text(n.message),
                  trailing: Text(_dateFormat.format(n.createdAt.toLocal()), style: const TextStyle(fontSize: 11)),
                )).toList(),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color, {String? subtitle, VoidCallback? onTap}) {
    final card = Container(
      width: 225,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                const SizedBox(height: 2),
                Text(value, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: color)),
                if (subtitle != null) Text(subtitle, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
              ],
            ),
          ),
          if (onTap != null) const Icon(Icons.open_in_new, size: 14, color: Color(0xFF94A3B8)),
        ],
      ),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: card),
    );
  }

  Widget _recentBox({
    required String title,
    required VoidCallback onViewAll,
    required List<Widget> children,
    Widget? headerExtra,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
                TextButton(onPressed: onViewAll, child: const Text('View All')),
              ],
            ),
            if (headerExtra != null) headerExtra,
            const Divider(height: 12),
            if (children.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Text('No records yet.', style: TextStyle(color: Colors.grey))),
              )
            else
              ...children,
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 2: MY SITES (FLAT LIST WITH CASH vs BANK LOAN CLARITY — NO SITE DETAILS SCREEN)
  // ===========================================================================
  Widget _buildSimpleMySitesTab() {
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
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search Site ID, Customer Name, Consumer No, Bank, Address...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  filled: true,
                  fillColor: Colors.white,
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text('All (${_assignments.length})'),
                    selected: _siteTypeFilter == 'All',
                    onSelected: (_) => setState(() => _siteTypeFilter = 'All'),
                  ),
                  ChoiceChip(
                    label: Text('Cash ($cashCount)'),
                    selected: _siteTypeFilter == 'Cash',
                    onSelected: (_) => setState(() => _siteTypeFilter = 'Cash'),
                  ),
                  ChoiceChip(
                    label: Text('Bank Loan ($loanCount)'),
                    selected: _siteTypeFilter == 'Loan',
                    onSelected: (_) => setState(() => _siteTypeFilter = 'Loan'),
                  ),
                  ChoiceChip(
                    label: Text('No Material ($unissuedCount)'),
                    selected: _siteTypeFilter == 'Unissued',
                    onSelected: (_) => setState(() => _siteTypeFilter = 'Unissued'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No assigned sites found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final s = filtered[i];
                    final isLoan = s.isBankLoan;
                    final typeColor = isLoan ? _navy : _green;
                    final hasMat = SubVendorFinancialEngine.hasSiteMaterialIssued(
                      s,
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
                        onTap: () => _showWebSiteDetailsDialog(s),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      s.customerName ?? 'Customer Site',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy),
                                    ),
                                  ),
                                  if (!hasMat) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade50,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.amber.shade300),
                                      ),
                                      child: Text(
                                        'No Material',
                                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, color: Colors.amber.shade900),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: typeColor.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: typeColor.withValues(alpha: 0.3)),
                                    ),
                                    child: Text(
                                      _siteTypeBadgeLabel(s),
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: typeColor),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: _green.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${s.siteCapacityKw} kW',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _green),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 16,
                                runSpacing: 4,
                                children: [
                                  Text('Site ID: ${s.id.length > 8 ? s.id.substring(0, 8).toUpperCase() : s.id}',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                  Text('Consumer No: ${s.consumerNo ?? 'N/A'}',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                  Text('Payment Type: ${s.paymentType}',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                  Text('Assigned: ${_dateFormat.format(s.assignedDate)}',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                ],
                              ),
                              if (isLoan) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Bank: ${s.loanBankName?.trim().isNotEmpty == true ? s.loanBankName : 'Bank Loan'} • Status: ${s.loanStatus}'
                                  '${s.loanSanctionedAmount > 0 ? ' • Sanctioned: ${_currency.format(s.loanSanctionedAmount)} • Credited: ${_currency.format(s.totalLoanCredited)}' : ''}',
                                  style: const TextStyle(fontSize: 12, color: _navy, fontWeight: FontWeight.w500),
                                ),
                              ],
                              if (s.effectiveSiteAmount > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${s.refQuotationNo != null && s.refQuotationNo!.trim().isNotEmpty ? 'Quote ${s.refQuotationNo} • ' : ''}Site Amt: ${_currency.format(s.effectiveSiteAmount)} • Received: ${_currency.format(s.effectiveReceivedAmount)} • Balance: ${_currency.format(s.effectiveCustomerOutstanding)}',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                                ),
                                Text(
                                  'Taxable (70:30): ${_currency.format(s.gstBreakdown.totalTaxableValue)} • GST: ${_currency.format(s.gstBreakdown.totalGstIncluded)}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                              if (s.customerAddress != null && s.customerAddress!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text('Address: ${s.customerAddress}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                              ],
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Icon(Icons.description_outlined, size: 14, color: _navy),
                                  const SizedBox(width: 5),
                                  Text(
                                    isLoan
                                        ? 'Click to view Details, Quotation & Margin Receipt'
                                        : 'Click to view Details & Customer Quotation',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _navy),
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
        ),
      ],
    );
  }

  void _showWebSiteDetailsDialog(VendorSiteAssignment site) {
    final isLoan = site.isBankLoan;
    final siteQuote = SubVendorCustomerReceivablesSummary.findOrSynthesizeQuotationForSite(
      site: site,
      quotations: _quotations,
    );
    final siteMarginItem = SubVendorCustomerReceivablesSummary.findOrSynthesizeMarginReceiptForSite(
      site: site,
      marginReceipts: _marginReceipts,
      receivables: _customerReceivables,
    );

    showDialog<void>(
      context: context,
      builder: (ctx) {
        bool busy = false;
        return StatefulBuilder(
          builder: (dCtx, setDlgState) {
            Future<void> previewPdf(String title, Future<Uint8List> Function() buildBytes, String fileName, VoidCallback onPrint, VoidCallback onDownload) async {
              if (busy) return;
              setDlgState(() => busy = true);
              try {
                final bytes = await buildBytes();
                if (!dCtx.mounted) return;
                await showDialog(
                  context: dCtx,
                  builder: (pCtx) => Dialog(
                    child: SizedBox(
                      width: 820,
                      height: 680,
                      child: Column(
                        children: [
                          AppBar(
                            backgroundColor: _navy,
                            foregroundColor: Colors.white,
                            title: Text(title),
                            automaticallyImplyLeading: false,
                            actions: [
                              IconButton(icon: const Icon(Icons.print), onPressed: onPrint),
                              IconButton(icon: const Icon(Icons.download), onPressed: onDownload),
                              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(pCtx)),
                            ],
                          ),
                          Expanded(
                            child: PdfPreview(
                              build: (_) async => bytes,
                              canChangeOrientation: false,
                              canChangePageFormat: false,
                              canDebug: false,
                              pdfFileName: fileName,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              } finally {
                if (dCtx.mounted) setDlgState(() => busy = false);
              }
            }

            Widget kv(String k, String v, {Color? vc, bool bold = false}) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(k, style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B))),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          v,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                            color: vc ?? const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                );

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              titlePadding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
              title: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          site.customerName ?? 'Assigned Site Details',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: _navy),
                        ),
                        Text(
                          'Consumer: ${site.consumerNo ?? 'N/A'} • ${_siteTypeBadgeLabel(site)}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              content: SizedBox(
                width: 540,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (busy) const LinearProgressIndicator(minHeight: 2),
                      kv('Payment Type', site.paymentType, bold: true, vc: isLoan ? _navy : _green),
                      kv('Capacity', '${site.siteCapacityKw} kW'),
                      if (site.customerAddress != null && site.customerAddress!.isNotEmpty)
                        kv('Address', site.customerAddress!),
                      kv('Assigned Date', _dateFormat.format(site.assignedDate)),
                      if (site.effectiveSiteAmount > 0) ...[
                        const Divider(),
                        kv('Total Site Quotation', _currency.format(site.effectiveSiteAmount), bold: true),
                        kv('Customer Received', _currency.format(site.effectiveReceivedAmount), vc: _green),
                        kv('Balance Receivable', _currency.format(site.effectiveCustomerOutstanding),
                            vc: site.effectiveCustomerOutstanding > 0.01 ? _amber : _green, bold: true),
                      ],
                      if (siteQuote != null) ...[
                        const Divider(),
                        Text('Customer Quotation (${siteQuote.quotationNo})',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                        const SizedBox(height: 4),
                        kv('Date / Capacity', '${_dateFormat.format(siteQuote.quotationDate)} • ${siteQuote.systemCapacity}'),
                        kv('Total Quotation', _currency.format(siteQuote.grandTotal), bold: true, vc: _green),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.visibility, size: 15),
                              label: const Text('View'),
                              onPressed: busy
                                  ? null
                                  : () => previewPdf(
                                        'Quotation • ${siteQuote.quotationNo}',
                                        () => BankLoanQuotationService.generateQuotationPdfBytes(siteQuote),
                                        siteQuote.pdfFileName,
                                        () => BankLoanQuotationService.printQuotationPdf(siteQuote),
                                        () => BankLoanQuotationService.downloadQuotationPdf(dCtx, siteQuote),
                                      ),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.download, size: 15),
                              label: const Text('Download'),
                              onPressed: busy ? null : () => BankLoanQuotationService.downloadQuotationPdf(dCtx, siteQuote),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.print, size: 15),
                              label: const Text('Print'),
                              onPressed: busy ? null : () => BankLoanQuotationService.printQuotationPdf(siteQuote),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                              icon: const Icon(Icons.share, size: 15),
                              label: const Text('WhatsApp'),
                              onPressed: busy ? null : () => BankLoanQuotationService.shareViaWhatsApp(siteQuote),
                            ),
                          ],
                        ),
                      ],
                      if (siteMarginItem != null) ...[
                        const Divider(),
                        Text('Margin Money Receipt (${siteMarginItem.receipt.receiptNo})',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: _green)),
                        const SizedBox(height: 4),
                        kv('Total Margin', _currency.format(siteMarginItem.totalMarginAmount), bold: true, vc: _navy),
                        kv('Margin Received', _currency.format(siteMarginItem.amountReceived), vc: _green),
                        kv('Margin Pending', _currency.format(siteMarginItem.pendingAmount),
                            bold: true, vc: siteMarginItem.pendingAmount > 0.01 ? _red : _green),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.visibility, size: 15),
                              label: const Text('View'),
                              onPressed: busy
                                  ? null
                                  : () => previewPdf(
                                        'Margin Receipt • ${siteMarginItem.receipt.receiptNo}',
                                        () => MarginMoneyReceiptService.generateReceiptPdfBytes(siteMarginItem.receipt),
                                        siteMarginItem.receipt.pdfFileName,
                                        () => MarginMoneyReceiptService.printReceipt(siteMarginItem.receipt),
                                        () => MarginMoneyReceiptService.downloadPdf(siteMarginItem.receipt),
                                      ),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.download, size: 15),
                              label: const Text('Download'),
                              onPressed: busy ? null : () => MarginMoneyReceiptService.downloadPdf(siteMarginItem.receipt),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.print, size: 15),
                              label: const Text('Print'),
                              onPressed: busy ? null : () => MarginMoneyReceiptService.printReceipt(siteMarginItem.receipt),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                              icon: const Icon(Icons.share, size: 15),
                              label: const Text('WhatsApp'),
                              onPressed: busy ? null : () => MarginMoneyReceiptService.shareViaWhatsApp(receipt: siteMarginItem.receipt),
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
        );
      },
    );
  }

  // ===========================================================================
  // TAB 3: MATERIAL OUTWARD / SITE ISSUES (ISSUE SITE + GST + SUMMARIES + PDF/EXCEL)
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
      if (!SubVendorFinancialEngine.isWithinDateRange(o.outwardDate, fromDate: _filterFromDate, toDate: _filterToDate)) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final matchHdr = o.outwardNumber.toLowerCase().contains(q) ||
            (o.customerName?.toLowerCase().contains(q) ?? false) ||
            (o.consumerNo?.toLowerCase().contains(q) ?? false) ||
            (o.remarks?.toLowerCase().contains(q) ?? false);
        final matchItem = o.items.any((it) => it.materialName.toLowerCase().contains(q));
        if (!matchHdr && !matchItem) return false;
      }
      return true;
    }).toList();

    final filteredSiteIssues = _siteMaterials.where((m) {
      if (!m.isActive || m.isReceiptAck) return false;
      if (_materialSiteFilter == 'Unassigned') {
        if (m.assignmentId.isNotEmpty) return false;
      } else if (_materialSiteFilter != 'All') {
        if (m.assignmentId != _materialSiteFilter) return false;
      }
      if (!SubVendorFinancialEngine.isWithinDateRange(m.transactionDate, fromDate: _filterFromDate, toDate: _filterToDate)) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final blob = '${m.itemName} ${m.customerName ?? ''} ${m.consumerNo ?? ''} ${m.challanNumber ?? ''} ${m.remarks ?? ''}'.toLowerCase();
        if (!blob.contains(q)) return false;
      }
      return true;
    }).toList();

    final siteLinkedOutwards = filtered
        .where((o) =>
            (o.assignmentId != null && o.assignmentId!.isNotEmpty) ||
            (o.customerName != null && o.customerName!.trim().isNotEmpty))
        .toList();
    final totalSiteIssuesCount = filteredSiteIssues.length + siteLinkedOutwards.length;

    final materialSummary = SubVendorMaterialOutwardService.generateMaterialWiseSummary(filtered);
    final monthlySummary = SubVendorFinancialEngine.buildOutwardPeriodSummary(filtered, grouping: 'MONTHLY');
    final validSites = <String>{'All', 'Unassigned', ..._assignments.map((a) => a.id)};
    final activeSiteFilter = validSites.contains(_materialSiteFilter) ? _materialSiteFilter : 'All';

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          color: Colors.white,
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: [
                  const ButtonSegment(value: 'history', label: Text('Date-wise')),
                  ButtonSegment(value: 'site_issues', label: Text('Site Issues ($totalSiteIssuesCount)')),
                  const ButtonSegment(value: 'material_wise', label: Text('Material Summary')),
                  const ButtonSegment(value: 'monthly', label: Text('Monthly Summary')),
                ],
                selected: {_materialViewMode},
                onSelectionChanged: (v) => setState(() => _materialViewMode = v.first),
              ),
              SizedBox(
                width: 240,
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
              SizedBox(
                width: 220,
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search material / site / voucher...',
                    prefixIcon: Icon(Icons.search, size: 16),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              DropdownButton<String>(
                value: _materialStatusFilter,
                items: const [
                  DropdownMenuItem(value: 'All', child: Text('All Status')),
                  DropdownMenuItem(value: 'Active', child: Text('Active')),
                  DropdownMenuItem(value: 'Cancelled', child: Text('Cancelled')),
                ],
                onChanged: (v) => setState(() => _materialStatusFilter = v ?? 'All'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf, size: 16),
                label: Text(s.downloadPdf),
                onPressed: () async {
                  if (_vendor == null) return;
                  final bytes = await SubVendorMaterialOutwardPdfService.generateDateWiseReportPdfBytes(filtered);
                  await Printing.layoutPdf(onLayout: (_) => bytes, name: 'Material_Outwards_${_vendor!.vendorCode}.pdf');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view, size: 16),
                label: Text(s.downloadExcel),
                onPressed: () async {
                  if (_vendor == null) return;
                  final stmt = SubVendorFinancialEngine.calculateMonthlyStatement(
                    year: _selectedYear,
                    month: _selectedMonth,
                    vendorId: _vendor!.id,
                    outwards: _activeOutwards,
                    ledgerEntries: _ledgerEntries,
                  );
                  final bytes = SubVendorStatementBuilder.buildMonthlyStatementExcel(
                    vendor: _vendor!,
                    statement: stmt,
                  );
                  await saveFileUniversal(bytes: bytes, fileName: 'Materials_${_vendor!.vendorCode}.xlsx');
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(s.gstDisclaimer, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontStyle: FontStyle.italic)),
          ),
        ),
        Expanded(
          child: _materialViewMode == 'material_wise'
              ? ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: materialSummary.length,
                  itemBuilder: (ctx, i) {
                    final m = materialSummary[i];
                    return Card(
                      child: ListTile(
                        onTap: () => _showMaterialSummaryBreakdownDialog(
                          m['material_name'].toString(),
                          m['unit'].toString(),
                          filtered,
                        ),
                        title: Text(m['material_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Qty: ${m['total_quantity']} ${m['unit']} | Taxable: ${_currency.format(m['total_taxable'])} | GST: ${_currency.format(m['total_gst'])}'),
                        trailing: Text(_currency.format(m['total_value']), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                      ),
                    );
                  },
                )
              : _materialViewMode == 'monthly'
                  ? ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: monthlySummary.length,
                      itemBuilder: (ctx, i) {
                        final p = monthlySummary[i];
                        return Card(
                          child: ListTile(
                            onTap: () => _showMonthlySummaryBreakdownDialog(p, filtered),
                            title: Text(p.periodLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${p.entryCount} outwards • Qty: ${p.totalQuantity} • Taxable: ${_currency.format(p.subtotal)} • GST: ${_currency.format(p.totalGst)}'),
                            trailing: Text(_currency.format(p.grandTotal), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                          ),
                        );
                      },
                    )
                  : _materialViewMode == 'site_issues'
                      ? (totalSiteIssuesCount == 0
                          ? const Center(child: Text('No site material issue entries found.'))
                          : ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                if (filteredSiteIssues.isNotEmpty) ...[
                                  Text(
                                    'Direct Site Material Issues (${filteredSiteIssues.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy),
                                  ),
                                  const SizedBox(height: 8),
                                  ...filteredSiteIssues.map(_buildAdminSiteIssueCard),
                                ],
                                if (siteLinkedOutwards.isNotEmpty) ...[
                                  if (filteredSiteIssues.isNotEmpty) const SizedBox(height: 14),
                                  Text(
                                    'Site Material Outwards (${siteLinkedOutwards.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy),
                                  ),
                                  const SizedBox(height: 8),
                                  ...siteLinkedOutwards.map((o) => Card(
                                        margin: const EdgeInsets.only(bottom: 8),
                                        child: ListTile(
                                          onTap: () => _showMaterialOutwardDetailDialog(o),
                                          leading: CircleAvatar(
                                            backgroundColor: _navy.withValues(alpha: 0.1),
                                            child: const Icon(Icons.location_on_outlined, color: _navy, size: 18),
                                          ),
                                          title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}',
                                              style: const TextStyle(fontWeight: FontWeight.bold)),
                                          subtitle: Text('${_dateFormat.format(o.outwardDate)} • ${o.totalItems} items • ${o.status}'),
                                          trailing: Text(_currency.format(o.totalValue),
                                              style: TextStyle(fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _navy)),
                                        ),
                                      )),
                                ],
                              ],
                            ))
                      : (filtered.isEmpty && filteredSiteIssues.isEmpty)
                          ? const Center(child: Text('No material outward entries found.'))
                          : ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                ...filtered.map((o) {
                                  final siteObj = _assignmentForId(o.assignmentId, o.customerId);
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      side: BorderSide(color: o.isCancelled ? _red.withValues(alpha: 0.4) : const Color(0xFFE2E8F0)),
                                    ),
                                    child: ExpansionTile(
                                      title: Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(o.outwardNumber, style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: o.isCancelled ? _red.withValues(alpha: 0.1) : _green.withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(o.status, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _green)),
                                          ),
                                          Text(o.isInterState ? 'IGST' : 'CGST+SGST', style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7))),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: siteObj != null ? const Color(0xFFEFF6FF) : const Color(0xFFF1F5F9),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              'Issue Site: ${_outwardSiteLabel(o)}${siteObj != null ? ' • ${_siteTypeBadgeLabel(siteObj)}' : ''}',
                                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: siteObj != null ? _navy : const Color(0xFF475569)),
                                            ),
                                          ),
                                        ],
                                      ),
                                      subtitle: Text(
                                        '${_dateFormat.format(o.outwardDate)} • Taxable: ${_currency.format(o.subtotal)} • GST: ${_currency.format(o.totalGst)} • Final: ${_currency.format(o.totalValue)}'
                                        '${o.isCancelled && o.cancellationReason != null ? '\nCancelled Reason: ${o.cancellationReason}' : ''}',
                                      ),
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              ...o.items.map((item) => Padding(
                                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                                    child: Row(
                                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                      children: [
                                                        Expanded(
                                                          child: Text(
                                                            '${item.materialName} (${item.quantity} ${item.unit} @ ${_currency.format(item.unitRate)}) • ${item.taxCategory} ${item.gstMode}',
                                                            style: const TextStyle(fontSize: 12),
                                                          ),
                                                        ),
                                                        Text(
                                                          'Basic: ${_currency.format(item.baseAmount)} | ${o.isInterState ? 'IGST: ${_currency.format(item.igstAmount)}' : 'CGST: ${_currency.format(item.cgstAmount)} + SGST: ${_currency.format(item.sgstAmount)}'} = ${_currency.format(item.totalPrice)}',
                                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                                        ),
                                                      ],
                                                    ),
                                                  )),
                                              if (o.remarks != null && o.remarks!.isNotEmpty) ...[
                                                const Divider(),
                                                Text('Remarks: ${o.remarks}', style: const TextStyle(fontSize: 12)),
                                              ],
                                              const SizedBox(height: 6),
                                              Align(
                                                alignment: Alignment.centerRight,
                                                child: TextButton.icon(
                                                  icon: const Icon(Icons.visibility_outlined, size: 16),
                                                  label: const Text('Full Voucher Details'),
                                                  onPressed: () => _showMaterialOutwardDetailDialog(o),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                                if (filteredSiteIssues.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    'Direct Site Material Issues (${filteredSiteIssues.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy),
                                  ),
                                  const SizedBox(height: 8),
                                  ...filteredSiteIssues.map(_buildAdminSiteIssueCard),
                                ],
                              ],
                            ),
        ),
      ],
    );
  }

  Widget _buildAdminSiteIssueCard(VendorMaterialTransaction m) {
    final siteObj = _assignmentForId(m.assignmentId, m.customerId);
    final siteLabel = m.customerName?.trim().isNotEmpty == true
        ? '${m.customerName}${m.consumerNo != null && m.consumerNo!.isNotEmpty ? ' (${m.consumerNo})' : ''}'
        : (siteObj != null ? '${siteObj.customerName ?? 'Site'} (${siteObj.consumerNo ?? '—'})' : m.assignmentId);
    final color = m.isReturn ? _green : _amber;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _showSiteMaterialDetailDialog(m),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(m.isReturn ? Icons.keyboard_return : Icons.local_shipping_outlined, color: color, size: 18),
        ),
        title: Text('${m.itemName} (${m.transactionType})', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          'Issue Site: $siteLabel${siteObj != null ? ' • ${_siteTypeBadgeLabel(siteObj)}' : ''}\n'
          '${_dateFormat.format(m.transactionDate)} • ${m.quantity} ${m.unit} @ ${_currency.format(m.unitRate)} • GST ${m.gstRate.toStringAsFixed(0)}%',
        ),
        trailing: Text(_currency.format(m.totalAmount), style: TextStyle(fontWeight: FontWeight.bold, color: color)),
      ),
    );
  }

  // ===========================================================================
  // TAB 4: PAYMENT RECEIVED HISTORY (MATERIAL PAYMENT vs ADVANCE REFUND)
  // ===========================================================================
  Widget _buildPaymentsTab() {
    final paymentRows = _ledgerEntries
        .where((e) =>
            e.isActive &&
            (e.transactionType == 'MATERIAL_PAYMENT' ||
                e.transactionType == 'ADVANCE_REFUND' ||
                e.transactionType == 'ADVANCE_GIVEN'))
        .toList()
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));

    final b = _balances;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          color: Colors.white,
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _kpiCard('Material Payment Received', _currency.format(b.totalMaterialPaymentsReceived), Icons.check_circle, _green),
              _kpiCard('Advance / Deposit Refund', _currency.format(b.totalAdvanceRefundReceived), Icons.replay, const Color(0xFF0284C7)),
              _kpiCard('Advance Given', _currency.format(b.totalAdvanceGiven), Icons.account_balance_wallet, _amber),
            ],
          ),
        ),
        Expanded(
          child: paymentRows.isEmpty
              ? const Center(child: Text('No payment entries recorded yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: paymentRows.length,
                  itemBuilder: (ctx, i) {
                    final p = paymentRows[i];
                    final isMaterialPay = p.transactionType == 'MATERIAL_PAYMENT';
                    final isRefund = p.transactionType == 'ADVANCE_REFUND';
                    final amt = p.creditAmount > 0 ? p.creditAmount : p.debitAmount;
                    final bankName = _bankNameForLedgerEntry(p);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => _showPaymentDetailDialog(p),
                        leading: CircleAvatar(
                          backgroundColor: isMaterialPay
                              ? _green.withValues(alpha: 0.12)
                              : (isRefund ? Colors.blue.withValues(alpha: 0.12) : _amber.withValues(alpha: 0.12)),
                          child: Icon(
                            isMaterialPay ? Icons.arrow_downward : (isRefund ? Icons.replay : Icons.arrow_upward),
                            color: isMaterialPay ? _green : (isRefund ? Colors.blue : _amber),
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(child: Text('${p.typeLabel} • Ref/UTR: ${p.referenceNumber}', style: const TextStyle(fontWeight: FontWeight.bold))),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: p.isCancelled ? _red.withValues(alpha: 0.1) : _green.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(p.status, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: p.isCancelled ? _red : _green)),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ID: ${p.id.length > 8 ? p.id.substring(0, 8) : p.id} • Date: ${_dateFormat.format(p.transactionDate)} • Mode: ${p.paymentMode}'
                              '${bankName != null ? ' • Bank: $bankName' : ''}',
                            ),
                            if (p.remarks != null && p.remarks!.isNotEmpty) Text('Remarks: ${p.remarks}'),
                            if (p.isCancelled && p.cancellationReason != null)
                              Text('Cancel Reason: ${p.cancellationReason}', style: const TextStyle(color: _red)),
                            if (p.attachmentUrl != null && p.attachmentUrl!.isNotEmpty)
                              InkWell(
                                onTap: () async {
                                  final url = await SubVendorPortalService.getSignedAttachmentUrl(p.attachmentUrl!);
                                  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                                },
                                child: Text(
                                  '📎 Receipt: ${p.attachmentName ?? 'Download Attachment'}',
                                  style: const TextStyle(color: _navy, decoration: TextDecoration.underline),
                                ),
                              ),
                          ],
                        ),
                        trailing: Text(
                          _currency.format(amt),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: p.isCancelled ? _red : _navy,
                            decoration: p.isCancelled ? TextDecoration.lineThrough : null,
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
  // TAB 5: READ-ONLY CUSTOMER PAYMENTS FOR ASSIGNED SITES
  // ===========================================================================
  bool _isValidCustomerPayment(VendorCustomerPayment p) {
    return p.isApproved;
  }

  Widget _buildCustomerPaymentsTab() {
    final s = _s;
    final filtered = _customerPayments.where((p) {
      if (_custPaySiteFilter != 'All' && p.assignmentId != _custPaySiteFilter) return false;
      final st = p.status.trim().toLowerCase();
      if (_custPayStatusFilter == 'Approved' && !p.isApproved) return false;
      if (_custPayStatusFilter == 'Pending' && st != 'pending') return false;
      if (_custPayStatusFilter == 'Cancelled' && st != 'cancelled' && st != 'rejected' && st != 'void') return false;
      if (!SubVendorFinancialEngine.isWithinDateRange(
        p.paymentDate,
        fromDate: _filterFromDate,
        toDate: _filterToDate,
      )) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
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
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _kpiCard('Overall Customer Receipts', _currency.format(overallTotal), Icons.account_balance_wallet, _navy)),
                  const SizedBox(width: 12),
                  Expanded(child: _kpiCard('Filtered / Site Total', _currency.format(selectedTotal), Icons.filter_alt_outlined, _green)),
                ],
              ),
              const SizedBox(height: 8),
              Text(s.customerPaymentsReadOnlyNote, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      decoration: const InputDecoration(hintText: 'Search customer, site, receipt, UTR...', prefixIcon: Icon(Icons.search, size: 18), isDense: true, border: OutlineInputBorder()),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  DropdownButton<String>(
                    value: _custPaySiteFilter,
                    items: [
                      const DropdownMenuItem(value: 'All', child: Text('All Assigned Sites')),
                      ..._assignments.map((a) => DropdownMenuItem(value: a.id, child: Text('${a.customerName} (${a.consumerNo ?? ''})'))),
                    ],
                    onChanged: (v) => setState(() => _custPaySiteFilter = v ?? 'All'),
                  ),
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
                  OutlinedButton.icon(
                    onPressed: () async {
                      final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)));
                      if (r != null) setState(() { _filterFromDate = r.start; _filterToDate = r.end; });
                    },
                    icon: const Icon(Icons.date_range, size: 16),
                    label: Text(_filterFromDate == null ? 'Date Range' : '${_dateFormat.format(_filterFromDate!)} - ${_dateFormat.format(_filterToDate!)}'),
                  ),
                  if (_filterFromDate != null || _custPaySiteFilter != 'All' || _custPayStatusFilter != 'All')
                    TextButton(
                      onPressed: () => setState(() { _filterFromDate = null; _filterToDate = null; _custPaySiteFilter = 'All'; _custPayStatusFilter = 'All'; }),
                      child: const Text('Clear'),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No customer payments found for your assigned sites.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final p = filtered[i];
                    final isValid = _isValidCustomerPayment(p);
                    final receiptId = p.id.startsWith('cpt_') ? p.id.substring(4) : p.id;
                    final siteObj = _assignmentForId(p.assignmentId, p.customerId);
                    final isLoanPay = p.isLoan || (siteObj?.isBankLoan ?? false);
                    final typeColor = isLoanPay ? _navy : _green;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        onTap: () => _showCustomerPaymentDetailDialog(p),
                        leading: CircleAvatar(
                          backgroundColor: (isValid ? typeColor : _red).withValues(alpha: 0.12),
                          child: Icon(
                            isValid ? (p.isLoan ? Icons.account_balance : Icons.receipt_long) : Icons.cancel_outlined,
                            color: isValid ? typeColor : _red,
                            size: 20,
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${p.customerName ?? siteObj?.customerName ?? 'Customer'} • Consumer: ${p.consumerNo ?? siteObj?.consumerNo ?? '—'}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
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
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: typeColor),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Receipt/Txn ID: $receiptId • Date: ${_dateFormat.format(p.paymentDate)}'
                              '${p.bankName != null && p.bankName!.isNotEmpty ? ' • Bank: ${p.bankName}' : ''}',
                            ),
                            Text('Mode: ${p.paymentMode} • UTR/Ref: ${p.referenceNumber ?? '—'} • Status: ${p.status}'),
                            if (p.remarks != null && p.remarks!.trim().isNotEmpty)
                              Text('Remarks: ${p.remarks}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                          ],
                        ),
                        trailing: Text(
                          _currency.format(p.amount),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: isValid ? _green : _red,
                            decoration: isValid ? null : TextDecoration.lineThrough,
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
  // TAB 6: COMPLETE ACCOUNT LEDGER (SEPARATED A / B / C SECTIONS + AUDIT)
  // ===========================================================================
  Widget _buildLedgerTab() {
    final s = _s;
    final b = _balances;
    final filteredEntries = _ledgerEntries.reversed.where((e) {
      if (_ledgerModeFilter == 'BANK_ONLY') {
        final m = e.paymentMode.toLowerCase();
        return m.contains('bank') || m.contains('neft') || m.contains('rtgs') || m.contains('upi') || m.contains('cheque');
      }
      if (_ledgerModeFilter != 'All') {
        return e.paymentMode.toLowerCase() == _ledgerModeFilter.toLowerCase();
      }
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (ctx, c) {
              final cols = c.maxWidth >= 900 ? 3 : 1;
              final cardA = _accountSectionCard(
                title: s.materialAccount,
                accent: _navy,
                rows: {
                  s.openingMaterialReceivable: _currency.format(b.openingMaterialReceivable),
                  s.materialOutward: _currency.format(b.totalMaterialOutward),
                  s.totalGst: _currency.format(_totalGst),
                  s.totalPaymentReceived: _currency.format(b.totalMaterialPaymentsReceived),
                  s.closingMaterialReceivable: _currency.format(b.closingMaterialReceivable),
                },
              );
              final cardB = _accountSectionCard(
                title: s.advanceAccount,
                accent: _amber,
                rows: {
                  s.openingAdvanceBalance: _currency.format(b.openingAdvanceBalance),
                  s.advanceGiven: _currency.format(b.totalAdvanceGiven),
                  s.advanceRefundReceived: _currency.format(b.totalAdvanceRefundReceived),
                  s.closingAdvanceBalance: _currency.format(b.closingAdvanceBalance),
                },
              );
              final cardC = _accountSectionCard(
                title: s.netOutstanding,
                accent: b.isPayable ? _green : _red,
                rows: {
                  b.isPayable ? s.payableLabel : s.receivableLabel: _currency.format(b.netBalance.abs()),
                  'Formula': 'Credits (${_currency.format(b.totalCredit)}) - Debits (${_currency.format(b.totalDebit)})',
                  'Separation Policy': 'Material Receivable & Advance Balance tracked separately',
                },
              );
              if (cols == 3) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cardA),
                    const SizedBox(width: 12),
                    Expanded(child: cardB),
                    const SizedBox(width: 12),
                    Expanded(child: cardC),
                  ],
                );
              }
              return Column(children: [cardA, const SizedBox(height: 12), cardB, const SizedBox(height: 12), cardC]);
            },
          ),
          const SizedBox(height: 16),
          _buildBankMasterLedgerCard(),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Chronological Passbook Transactions (${filteredEntries.length})',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
              if (_ledgerModeFilter != 'All')
                TextButton(
                  onPressed: () => setState(() => _ledgerModeFilter = 'All'),
                  child: const Text('Show All Modes'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ...filteredEntries.map((e) {
            final bankName = _bankNameForLedgerEntry(e);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => _showLedgerEntryDetailDialog(e),
                title: Text('${e.particulars} (${e.referenceNumber})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  'Ref ID: ${e.id.length > 8 ? e.id.substring(0, 8) : e.id} • ${_dateFormat.format(e.transactionDate)} • ${e.category} • ${e.paymentMode}'
                  '${bankName != null ? ' • Bank: $bankName' : ''} • ${e.status}'
                  '${e.isCancelled && e.cancellationReason != null ? '\nCancelled: ${e.cancellationReason}' : ''}',
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      e.creditAmount > 0 ? '+ ${_currency.format(e.creditAmount)} Cr' : '- ${_currency.format(e.debitAmount)} Dr',
                      style: TextStyle(fontWeight: FontWeight.bold, color: e.isCancelled ? _red : (e.creditAmount > 0 ? _green : _amber)),
                    ),
                    Text(
                      'Bal: ${_currency.format(e.runningBalance.abs())} ${e.runningBalance >= 0 ? 'Cr' : 'Dr'}',
                      style: const TextStyle(fontSize: 11, color: _navy, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            );
          }),
          if (_audits.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text('Transaction Audit History', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
            const SizedBox(height: 8),
            ..._audits.take(20).map((a) => Card(
                  child: ListTile(
                    dense: true,
                    onTap: () => _showAuditDetailDialog(a),
                    leading: Chip(label: Text(a.action, style: const TextStyle(fontSize: 10))),
                    title: Text('${a.entityType} • ${a.referenceNumber ?? a.entityId}'),
                    subtitle: Text('${a.reason ?? 'Recorded'} • ${DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal())}'),
                  ),
                )),
          ],
        ],
      ),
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
    final companyBanks = SettingsService.bankAccounts.where((cb) => cb.isActive).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: _navy.withValues(alpha: 0.35))),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.account_balance, size: 18, color: _navy),
                SizedBox(width: 8),
                Text('Bank Master Ledger & Mode Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
              ],
            ),
            const Divider(),
            if ((v?.bankName?.trim().isNotEmpty ?? false) || (v?.accountNumber?.trim().isNotEmpty ?? false))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Vendor Bank: ${v?.bankName ?? 'Registered'} • A/C: ${v?.accountNumber ?? '—'} • IFSC: ${v?.ifscCode ?? '—'}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ...companyBanks.take(3).map((cb) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'Company Bank: ${cb.bankName}${cb.isDefault ? ' (Primary)' : ''} • A/C: ${cb.maskedAccountNo} • IFSC: ${cb.ifscCode}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                  ),
                )),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('All Entries'),
                  selected: _ledgerModeFilter == 'All',
                  onSelected: (_) => setState(() => _ledgerModeFilter = 'All'),
                ),
                ChoiceChip(
                  label: const Text('Bank / UPI / Cheque'),
                  selected: _ledgerModeFilter == 'BANK_ONLY',
                  onSelected: (_) => setState(() => _ledgerModeFilter = 'BANK_ONLY'),
                ),
                ...modeStatsPaise.keys.map((mode) => ChoiceChip(
                      label: Text('$mode (${modeStatsPaise[mode]!['cnt']})'),
                      selected: _ledgerModeFilter == mode,
                      onSelected: (_) => setState(() => _ledgerModeFilter = mode),
                    )),
              ],
            ),
            const SizedBox(height: 10),
            if (modeStatsPaise.isEmpty)
              const Text('No cleared bank/mode entries yet.', style: TextStyle(fontSize: 12, color: Colors.grey))
            else
              ...modeStatsPaise.entries.map((entry) {
                final cr = SubVendorFinancialEngine.fromPaise(entry.value['cr'] ?? 0);
                final dr = SubVendorFinancialEngine.fromPaise(entry.value['dr'] ?? 0);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${entry.key} (${entry.value['cnt']} txns)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      Text('Cr: ${_currency.format(cr)}  |  Dr: ${_currency.format(dr)}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: _navy)),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  void _openSitesTabWithFilter(String filter) {
    setState(() => _siteTypeFilter = filter);
    _tabController.animateTo(1);
  }

  String _siteTypeBadgeLabel(VendorSiteAssignment site) {
    final pt = site.paymentType.toLowerCase();
    if (pt.contains('part') || (site.isBankLoan && site.totalCashReceived > 0)) return 'Part Cash + Loan';
    return site.isBankLoan ? 'Bank Loan' : 'Cash';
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
    if (payout?.bankName != null && payout!.bankName!.trim().isNotEmpty) return payout.bankName!.trim();
    final mode = e.paymentMode.toLowerCase();
    if ((mode.contains('bank') || mode.contains('neft') || mode.contains('rtgs')) &&
        _vendor?.bankName != null &&
        _vendor!.bankName!.trim().isNotEmpty) {
      return _vendor!.bankName!.trim();
    }
    return null;
  }

  void _showDetailDialogShell({
    required String title,
    String? subtitle,
    required List<Widget> rows,
    List<Widget> actions = const [],
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _navy)),
            if (subtitle != null && subtitle.isNotEmpty)
              Text(subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows)),
        ),
        actions: [...actions, TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close'))],
      ),
    );
  }

  Widget _kv(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: Text(label, style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)))),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(value, textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color ?? const Color(0xFF0F172A))),
          ),
        ],
      ),
    );
  }

  void _showDashboardSiteDialog(VendorSiteAssignment site) {
    _showDetailDialogShell(
      title: site.customerName ?? 'Assigned Site Overview',
      subtitle: 'Consumer: ${site.consumerNo ?? 'N/A'} • ${_siteTypeBadgeLabel(site)}',
      rows: [
        _kv('Payment Type', site.paymentType, color: site.isBankLoan ? _navy : _green),
        _kv('Capacity', '${site.siteCapacityKw} kW'),
        if (site.customerAddress != null && site.customerAddress!.isNotEmpty) _kv('Address', site.customerAddress!),
        if (site.isBankLoan) ...[
          _kv('Loan Bank', site.loanBankName ?? 'Bank Loan'),
          _kv('Loan Status', site.loanStatus),
          _kv('Loan Sanctioned', _currency.format(site.loanSanctionedAmount)),
          _kv('Loan Credited', _currency.format(site.totalLoanCredited), color: _navy),
        ],
        if (site.effectiveSiteAmount > 0) ...[
          if (site.refQuotationNo != null && site.refQuotationNo!.trim().isNotEmpty)
            _kv('Quotation Ref', site.refQuotationNo!),
          _kv('Quotation Total', _currency.format(site.effectiveSiteAmount)),
          _kv('Taxable (70:30)', _currency.format(site.gstBreakdown.totalTaxableValue)),
          _kv('Statutory GST', _currency.format(site.gstBreakdown.totalGstIncluded)),
          _kv('Received', _currency.format(site.effectiveReceivedAmount), color: _green),
          _kv('Balance Pending', _currency.format(site.effectiveCustomerOutstanding)),
        ],
      ],
      actions: [
        OutlinedButton(
          onPressed: () {
            Navigator.of(context).pop();
            _openSitesTabWithFilter('All');
          },
          child: const Text('Open My Sites'),
        ),
        OutlinedButton(
          onPressed: () {
            Navigator.of(context).pop();
            setState(() => _materialSiteFilter = site.id);
            _tabController.animateTo(2);
          },
          child: const Text('Site Materials'),
        ),
      ],
    );
  }

  void _showMaterialOutwardDetailDialog(SubVendorMaterialOutward o) {
    _showDetailDialogShell(
      title: 'Outward Voucher: ${o.outwardNumber}',
      subtitle: '${_dateFormat.format(o.outwardDate)} • ${o.status}',
      rows: [
        _kv('Issue Site', _outwardSiteLabel(o), color: _navy),
        _kv('Supply / GST', '${o.isInterState ? 'IGST' : 'CGST+SGST'} (${o.gstMode})'),
        _kv('Taxable Value', _currency.format(o.subtotal)),
        _kv('Total GST', _currency.format(o.totalGst)),
        _kv('Final Material Amount', _currency.format(o.totalValue), color: _navy),
        if (o.remarks != null && o.remarks!.isNotEmpty) _kv('Remarks', o.remarks!),
        const Divider(),
        ...o.items.map((it) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(it.materialName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
              subtitle: Text('${it.quantity} ${it.unit} @ ${_currency.format(it.unitRate)} • GST ${_currency.format(it.gstAmount)}'),
              trailing: Text(_currency.format(it.totalPrice), style: const TextStyle(fontWeight: FontWeight.bold)),
            )),
      ],
    );
  }

  void _showMaterialSummaryBreakdownDialog(String name, String unit, List<SubVendorMaterialOutward> filtered) {
    final matches = filtered.where((o) => o.isActive && o.items.any((it) => it.materialName == name && it.unit == unit)).toList();
    _showDetailDialogShell(
      title: '$name ($unit)',
      subtitle: '${matches.length} outward voucher(s)',
      rows: matches
          .map((o) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}'),
                subtitle: Text(_dateFormat.format(o.outwardDate)),
                trailing: Text(_currency.format(o.totalValue)),
              ))
          .toList(),
    );
  }

  void _showMonthlySummaryBreakdownDialog(PeriodReconciliationSummary p, List<SubVendorMaterialOutward> filtered) {
    final matches = filtered
        .where((o) =>
            o.isActive &&
            DateFormat('MMM yyyy').format(SubVendorFinancialEngine.normalizeDate(o.outwardDate)) ==
                p.periodLabel)
        .toList();
    _showDetailDialogShell(
      title: '${p.periodLabel} Summary',
      subtitle: '${p.entryCount} outwards • ${_currency.format(p.grandTotal)}',
      rows: matches
          .map((o) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${o.outwardNumber} • ${_outwardSiteLabel(o)}'),
                subtitle: Text(_dateFormat.format(o.outwardDate)),
                trailing: Text(_currency.format(o.totalValue)),
              ))
          .toList(),
    );
  }

  void _showSiteMaterialDetailDialog(VendorMaterialTransaction m) {
    final siteObj = _assignmentForId(m.assignmentId, m.customerId);
    _showDetailDialogShell(
      title: m.itemName,
      subtitle: '${m.transactionType} • ${_dateFormat.format(m.transactionDate)}',
      rows: [
        _kv('Issue Site', m.customerName ?? siteObj?.customerName ?? m.assignmentId, color: _navy),
        _kv('Quantity & Rate', '${m.quantity} ${m.unit} @ ${_currency.format(m.unitRate)}'),
        _kv('Taxable', _currency.format(m.taxableAmount)),
        _kv('GST (${m.gstRate.toStringAsFixed(0)}%)', _currency.format(m.gstAmount)),
        _kv('Total Amount', _currency.format(m.totalAmount), color: _navy),
        if (m.challanNumber != null && m.challanNumber!.isNotEmpty) _kv('Challan No', m.challanNumber!),
        if (m.remarks != null && m.remarks!.isNotEmpty) _kv('Remarks', m.remarks!),
      ],
    );
  }

  void _showPaymentDetailDialog(SubVendorAccountLedgerEntry p) {
    final amt = p.creditAmount > 0 ? p.creditAmount : p.debitAmount;
    final bankName = _bankNameForLedgerEntry(p);
    _showDetailDialogShell(
      title: p.typeLabel,
      subtitle: 'Ref/UTR: ${p.referenceNumber} • ${p.status}',
      rows: [
        _kv('Amount', _currency.format(amt), color: p.isCancelled ? _red : _green),
        _kv('Date', _dateFormat.format(p.transactionDate)),
        _kv('Payment Mode', p.paymentMode),
        if (bankName != null) _kv('Bank Name', bankName, color: _navy),
        _kv('Running Balance', '${_currency.format(p.runningBalance.abs())} ${p.runningBalance >= 0 ? 'Cr' : 'Dr'}'),
        if (p.remarks != null && p.remarks!.isNotEmpty) _kv('Remarks', p.remarks!),
      ],
    );
  }

  void _showCustomerPaymentDetailDialog(VendorCustomerPayment p) {
    final siteObj = _assignmentForId(p.assignmentId, p.customerId);
    _showDetailDialogShell(
      title: p.customerName ?? siteObj?.customerName ?? 'Customer Payment',
      subtitle: 'Consumer: ${p.consumerNo ?? siteObj?.consumerNo ?? '—'}',
      rows: [
        _kv('Amount', _currency.format(p.amount), color: _green),
        _kv('Payment Type / Stage', '${p.paymentType} • ${p.paymentStage}'),
        _kv('Mode / UTR', '${p.paymentMode} • ${p.referenceNumber ?? '—'}'),
        if (p.bankName != null && p.bankName!.isNotEmpty) _kv('Bank Name', p.bankName!, color: _navy),
        if (p.loanApplicationId != null && p.loanApplicationId!.isNotEmpty) _kv('Loan App ID', p.loanApplicationId!),
        _kv('Date / Status', '${_dateFormat.format(p.paymentDate)} • ${p.status}'),
        if (p.remarks != null && p.remarks!.isNotEmpty) _kv('Remarks', p.remarks!),
      ],
    );
  }

  void _showLedgerEntryDetailDialog(SubVendorAccountLedgerEntry e) {
    final bankName = _bankNameForLedgerEntry(e);
    _showDetailDialogShell(
      title: e.particulars,
      subtitle: '${e.typeLabel} • ${e.referenceNumber}',
      rows: [
        _kv(
          e.creditAmount > 0 ? 'Credit (+ Cr)' : 'Debit (- Dr)',
          _currency.format(e.creditAmount > 0 ? e.creditAmount : e.debitAmount),
          color: e.isCancelled ? _red : (e.creditAmount > 0 ? _green : _amber),
        ),
        _kv('Running Balance', '${_currency.format(e.runningBalance.abs())} ${e.runningBalance >= 0 ? 'Cr' : 'Dr'}'),
        _kv('Date / Mode', '${_dateFormat.format(e.transactionDate)} • ${e.paymentMode}'),
        if (bankName != null) _kv('Bank Name', bankName, color: _navy),
        _kv('Category / Status', '${e.category} • ${e.status}'),
        if (e.remarks != null && e.remarks!.isNotEmpty) _kv('Remarks', e.remarks!),
      ],
    );
  }

  void _showAuditDetailDialog(SubVendorTransactionAudit a) {
    _showDetailDialogShell(
      title: '${a.action} • ${a.entityType}',
      subtitle: DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal()),
      rows: [
        _kv('Reference No', a.referenceNumber ?? '—'),
        _kv('Entity ID', a.entityId),
        if (a.performedByName != null && a.performedByName!.isNotEmpty) _kv('Updated By', a.performedByName!),
        if (a.reason != null && a.reason!.isNotEmpty) _kv('Reason', a.reason!),
      ],
    );
  }

  Future<void> _showNotificationDetailDialog(SubVendorNotification n) async {
    if (!n.isRead) {
      await SubVendorPortalService.markNotificationRead(n.id);
      await _loadDashboardData(silent: true);
    }
    if (!mounted) return;
    _showDetailDialogShell(
      title: n.title,
      subtitle: DateFormat('dd-MM-yyyy hh:mm a').format(n.createdAt.toLocal()),
      rows: [Text(n.message, style: const TextStyle(fontSize: 13))],
    );
  }

  Widget _accountSectionCard({
    required String title,
    required Color accent,
    required Map<String, String> rows,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: accent.withValues(alpha: 0.35))),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: accent)),
            const Divider(),
            ...rows.entries.map((entry) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(entry.key, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 3,
                        child: Text(
                          entry.value,
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: accent),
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
  // TAB 6: MONTHLY ACCOUNT STATEMENT (MONTH PICKER + PDF & EXCEL DOWNLOAD)
  // ===========================================================================
  Widget _buildMonthlyStatementTab() {
    final s = _s;
    final stmt = SubVendorFinancialEngine.calculateMonthlyStatement(
      year: _selectedYear,
      month: _selectedMonth,
      vendorId: _vendor?.id,
      outwards: _outwards,
      ledgerEntries: _ledgerEntries,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<int>(
                value: _selectedMonth,
                items: List.generate(12, (i) {
                  final m = i + 1;
                  return DropdownMenuItem(value: m, child: Text(DateFormat('MMMM').format(DateTime(2026, m, 1))));
                }),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedMonth = v);
                },
              ),
              DropdownButton<int>(
                value: _selectedYear,
                items: List.generate(5, (i) => DateTime.now().year - 2 + i)
                    .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedYear = v);
                },
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                icon: const Icon(Icons.picture_as_pdf, size: 16),
                label: Text(s.downloadPdf),
                onPressed: () async {
                  if (_vendor == null) return;
                  final pdfTheme = await SolarQuotationFontHelper.loadPdfTheme();
                  final bytes = await SubVendorStatementBuilder.buildMonthlyStatementPdf(
                    vendor: _vendor!,
                    statement: stmt,
                    pdfTheme: pdfTheme,
                  );
                  await Printing.layoutPdf(onLayout: (_) => bytes, name: 'Statement_${_vendor!.vendorCode}_${_selectedYear}_$_selectedMonth.pdf');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view, size: 16),
                label: Text(s.downloadExcel),
                onPressed: () async {
                  if (_vendor == null) return;
                  final bytes = SubVendorStatementBuilder.buildMonthlyStatementExcel(
                    vendor: _vendor!,
                    statement: stmt,
                  );
                  await saveFileUniversal(bytes: bytes, fileName: 'Statement_${_vendor!.vendorCode}_${_selectedYear}_$_selectedMonth.xlsx');
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          _accountSectionCard(
            title: '${s.monthlyStatement} — ${stmt.monthLabel}',
            accent: _navy,
            rows: {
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
          const SizedBox(height: 14),
          _buildWebGstInputOutputCard(s, _financialSummary),
          const SizedBox(height: 14),
          _buildWebPerKwChargesCard(s, _financialSummary, showAllRows: true),
        ],
      ),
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
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${s.notifications} (${items.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy)),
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
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  itemBuilder: (ctx, i) {
                    final n = items[i];
                    return Card(
                      color: n.isRead ? Colors.white : const Color(0xFFEFF6FF),
                      child: ListTile(
                        leading: Icon(n.isRead ? Icons.notifications_none : Icons.notifications_active, color: n.isRead ? Colors.grey : _navy),
                        title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
                        subtitle: Text('${n.message}\n${AppNotificationModules.label(n.moduleName)} • ${DateFormat('dd-MM-yyyy hh:mm a').format(n.createdAt.toLocal())}'),
                        isThreeLine: true,
                        onTap: () async {
                          if (!n.isRead) {
                            await AppNotificationService.markRead(n);
                            await _loadDashboardData(silent: true);
                          }
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 8: DISPUTES / QUERIES & MY PROFILE
  // ===========================================================================
  Widget _buildQueriesAndProfileTab() {
    final v = _vendor;
    final s = _s;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (ctx, c) {
          final wide = c.maxWidth >= 900;
          final queriesWidget = Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(s.queries, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                        icon: const Icon(Icons.add_comment, size: 16),
                        label: Text(s.raiseQuery),
                        onPressed: _showRaiseQueryDialog,
                      ),
                    ],
                  ),
                  const Divider(),
                  if (_queries.isEmpty)
                    const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('No disputes or queries raised.')))
                  else
                    ..._queries.map((q) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ExpansionTile(
                            title: Text('${q.queryNumber} • ${q.subject}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text('${q.category} • ${q.status}${q.referenceNumber != null ? ' • Ref: ${q.referenceNumber}' : ''}'),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(q.description),
                                    if (q.adminResponse != null && q.adminResponse!.isNotEmpty) ...[
                                      const Divider(),
                                      Text('Admin Response: ${q.adminResponse}',
                                          style: const TextStyle(fontWeight: FontWeight.bold, color: _green)),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )),
                ],
              ),
            ),
          );

          final profileWidget = Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.myProfile, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
                  const Divider(),
                  _profileRow('Sub Vendor Name', v?.name ?? '-'),
                  _profileRow('Username / Code', v?.vendorCode ?? '-'),
                  _profileRow('Mobile Number', v?.mobile ?? '-'),
                  _profileRow('Email', v?.email ?? '-'),
                  _profileRow('Address', v?.address ?? '-'),
                  _profileRow(s.accountStatus, v?.status ?? 'Active'),
                  _profileRow(
                    s.lastLogin,
                    v?.lastLoginAt != null
                        ? DateFormat('dd-MM-yyyy hh:mm a').format(v!.lastLoginAt!.toLocal())
                        : 'Current Session',
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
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
          );

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: queriesWidget),
                const SizedBox(width: 16),
                Expanded(child: profileWidget),
              ],
            );
          }
          return Column(children: [profileWidget, const SizedBox(height: 16), queriesWidget]);
        },
      ),
    );
  }

  Widget _profileRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 140, child: Text(label, style: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5))),
          Expanded(child: Text(val, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
        ],
      ),
    );
  }

  Future<void> _showRaiseQueryDialog() async {
    String category = 'MATERIAL';
    final subjectCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(_s.raiseQuery),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'SITE', child: Text('Site Assignment')),
                    DropdownMenuItem(value: 'MATERIAL', child: Text('Material Outward')),
                    DropdownMenuItem(value: 'GST', child: Text('GST Calculation')),
                    DropdownMenuItem(value: 'PAYMENT', child: Text('Payment Entry')),
                    DropdownMenuItem(value: 'LEDGER', child: Text('Ledger Balance')),
                    DropdownMenuItem(value: 'OTHER', child: Text('Other / Contact Admin')),
                  ],
                  onChanged: (v) => setDlgState(() => category = v ?? 'MATERIAL'),
                ),
                const SizedBox(height: 10),
                TextField(controller: refCtrl, decoration: const InputDecoration(labelText: 'Reference No (Optional)', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: subjectCtrl, decoration: const InputDecoration(labelText: 'Subject *', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Description *', border: OutlineInputBorder())),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                if (subjectCtrl.text.trim().isEmpty || descCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx);
                try {
                  await SubVendorPortalService.submitQuery(
                    category: category,
                    subject: subjectCtrl.text.trim(),
                    description: descCtrl.text.trim(),
                    referenceNumber: refCtrl.text.trim().isNotEmpty ? refCtrl.text.trim() : null,
                  );
                  await _loadDashboardData(silent: true);
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e'), backgroundColor: _red));
                  }
                }
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChangePasswordDialog() async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_s.changePassword),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'New Password (min 6 chars)', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: confirmCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm Password', border: OutlineInputBorder())),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final p = passCtrl.text;
              if (p.length < 6 || p != confirmCtrl.text) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Passwords must match and be at least 6 characters.'), backgroundColor: _red));
                return;
              }
              Navigator.pop(ctx);
              try {
                await SupabaseService.client.auth.updateUser(UserAttributes(password: p));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password updated successfully!'), backgroundColor: _green));
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Password change failed: $e'), backgroundColor: _red));
                }
              }
            },
            child: const Text('Update Password'),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingBalanceHeroBanner(
    SubVendorStrings s,
    SubVendorSeparatedBalances b,
    VendorFinancialSummary f,
  ) {
    final isPayable = f.netSettlementPayable >= 0;
    final hasExcess = f.excessInputGstCredit > 0.01;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _showWebBalanceBreakdownDialog(f, b),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isPayable
                ? const [Color(0xFF065F46), Color(0xFF047857)]
                : const [Color(0xFF991B1B), Color(0xFFDC2626)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(isPayable ? Icons.account_balance_wallet : Icons.warning_amber_rounded, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${s.pendingBalanceSummary} — ${isPayable ? s.netPayableToVendor : s.recoverableFromVendor}: ${_currency.format(f.netSettlementPayable.abs())}',
                    style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.bold),
                  ),
                ),
                const Text('Full Breakdown ›', style: TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                _webHeroBadge('Material Due', b.materialReceivableBalance > 0.01 ? _currency.format(b.materialReceivableBalance) : 'Settled'),
                _webHeroBadge('Advance Balance', _currency.format(b.advanceBalance.abs())),
                _webHeroBadge('Customer Due', _currency.format(f.totalCustomerOutstanding)),
                _webHeroBadge('Output GST Total', _currency.format(f.totalOutputGst)),
                _webHeroBadge('Input GST Total', _currency.format(f.totalCombinedInputGst)),
                _webHeroBadge(hasExcess ? 'Excess Input GST Credit' : 'Net GST Payable', _currency.format(hasExcess ? f.excessInputGstCredit : f.estimatedNetGstPayable)),
                _webHeroBadge('Per-kW Charges (${f.totalCapacityKw.toStringAsFixed(2)} kW)', _currency.format(f.totalVendorCharges)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _webHeroBadge(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text('$label: $value', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildWebGstInputOutputCard(SubVendorStrings s, VendorFinancialSummary f) {
    final hasExcess = f.excessInputGstCredit > 0.01;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showWebGstInputOutputDialog(f),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.gstInputVsOutputTitle, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
                  const Text('Site Details ›', style: TextStyle(fontSize: 11.5, color: _navy, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              _kv(s.outputGstLiability, _currency.format(f.totalOutputGst)),
              _kv('  70% @ 5% + 30% @ 18%', '${_currency.format(f.totalOutputGst5On70)} + ${_currency.format(f.totalOutputGst18On30)}'),
              _kv(s.gstInputGiven, '- ${_currency.format(f.totalCombinedInputGst)}', color: _green),
              _kv('  Site ITC + Outward GST', '${_currency.format(f.totalEligibleInputGst)} + ${_currency.format(f.totalOutwardInputGst)}'),
              const Divider(height: 12),
              _kv(
                hasExcess ? s.excessInputCredit : s.netGstToPay,
                _currency.format(hasExcess ? f.excessInputGstCredit : f.estimatedNetGstPayable),
                color: hasExcess ? _green : const Color(0xFFB45309),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWebPerKwChargesCard(SubVendorStrings s, VendorFinancialSummary f, {bool showAllRows = false}) {
    final rows = showAllRows ? f.siteDetails : f.siteDetails.take(4).toList();
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showWebPerKwChargesDialog(f),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.perKwChargesStatement, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
                  const Text('Full Statement ›', style: TextStyle(fontSize: 11.5, color: _navy, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              _kv('Total (${f.totalCapacityKw.toStringAsFixed(2)} kW × ${_currency.format(f.averageRatePerKw)}/kW)', _currency.format(f.totalVendorCharges), color: _navy),
              if (rows.isNotEmpty) const Divider(height: 12),
              ...rows.map((d) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${d.customerName} (${d.capacityKw.toStringAsFixed(2)} kW × ${_currency.format(d.ratePerKw)})',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(_currency.format(d.vendorCharges), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _navy)),
                      ],
                    ),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  void _showWebBalanceBreakdownDialog(VendorFinancialSummary f, SubVendorSeparatedBalances b) {
    final isPayable = f.netSettlementPayable >= 0;
    _showDetailDialogShell(
      title: _s.pendingBalanceSummary,
      subtitle: '${_vendor?.name ?? 'Sub-Vendor'} (${_vendor?.vendorCode ?? ''})',
      rows: [
        _kv(
          isPayable ? _s.netPayableToVendor : _s.recoverableFromVendor,
          _currency.format(f.netSettlementPayable.abs()),
          color: isPayable ? _green : _red,
        ),
        _kv('Customer Collections (+)', _currency.format(f.effectiveTotalCollection), color: _green),
        _kv('Direct Material Payments (+)', _currency.format(f.totalDirectVendorPayments), color: _green),
        _kv('Advance Refunds (+)', _currency.format(f.totalDirectAdvanceRefunds), color: _green),
        _kv('Less: Site Material Cost (-)', _currency.format(f.totalMaterialCost), color: _red),
        _kv('Less: Unallocated Outwards (-)', _currency.format(f.totalMaterialOutwardCost), color: _red),
        _kv('Less: SIYA Per-kW Charges (-)', _currency.format(f.totalVendorCharges), color: _red),
        _kv('Less: Net GST Liability (-)', _currency.format(f.totalNetGstLiability), color: _red),
        _kv('Less: Payouts & Advances (-)', _currency.format(f.combinedPaidAndAdvances), color: _red),
        _kv('Passbook Material Due', _currency.format(b.materialReceivableBalance.abs())),
        _kv('Customer Site Pending', _currency.format(f.totalCustomerOutstanding)),
      ],
    );
  }

  void _showWebGstInputOutputDialog(VendorFinancialSummary f) {
    final hasExcess = f.excessInputGstCredit > 0.01;
    _showDetailDialogShell(
      title: _s.gstInputVsOutputTitle,
      subtitle: '70% Goods @ 5% + 30% Services @ 18% minus Input GST (ITC)',
      rows: [
        _kv(_s.outputGstLiability, _currency.format(f.totalOutputGst)),
        _kv('70% Supply Goods GST (5%)', _currency.format(f.totalOutputGst5On70)),
        _kv('30% Services / BOS GST (18%)', _currency.format(f.totalOutputGst18On30)),
        _kv(_s.gstInputGiven, _currency.format(f.totalCombinedInputGst), color: _green),
        _kv('Site-Allocated Material ITC', _currency.format(f.totalEligibleInputGst)),
        _kv('Material Outward Input GST', _currency.format(f.totalOutwardInputGst)),
        _kv(
          hasExcess ? _s.excessInputCredit : _s.netGstToPay,
          _currency.format(hasExcess ? f.excessInputGstCredit : f.estimatedNetGstPayable),
          color: hasExcess ? _green : const Color(0xFFB45309),
        ),
        ...f.siteDetails.map(
          (d) => _kv(
            d.customerName,
            'Output ${_currency.format(d.outputGstLiability)} − ITC ${_currency.format(d.eligibleInputGstCredit)} = ${_currency.format(d.netGstLiability)}',
          ),
        ),
      ],
    );
  }

  void _showWebPerKwChargesDialog(VendorFinancialSummary f) {
    _showDetailDialogShell(
      title: _s.perKwChargesStatement,
      subtitle: '${f.totalAssignedSites} Sites • ${f.totalCapacityKw.toStringAsFixed(2)} kW',
      rows: [
        _kv(_s.totalPerKwCharges, _currency.format(f.totalVendorCharges), color: _navy),
        _kv('Average Rate / kW', _currency.format(f.averageRatePerKw)),
        _kv('Total Quotation', _currency.format(f.totalSiteAmount)),
        _kv('Total Customer Due', _currency.format(f.totalCustomerOutstanding)),
        ...f.siteDetails.map(
          (d) => _kv(
            '${d.customerName} (${d.consumerNo})',
            '${d.capacityKw.toStringAsFixed(2)} kW × ${_currency.format(d.ratePerKw)} = ${_currency.format(d.vendorCharges)}',
            color: _navy,
          ),
        ),
      ],
    );
  }

  Widget _buildWebIssuedMaterialCountsCard(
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
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.inventory_2_outlined, size: 20, color: _navy),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.issuedMaterialCountsTitle,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy),
                      ),
                      Text(
                        s.issuedMaterialCountsSubtitle,
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _tabController.animateTo(2),
                  icon: const Icon(Icons.open_in_new, size: 15),
                  label: Text(s.materialOutward),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: categories.map((cat) {
                final color = cat.$4;
                return Container(
                  width: 175,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    children: [
                      Icon(cat.$3, size: 20, color: color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cat.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
                            ),
                            Text(
                              SubVendorCumulativeMaterialCounts.formatQty(cat.$2),
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color),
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
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
