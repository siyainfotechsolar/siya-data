import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/solar_quotation_font_helper.dart';
import '../services/sub_vendor_account_ledger_pdf_service.dart';
import '../services/sub_vendor_account_ledger_service.dart';
import '../services/sub_vendor_material_outward_pdf_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_portal_service.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import '../utils/universal_file_saver.dart';
import 'login_screen.dart';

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

  const SubVendorDashboardScreen({super.key, this.preloadedVendor});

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
  List<SubVendorMaterialOutward> _outwards = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<SubVendorNotification> _notifications = [];
  List<SubVendorQuery> _queries = [];
  List<SubVendorTransactionAudit> _audits = [];
  RealtimeChannel? _realtimeChannel;

  bool _isLoading = true;
  String? _errorMessage;
  String _searchQuery = '';
  String _materialStatusFilter = 'All'; // 'All', 'Active', 'Cancelled'
  String _materialViewMode = 'history'; // 'history', 'material_wise', 'monthly'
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
    _loadDashboardData();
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
      final channel = client.channel('sub_vendor_web_$vendorId');
      void reload(_) => _loadDashboardData(silent: true);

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
          callback: reload,
        );
      }
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'customer_payment_transactions',
        callback: reload,
      );
      channel.subscribe();
      _realtimeChannel = channel;
    } catch (_) {}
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
      ]);

      final assignments = (results[0] as List<VendorSiteAssignment>)
          .where((a) => a.vendorId == v.id && a.status.toLowerCase() != 'cancelled')
          .toList();
      final customerPayments = await SubVendorPortalService.fetchAssignedSiteCustomerPayments(
        v.id,
        assignments: assignments,
      ).catchError((_) => <VendorCustomerPayment>[]);
      final outwards = (results[1] as List<SubVendorMaterialOutward>)
          .where((o) => o.vendorId == v.id)
          .toList();
      final ledgerEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        results[2] as List<SubVendorAccountLedgerEntry>,
        vendorId: v.id,
        includeCancelled: true,
      );
      final notifications = results[3] as List<SubVendorNotification>;
      final queries = results[4] as List<SubVendorQuery>;
      final audits = results[5] as List<SubVendorTransactionAudit>;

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
  int get _unreadCount => _notifications.where((n) => !n.isRead).length;

  Future<void> _handleLogout() async {
    await _realtimeChannel?.unsubscribe();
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
    final paymentEntries = _ledgerEntries
        .where((e) => e.transactionType == 'MATERIAL_PAYMENT' || e.transactionType == 'ADVANCE_REFUND')
        .toList()
      ..sort((a, c) => c.transactionDate.compareTo(a.transactionDate));
    final recentOutwards = List<SubVendorMaterialOutward>.from(_outwards)
      ..sort((a, c) => c.outwardDate.compareTo(a.outwardDate));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _kpiCard(s.totalAssignedSites, '${_assignments.length}', Icons.location_on, _navy),
              _kpiCard(s.totalMaterialReceived, '${_totalMaterialQuantity.toStringAsFixed(2)} Qty', Icons.inventory_2, _amber),
              _kpiCard(s.totalMaterialValue, _currency.format(_totalMaterialValue), Icons.receipt_long, _navy),
              _kpiCard(s.totalGst, _currency.format(_totalGst), Icons.percent, const Color(0xFF0284C7)),
              _kpiCard(s.totalPaymentReceived, _currency.format(_totalPaymentReceived), Icons.payments, _green),
              _kpiCard(
                s.materialReceivableBalance,
                _currency.format(b.materialReceivableBalance.abs()),
                Icons.account_balance_wallet,
                b.materialReceivableBalance > 0.01 ? _red : _green,
                subtitle: b.materialReceivableBalance > 0.01 ? 'Receivable' : 'Settled',
              ),
              _kpiCard(
                s.advanceDepositBalance,
                _currency.format(b.advanceBalance.abs()),
                Icons.savings,
                b.advanceBalance > 0.01 ? _amber : _green,
              ),
            ],
          ),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (ctx, c) {
              final twoCol = c.maxWidth >= 900;
              final matSection = _recentBox(
                title: s.materialOutward,
                onViewAll: () => _tabController.animateTo(2),
                children: recentOutwards.take(5).map((o) => ListTile(
                      dense: true,
                      title: Text('${o.outwardNumber}${o.customerName != null ? ' • ${o.customerName}' : ''}',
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
                children: paymentEntries.take(5).map((p) => ListTile(
                      dense: true,
                      title: Text('${p.typeLabel} (${p.referenceNumber})',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text('${_dateFormat.format(p.transactionDate)} • ${p.paymentMode} • ${p.status}'),
                      trailing: Text(_currency.format(p.creditAmount),
                          style: TextStyle(fontWeight: FontWeight.bold, color: p.isCancelled ? _red : _green)),
                    )).toList(),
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
            onViewAll: () => _tabController.animateTo(6),
            children: _notifications.take(4).map((n) => ListTile(
                  dense: true,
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

  Widget _kpiCard(String label, String value, IconData icon, Color color, {String? subtitle}) {
    return Container(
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
        ],
      ),
    );
  }

  Widget _recentBox({
    required String title,
    required VoidCallback onViewAll,
    required List<Widget> children,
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
  // TAB 2: MY SITES (SIMPLE LIST ONLY — NO SITE DETAILS / NO INSTALLATION TRACKING)
  // ===========================================================================
  Widget _buildSimpleMySitesTab() {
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
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search Site ID, Customer Name, Consumer No, Address...',
              prefixIcon: Icon(Icons.search),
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
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final s = filtered[i];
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
                                    s.customerName ?? 'Customer Site',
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
                                Text('Assigned: ${_dateFormat.format(s.assignedDate)}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              ],
                            ),
                            if (s.customerAddress != null && s.customerAddress!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text('Address: ${s.customerAddress}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                            ],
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
      if (!SubVendorFinancialEngine.isWithinDateRange(o.outwardDate, fromDate: _filterFromDate, toDate: _filterToDate)) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final matchHdr = o.outwardNumber.toLowerCase().contains(q) ||
            (o.customerName?.toLowerCase().contains(q) ?? false) ||
            (o.remarks?.toLowerCase().contains(q) ?? false);
        final matchItem = o.items.any((it) => it.materialName.toLowerCase().contains(q));
        if (!matchHdr && !matchItem) return false;
      }
      return true;
    }).toList();

    final materialSummary = SubVendorMaterialOutwardService.generateMaterialWiseSummary(filtered);
    final monthlySummary = SubVendorFinancialEngine.buildOutwardPeriodSummary(filtered, grouping: 'MONTHLY');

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
                segments: const [
                  ButtonSegment(value: 'history', label: Text('Date-wise')),
                  ButtonSegment(value: 'material_wise', label: Text('Material Summary')),
                  ButtonSegment(value: 'monthly', label: Text('Monthly Summary')),
                ],
                selected: {_materialViewMode},
                onSelectionChanged: (v) => setState(() => _materialViewMode = v.first),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search material / voucher...',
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
                    outwards: filtered,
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
                            title: Text(p.periodLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${p.entryCount} outwards • Qty: ${p.totalQuantity} • Taxable: ${_currency.format(p.subtotal)} • GST: ${_currency.format(p.totalGst)}'),
                            trailing: Text(_currency.format(p.grandTotal), style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                          ),
                        );
                      },
                    )
                  : filtered.isEmpty
                      ? const Center(child: Text('No material outward entries found.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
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
                                    Text(o.outwardNumber, style: const TextStyle(fontWeight: FontWeight.bold, color: _navy)),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: o.isCancelled ? _red.withValues(alpha: 0.1) : _green.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(o.status, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: o.isCancelled ? _red : _green)),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(o.isInterState ? 'IGST' : 'CGST+SGST', style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7))),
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
    final paymentRows = _ledgerEntries
        .where((e) =>
            e.transactionType == 'MATERIAL_PAYMENT' ||
            e.transactionType == 'ADVANCE_REFUND' ||
            e.transactionType == 'ADVANCE_GIVEN')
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
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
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
                            Text('ID: ${p.id.length > 8 ? p.id.substring(0, 8) : p.id} • Date: ${_dateFormat.format(p.transactionDate)} • Mode: ${p.paymentMode}'),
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
      if (_filterFromDate != null) {
        final d = DateTime(p.paymentDate.year, p.paymentDate.month, p.paymentDate.day);
        if (d.isBefore(DateTime(_filterFromDate!.year, _filterFromDate!.month, _filterFromDate!.day))) return false;
      }
      if (_filterToDate != null) {
        final d = DateTime(p.paymentDate.year, p.paymentDate.month, p.paymentDate.day);
        if (d.isAfter(DateTime(_filterToDate!.year, _filterToDate!.month, _filterToDate!.day))) return false;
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
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: (isValid ? _green : _red).withValues(alpha: 0.12),
                          child: Icon(isValid ? Icons.receipt_long : Icons.cancel_outlined, color: isValid ? _green : _red, size: 20),
                        ),
                        title: Text(
                          '${p.customerName ?? 'Customer'} • Consumer: ${p.consumerNo ?? '—'}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Site ID: ${p.assignmentId.length > 8 ? p.assignmentId.substring(0, 8) : p.assignmentId} • Receipt/Txn ID: $receiptId • Date: ${_dateFormat.format(p.paymentDate)}'),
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
          const SizedBox(height: 20),
          Text('Chronological Passbook Transactions (${_ledgerEntries.length})',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
          const SizedBox(height: 10),
          ..._ledgerEntries.reversed.map((e) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${e.particulars} (${e.referenceNumber})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: Text(
                    'Ref ID: ${e.id.length > 8 ? e.id.substring(0, 8) : e.id} • ${_dateFormat.format(e.transactionDate)} • ${e.category} • ${e.paymentMode} • ${e.status}'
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
              )),
          if (_audits.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text('Transaction Audit History', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _navy)),
            const SizedBox(height: 8),
            ..._audits.take(20).map((a) => Card(
                  child: ListTile(
                    dense: true,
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
        ],
      ),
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
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${s.notifications} (${_notifications.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: _navy)),
              if (_unreadCount > 0 && _vendor != null)
                TextButton.icon(
                  icon: const Icon(Icons.done_all, size: 16),
                  label: Text(s.markAllRead),
                  onPressed: () async {
                    await SubVendorPortalService.markAllNotificationsRead(_vendor!.id);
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
                  padding: const EdgeInsets.all(16),
                  itemCount: _notifications.length,
                  itemBuilder: (ctx, i) {
                    final n = _notifications[i];
                    return Card(
                      color: n.isRead ? Colors.white : const Color(0xFFEFF6FF),
                      child: ListTile(
                        leading: Icon(n.isRead ? Icons.notifications_none : Icons.notifications_active, color: n.isRead ? Colors.grey : _navy),
                        title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
                        subtitle: Text('${n.message}\n${DateFormat('dd-MM-yyyy hh:mm a').format(n.createdAt.toLocal())}'),
                        isThreeLine: true,
                        onTap: () async {
                          if (!n.isRead) {
                            await SubVendorPortalService.markNotificationRead(n.id);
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
}
