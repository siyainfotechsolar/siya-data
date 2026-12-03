import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import '../utils/back_navigation_helper.dart';
import '../utils/tap_guard.dart';
import 'login_screen.dart';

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
  });

  @override
  State<SubVendorMobileDashboardScreen> createState() => _SubVendorMobileDashboardScreenState();
}

class _SubVendorMobileDashboardScreenState extends State<SubVendorMobileDashboardScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  static const Color _gold = Color(0xFFF59E0B);
  static const Color _red = Color(0xFFDC2626);
  static const String _prefLangKey = 'sub_vendor_mobile_language';
  static const String _prefCachePrefix = 'sv_mobile_offline_cache_';

  SubVendor? _vendor;
  List<VendorSiteAssignment> _assignments = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<SubVendorNotification> _notifications = [];
  List<SubVendorQuery> _queries = [];
  List<SubVendorTransactionAudit> _audits = [];
  RealtimeChannel? _realtimeChannel;

  bool _isLoading = true;
  bool _isExporting = false;
  DateTime? _lastBackPressTime;
  String? _errorMessage;
  String _searchQuery = '';
  String _materialStatusFilter = 'All';
  String _materialViewMode = 'history'; // 'history', 'material_wise', 'monthly'
  String _paymentFilter = 'All'; // 'All', 'MATERIAL_PAYMENT', 'ADVANCE_REFUND', 'ADVANCE_GIVEN'
  String _custPaySiteFilter = 'All';
  String _custPayStatusFilter = 'All';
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
          widget.preloadedAudits != null);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 9, vsync: this);
    _vendor = widget.preloadedVendor;
    _loadLanguagePref();
    if (_hasPreloadedData) {
      _assignments = (widget.preloadedAssignments ?? [])
          .where((a) => a.vendorId == _vendor!.id && a.status.toLowerCase() != 'cancelled')
          .toList();
      _outwards = (widget.preloadedOutwards ?? [])
          .where((o) => o.vendorId == _vendor!.id)
          .toList();
      _customerPayments = (widget.preloadedCustomerPayments ?? [])
          .where((p) => p.vendorId == _vendor!.id)
          .toList();
      _ledgerEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        widget.preloadedLedgerEntries ?? [],
        vendorId: _vendor!.id,
        includeCancelled: true,
      );
      _notifications = widget.preloadedNotifications ?? [];
      _queries = widget.preloadedQueries ?? [];
      _audits = widget.preloadedAudits ?? [];
      _isLoading = false;
    } else {
      _loadDashboardData();
    }
  }

  @override
  void dispose() {
    _realtimeChannel?.unsubscribe();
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
    if (_realtimeChannel != null) return;
    try {
      final client = SupabaseService.client;
      final channel = client.channel('sub_vendor_mobile_$vendorId');
      void onDbChange(_) => _loadDashboardData(silent: true);

      for (final tbl in const [
        'vendor_site_assignments',
        'sub_vendor_material_outwards',
        'sub_vendor_account_ledger',
        'sub_vendor_notifications',
        'sub_vendor_queries',
        'vendor_customer_payments',
      ]) {
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: tbl,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'vendor_id',
            value: vendorId,
          ),
          callback: onDbChange,
        );
      }
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'customer_payment_transactions',
        callback: onDbChange,
      );
      channel.subscribe();
      _realtimeChannel = channel;
    } catch (_) {}
  }

  Future<void> _saveOfflineSnapshot(SubVendor vendor) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefCachePrefix${vendor.id}',
        jsonEncode({
          'vendor': vendor.toJson(),
          'assignments': _assignments.map((a) => a.toJson()).toList(),
          'outwards': _outwards.map((o) => o.toJson()).toList(),
          'ledger': _ledgerEntries.map((e) => e.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<bool> _restoreOfflineSnapshot(String vendorId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefCachePrefix$vendorId');
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _vendor = SubVendor.fromJson(Map<String, dynamic>.from(decoded['vendor'] as Map));
      _assignments = (decoded['assignments'] as List? ?? [])
          .map((e) => VendorSiteAssignment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _outwards = (decoded['outwards'] as List? ?? [])
          .map((e) => SubVendorMaterialOutward.fromJson(Map<String, dynamic>.from(e as Map)))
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
      final v = _vendor ?? await SubVendorService.fetchCurrentVendorProfile();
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

      final assignmentsRaw = await SubVendorService.fetchAssignments(vendorId: v.id);
      final assignments = assignmentsRaw
          .where((a) => a.vendorId == v.id && a.status.toLowerCase() != 'cancelled')
          .toList();
      final customerPayments = await SubVendorService.fetchCustomerPayments(
        v.id,
        assignments: assignments,
      );
      final outwardsRaw = await SubVendorService.fetchVendorMaterialOutwards(v.id);
      final ledgerRaw = await SubVendorService.fetchVendorLedgerEntries(
        v.id,
        preloadedOutwards: outwardsRaw,
      );
      final notifications = await SubVendorService.fetchNotifications(v.id);
      final queries = await SubVendorService.fetchQueries(v.id);
      final audits = await SubVendorService.fetchTransactionAudits(v.id);

      final outwards = outwardsRaw.where((o) => o.vendorId == v.id).toList();
      final ledgerEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        ledgerRaw,
        vendorId: v.id,
        includeCancelled: true,
      );

      if (mounted) {
        setState(() {
          _assignments = assignments;
          _customerPayments = customerPayments;
          _outwards = outwards;
          _ledgerEntries = ledgerEntries;
          _notifications = notifications;
          _queries = queries;
          _audits = audits;
          _isLoading = false;
        });
      }
      await _saveOfflineSnapshot(v);
    } catch (e) {
      final restored = _vendor != null && await _restoreOfflineSnapshot(_vendor!.id);
      if (mounted) {
        setState(() {
          _isLoading = false;
          if (!restored) _errorMessage = e.toString();
        });
      }
    }
  }

  SubVendorSeparatedBalances get _balances => SubVendorFinancialEngine.calculatePassbookBalances(
        _ledgerEntries,
        vendorId: _vendor?.id,
      );

  List<SubVendorMaterialOutward> get _activeOutwards => _outwards.where((o) => o.isActive).toList();
  double get _totalMaterialQty => SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalQuantity);
  double get _totalMaterialValue => SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalValue);
  double get _totalGst => SubVendorFinancialEngine.sumPaise(_activeOutwards, (o) => o.totalGst);
  double get _totalPaymentReceived =>
      SubVendorFinancialEngine.round2(_balances.totalMaterialPaymentsReceived + _balances.totalAdvanceRefundReceived);
  int get _unreadCount => _notifications.where((n) => !n.isRead).length;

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
    await _realtimeChannel?.unsubscribe();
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
      await OpenFilex.open(file.path);
    } catch (_) {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: fileName));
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
            Text(
              '${_vendor?.vendorCode ?? ''} • ${s.portalSubtitle}',
              style: const TextStyle(fontSize: 9.5, color: Color(0xFFBAE6FD)),
              overflow: TextOverflow.ellipsis,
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
              : RefreshIndicator(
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
  // TAB 1: DASHBOARD (7 KPI CARDS + RECENT OUTWARDS + RECENT PAYMENTS + ALERTS)
  // ===========================================================================
  Widget _buildDashboardTab() {
    final s = _s;
    final b = _balances;
    final payments = _ledgerEntries
        .where((e) => e.transactionType == 'MATERIAL_PAYMENT' || e.transactionType == 'ADVANCE_REFUND')
        .toList()
      ..sort((a, c) => c.transactionDate.compareTo(a.transactionDate));
    final recentOutwards = List<SubVendorMaterialOutward>.from(_outwards)
      ..sort((a, c) => c.outwardDate.compareTo(a.outwardDate));

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.75,
          children: [
            _kpiTile(s.totalAssignedSites, '${_assignments.length}', Icons.location_on, _navy),
            _kpiTile(s.totalMaterialReceived, '${_totalMaterialQty.toStringAsFixed(2)} Qty', Icons.inventory_2, _amber),
            _kpiTile(s.totalMaterialValue, _currency.format(_totalMaterialValue), Icons.receipt_long, _navy),
            _kpiTile(s.totalGst, _currency.format(_totalGst), Icons.percent, const Color(0xFF0284C7)),
            _kpiTile(s.totalPaymentReceived, _currency.format(_totalPaymentReceived), Icons.payments, _green),
            _kpiTile(
              s.materialReceivableBalance,
              _currency.format(b.materialReceivableBalance.abs()),
              Icons.account_balance_wallet,
              b.materialReceivableBalance > 0.01 ? _red : _green,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _kpiTile(
          s.advanceDepositBalance,
          _currency.format(b.advanceBalance.abs()),
          Icons.savings,
          b.advanceBalance > 0.01 ? _amber : _green,
        ),
        const SizedBox(height: 16),
        _sectionCard(
          title: s.materialOutward,
          onMore: () => _tabController.animateTo(2),
          emptyText: 'No material transactions yet.',
          items: recentOutwards.take(4).map((o) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(o.outwardNumber, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text('${_dateFormat.format(o.outwardDate)} • ${o.totalItems} items • ${o.status}'),
                trailing: Text(
                  _currency.format(o.totalValue),
                  style: TextStyle(fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _navy),
                ),
              )).toList(),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: s.payments,
          onMore: () => _tabController.animateTo(3),
          emptyText: 'No payment entries yet.',
          items: payments.take(4).map((p) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${p.typeLabel} • ${p.referenceNumber}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text('${_dateFormat.format(p.transactionDate)} • ${p.paymentMode} • ${p.status}'),
                trailing: Text(
                  _currency.format(p.creditAmount),
                  style: TextStyle(fontWeight: FontWeight.bold, color: p.isCancelled ? _red : _green),
                ),
              )).toList(),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          title: s.notifications,
          onMore: () => _tabController.animateTo(6),
          emptyText: 'No notifications yet.',
          items: _notifications.take(3).map((n) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  n.isRead ? Icons.notifications_none : Icons.notifications_active,
                  color: n.isRead ? Colors.grey : _amber,
                  size: 18,
                ),
                title: Text(n.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                subtitle: Text(n.message, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
              )).toList(),
        ),
      ],
    );
  }

  Widget _kpiTile(String label, String value, IconData icon, Color color) {
    return Container(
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
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required VoidCallback onMore,
    required String emptyText,
    required List<Widget> items,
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
  // TAB 2: MY SITES — SIMPLE ASSIGNED SITE LIST ONLY
  // (No Site Details Screen, No drill-down navigation, No installation tracking)
  // ===========================================================================
  Widget _buildSitesTab() {
    final filtered = _assignments.where((a) {
      final q = _searchQuery.trim().toLowerCase();
      return q.isEmpty ||
          (a.customerName?.toLowerCase().contains(q) ?? false) ||
          (a.consumerNo?.toLowerCase().contains(q) ?? false) ||
          (a.customerAddress?.toLowerCase().contains(q) ?? false) ||
          a.id.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search Site ID, Customer Name, Consumer No, Address...',
              prefixIcon: Icon(Icons.search, size: 18),
              isDense: true,
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No assigned sites found.'))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final site = filtered[i];
                    final shortId = site.id.length > 8 ? site.id.substring(0, 8).toUpperCase() : site.id;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    site.customerName ?? 'Customer Site',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy),
                                  ),
                                ),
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
                            const SizedBox(height: 6),
                            Text('Site ID: $shortId', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                            Text('Consumer Number: ${site.consumerNo ?? 'N/A'}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                            if (site.customerAddress != null && site.customerAddress!.isNotEmpty)
                              Text('Site Address: ${site.customerAddress}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                            Text('Assigned Date: ${_dateFormat.format(site.assignedDate)}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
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
  // TAB 3: MATERIAL OUTWARD / RECEIVED (GST BREAKUP + SUMMARIES + PDF/EXCEL)
  // ===========================================================================
  Widget _buildMaterialsTab() {
    final s = _s;
    final filtered = _outwards.where((o) {
      if (_materialStatusFilter != 'All' && o.status.toLowerCase() != _materialStatusFilter.toLowerCase()) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final hdr = o.outwardNumber.toLowerCase().contains(q) ||
            (o.customerName?.toLowerCase().contains(q) ?? false) ||
            (o.remarks?.toLowerCase().contains(q) ?? false);
        final itemMatch = o.items.any((it) => it.materialName.toLowerCase().contains(q));
        if (!hdr && !itemMatch) return false;
      }
      return true;
    }).toList();

    final Map<String, Map<String, dynamic>> matSummaryMap = {};
    for (final o in filtered.where((e) => e.isActive)) {
      for (final it in o.items) {
        final key = '${it.materialName} (${it.unit})';
        final cur = matSummaryMap.putIfAbsent(key, () => {
              'name': it.materialName,
              'unit': it.unit,
              'qtyP': 0,
              'taxP': 0,
              'gstP': 0,
              'totP': 0,
            });
        cur['qtyP'] = (cur['qtyP'] as int) + SubVendorFinancialEngine.toPaise(it.quantity);
        cur['taxP'] = (cur['taxP'] as int) + SubVendorFinancialEngine.toPaise(it.baseAmount);
        cur['gstP'] = (cur['gstP'] as int) + SubVendorFinancialEngine.toPaise(it.gstAmount);
        cur['totP'] = (cur['totP'] as int) + SubVendorFinancialEngine.toPaise(it.totalPrice);
      }
    }
    final monthlyList = SubVendorFinancialEngine.buildOutwardPeriodSummary(filtered, grouping: 'MONTHLY');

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
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search material or voucher no...',
                        prefixIcon: Icon(Icons.search, size: 16),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.picture_as_pdf, color: _navy),
                    tooltip: s.downloadPdf,
                    onPressed: _downloadCurrentMonthlyPdf,
                  ),
                  IconButton(
                    icon: const Icon(Icons.table_view, color: _green),
                    tooltip: s.downloadExcel,
                    onPressed: _downloadCurrentMonthlyExcel,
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
              ? ListView(
                  padding: const EdgeInsets.all(12),
                  children: matSummaryMap.values.map((m) => Card(
                        child: ListTile(
                          title: Text('${m['name']} (${m['unit']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            'Qty: ${SubVendorFinancialEngine.fromPaise(m['qtyP'] as int).toStringAsFixed(2)} • Basic: ${_currency.format(SubVendorFinancialEngine.fromPaise(m['taxP'] as int))} • GST: ${_currency.format(SubVendorFinancialEngine.fromPaise(m['gstP'] as int))}',
                          ),
                          trailing: Text(
                            _currency.format(SubVendorFinancialEngine.fromPaise(m['totP'] as int)),
                            style: const TextStyle(fontWeight: FontWeight.bold, color: _navy),
                          ),
                        ),
                      )).toList(),
                )
              : _materialViewMode == 'monthly'
                  ? ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: monthlyList.length,
                      itemBuilder: (ctx, i) {
                        final p = monthlyList[i];
                        return Card(
                          child: ListTile(
                            title: Text(p.periodLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${p.entryCount} entries • Taxable: ${_currency.format(p.subtotal)} • GST: ${_currency.format(p.totalGst)}'),
                            trailing: Text(_currency.format(p.grandTotal), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                          ),
                        );
                      },
                    )
                  : filtered.isEmpty
                      ? const Center(child: Text('No material outward entries found.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: filtered.length,
                          itemBuilder: (ctx, i) {
                            final o = filtered[i];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: o.isCancelled ? _red.withValues(alpha: 0.4) : const Color(0xFFE2E8F0)),
                              ),
                              child: ExpansionTile(
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(o.outwardNumber, style: const TextStyle(fontWeight: FontWeight.bold, color: _navy, fontSize: 14)),
                                    ),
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
                                subtitle: Text(
                                  'Date: ${_dateFormat.format(o.outwardDate)} | ${o.isInterState ? 'IGST' : 'CGST+SGST'} (${o.gstMode})\n'
                                  'Basic: ${_currency.format(o.subtotal)} | GST: ${_currency.format(o.totalGst)} | Final: ${_currency.format(o.totalValue)}'
                                  '${o.isCancelled && o.cancellationReason != null ? '\nCancelled: ${o.cancellationReason}' : ''}',
                                  style: const TextStyle(fontSize: 11.5),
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
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 4: PAYMENT RECEIVED HISTORY (MATERIAL PAYMENT vs ADVANCE REFUND)
  // ===========================================================================
  Widget _buildPaymentsTab() {
    final rows = _ledgerEntries
        .where((e) =>
            e.transactionType == 'MATERIAL_PAYMENT' ||
            e.transactionType == 'ADVANCE_REFUND' ||
            e.transactionType == 'ADVANCE_GIVEN')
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
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${p.typeLabel} • ${p.referenceNumber}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('ID: ${p.id.length > 8 ? p.id.substring(0, 8) : p.id} • ${_dateFormat.format(p.transactionDate)} • ${p.paymentMode} • ${p.status}'),
                            if (p.remarks != null && p.remarks!.isNotEmpty) Text('Remarks: ${p.remarks}'),
                            if (p.isCancelled && p.cancellationReason != null)
                              Text('Cancel Reason: ${p.cancellationReason}', style: const TextStyle(color: _red)),
                            if (p.attachmentUrl != null && p.attachmentUrl!.isNotEmpty)
                              InkWell(
                                onTap: () async {
                                  final url = await SubVendorService.getSignedAttachmentUrl(p.attachmentUrl!);
                                  if (url != null) {
                                    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                                  }
                                },
                                child: Text('📎 View Receipt (${p.attachmentName ?? 'Download'})',
                                    style: const TextStyle(color: _navy, decoration: TextDecoration.underline)),
                              ),
                          ],
                        ),
                        trailing: Text(
                          _currency.format(amt),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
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
  // TAB 5: CUSTOMER PAYMENTS (READ-ONLY FOR ASSIGNED SITES ONLY)
  // ===========================================================================
  bool _isValidCustomerPayment(VendorCustomerPayment p) {
    final st = p.status.trim().toLowerCase();
    return st != 'cancelled' && st != 'rejected' && st != 'void';
  }

  Widget _buildCustomerPaymentsTab() {
    final s = _s;
    final filtered = _customerPayments.where((p) {
      if (_custPaySiteFilter != 'All' && p.assignmentId != _custPaySiteFilter) return false;
      final st = p.status.trim().toLowerCase();
      if (_custPayStatusFilter == 'Approved' && st != 'approved' && st != 'verified' && st != 'valid') return false;
      if (_custPayStatusFilter == 'Pending' && st != 'pending') return false;
      if (_custPayStatusFilter == 'Cancelled' && st != 'cancelled' && st != 'rejected' && st != 'void') return false;
      if (_custPayFromDate != null) {
        final d = DateTime(p.paymentDate.year, p.paymentDate.month, p.paymentDate.day);
        if (d.isBefore(DateTime(_custPayFromDate!.year, _custPayFromDate!.month, _custPayFromDate!.day))) return false;
      }
      if (_custPayToDate != null) {
        final d = DateTime(p.paymentDate.year, p.paymentDate.month, p.paymentDate.day);
        if (d.isAfter(DateTime(_custPayToDate!.year, _custPayToDate!.month, _custPayToDate!.day))) return false;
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
                decoration: const InputDecoration(
                  hintText: 'Search customer, site, receipt, UTR...',
                  prefixIcon: Icon(Icons.search, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    DropdownButton<String>(
                      value: _custPaySiteFilter,
                      items: [
                        const DropdownMenuItem(value: 'All', child: Text('All Assigned Sites')),
                        ..._assignments.map((a) => DropdownMenuItem(value: a.id, child: Text(a.customerName ?? a.id))),
                      ],
                      onChanged: (v) => setState(() => _custPaySiteFilter = v ?? 'All'),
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
                    OutlinedButton.icon(
                      onPressed: () async {
                        final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)));
                        if (r != null) setState(() { _custPayFromDate = r.start; _custPayToDate = r.end; });
                      },
                      icon: const Icon(Icons.date_range, size: 15),
                      label: Text(_custPayFromDate == null ? 'Dates' : '${_dateFormat.format(_custPayFromDate!)} - ${_dateFormat.format(_custPayToDate!)}'),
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
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: (isValid ? _green : _red).withValues(alpha: 0.12),
                          child: Icon(isValid ? Icons.receipt_long : Icons.cancel_outlined, color: isValid ? _green : _red, size: 18),
                        ),
                        title: Text(
                          '${p.customerName ?? 'Customer'} • ${p.consumerNo ?? '—'}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Site: ${p.assignmentId.length > 8 ? p.assignmentId.substring(0, 8) : p.assignmentId} • Receipt/Txn: $receiptId • ${_dateFormat.format(p.paymentDate)}'),
                            Text('${p.paymentMode}${p.referenceNumber != null ? ' • Ref: ${p.referenceNumber}' : ''} • Status: ${p.status}'),
                            if (p.remarks != null && p.remarks!.trim().isNotEmpty) Text('Remarks: ${p.remarks}'),
                          ],
                        ),
                        trailing: Text(
                          _currency.format(p.amount),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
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
  // TAB 6: COMPLETE ACCOUNT LEDGER (A: MATERIAL, B: ADVANCE, C: NET OUTSTANDING)
  // ===========================================================================
  Widget _buildLedgerTab() {
    final s = _s;
    final b = _balances;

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
        const SizedBox(height: 14),
        Text('Chronological Ledger (${_ledgerEntries.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
        const SizedBox(height: 8),
        ..._ledgerEntries.reversed.map((e) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('${e.particulars} (${e.referenceNumber})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  'Ref ID: ${e.id.length > 8 ? e.id.substring(0, 8) : e.id} • ${_dateFormat.format(e.transactionDate)} • ${e.category} • ${e.status}'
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
            )),
        if (_audits.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Audit History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _navy)),
          const SizedBox(height: 6),
          ..._audits.take(15).map((a) => Card(
                child: ListTile(
                  dense: true,
                  title: Text('${a.action} • ${a.entityType} (${a.referenceNumber ?? a.entityId})'),
                  subtitle: Text('${a.reason ?? 'Recorded'} • ${DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal())}'),
                ),
              )),
        ],
      ],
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
  Future<void> _downloadCurrentMonthlyPdf() async {
    if (_vendor == null) return;
    final stmt = SubVendorFinancialEngine.calculateMonthlyStatement(
      year: _selectedYear,
      month: _selectedMonth,
      vendorId: _vendor!.id,
      outwards: _outwards,
      ledgerEntries: _ledgerEntries,
    );
    final bytes = await SubVendorStatementBuilder.buildMonthlyStatementPdf(
      vendor: _vendor!,
      statement: stmt,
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
                items: List.generate(5, (i) => DateTime.now().year - 2 + i)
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
      ],
    );
  }

  // ===========================================================================
  // TAB 7: NOTIFICATION CENTER
  // ===========================================================================
  Widget _buildNotificationsTab() {
    final s = _s;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${s.notifications} (${_notifications.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
              if (_unreadCount > 0 && _vendor != null)
                TextButton.icon(
                  icon: const Icon(Icons.done_all, size: 16),
                  label: Text(s.markAllRead),
                  onPressed: () async {
                    await SubVendorService.markAllNotificationsRead(_vendor!.id);
                    await _loadDashboardData(silent: true);
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: _notifications.isEmpty
              ? const Center(child: Text('No notifications yet.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _notifications.length,
                  itemBuilder: (ctx, i) {
                    final n = _notifications[i];
                    return Card(
                      color: n.isRead ? Colors.white : const Color(0xFFEFF6FF),
                      child: ListTile(
                        leading: Icon(n.isRead ? Icons.notifications_none : Icons.notifications_active,
                            color: n.isRead ? Colors.grey : _navy),
                        title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
                        subtitle: Text('${n.message}\n${DateFormat('dd-MM-yyyy hh:mm a').format(n.createdAt.toLocal())}'),
                        isThreeLine: true,
                        onTap: () async {
                          if (!n.isRead) {
                            await SubVendorService.markNotificationRead(n.id);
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
  // TAB 8: MY PROFILE & DISPUTES / QUERIES
  // ===========================================================================
  Widget _buildProfileAndQueriesTab() {
    final s = _s;
    final v = _vendor;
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
                _kv('Mobile Number', v?.mobile ?? '-'),
                _kv('Address', v?.address ?? '-'),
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
                  ..._queries.map((q) => Card(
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
                                ],
                              ),
                            ),
                          ],
                        ),
                      )),
              ],
            ),
          ),
        ),
      ],
    );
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
}
