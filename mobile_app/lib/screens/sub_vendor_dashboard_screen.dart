import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import 'login_screen.dart';

final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _dateFormat = DateFormat('dd-MM-yyyy');

/// Responsive Android/Mobile Sub-Vendor Portal
/// Exclusively displays and isolates that specific Sub-Vendor's own assigned sites,
/// dynamic material transactions, GST categories (5% vs 18%), and settlements.
class SubVendorMobileDashboardScreen extends StatefulWidget {
  final SubVendor? preloadedVendor;
  final VendorFinancialSummary? preloadedSummary;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorMaterialTransaction>? preloadedMaterials;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final List<VendorPayout>? preloadedPayouts;
  final List<VendorCustomerPayment>? preloadedCustomerPayments;
  final List<SubVendorAccountLedgerEntry>? preloadedLedgerEntries;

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
  });

  @override
  State<SubVendorMobileDashboardScreen> createState() => _SubVendorMobileDashboardScreenState();
}

class _SubVendorMobileDashboardScreenState extends State<SubVendorMobileDashboardScreen>
    with SingleTickerProviderStateMixin {
  SubVendor? _vendor;
  VendorFinancialSummary? _summary;
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _materials = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<VendorPayout> _payouts = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];

  bool _isLoading = true;
  String _searchQuery = '';
  String _statusFilter = 'All';
  String _ledgerMode = 'all'; // 'all' = Passbook Ledger, 'payments' = Customer Payments

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _vendor = widget.preloadedVendor;
    if (widget.preloadedVendor != null &&
        (widget.preloadedSummary != null ||
            widget.preloadedAssignments != null ||
            widget.preloadedMaterials != null ||
            widget.preloadedOutwards != null ||
            widget.preloadedPayouts != null ||
            widget.preloadedCustomerPayments != null ||
            widget.preloadedLedgerEntries != null)) {
      _summary = widget.preloadedSummary;
      _assignments = widget.preloadedAssignments ?? [];
      _materials = widget.preloadedMaterials ?? [];
      _outwards = widget.preloadedOutwards ?? [];
      _payouts = widget.preloadedPayouts ?? [];
      _customerPayments = widget.preloadedCustomerPayments ?? [];
      _ledgerEntries = widget.preloadedLedgerEntries ?? [];
      _isLoading = false;
    } else {
      _loadDashboardData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final v = _vendor ?? await SubVendorService.fetchCurrentVendorProfile();
      if (v == null) {
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No Sub-Vendor profile linked to this account.')),
          );
        }
        return;
      }

      _vendor = v;
      final assignments = await SubVendorService.fetchAssignments(vendorId: v.id);
      final materials = await SubVendorService.fetchVendorMaterials(v.id);
      final outwards = await SubVendorService.fetchVendorMaterialOutwards(v.id);
      final payouts = await SubVendorService.fetchVendorPayouts(v.id);
      final customerPayments = await SubVendorService.fetchCustomerPayments(
        v.id,
        assignments: assignments,
      );
      final ledgerEntries = await SubVendorService.fetchVendorLedgerEntries(v.id);
      final summary = await SubVendorService.fetchVendorSummary(v.id);

      if (mounted) {
        setState(() {
          _assignments = assignments;
          _materials = materials;
          _outwards = outwards;
          _payouts = payouts;
          _customerPayments = customerPayments;
          _ledgerEntries = ledgerEntries;
          _summary = summary;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load dashboard: $e')),
        );
      }
    }
  }

  Future<void> _handleSignOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to log out of your Sub-Vendor account?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log Out')),
        ],
      ),
    );

    if (confirm == true) {
      await SupabaseService.signOut();
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MobileLoginScreen()),
          (route) => false,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: const Color(0xFF0D2B6F), // SIYA Navy
        foregroundColor: Colors.white,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.solar_power_rounded, color: Color(0xFF10B981), size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _vendor?.name ?? 'Sub-Vendor Portal',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${_vendor?.vendorCode ?? "SIYA-VND"} • SIYA Solar Partner',
                    style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Data',
            onPressed: _loadDashboardData,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Log Out',
            onPressed: _handleSignOut,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withOpacity(0.65),
          indicatorColor: const Color(0xFF10B981),
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          tabs: const [
            Tab(text: 'Sites', icon: Icon(Icons.location_on_outlined, size: 20)),
            Tab(text: 'Materials', icon: Icon(Icons.inventory_2_outlined, size: 20)),
            Tab(text: 'Ledger', icon: Icon(Icons.menu_book_outlined, size: 20)),
            Tab(text: 'Payouts', icon: Icon(Icons.payments_outlined, size: 20)),
            Tab(text: 'Profile', icon: Icon(Icons.account_balance_outlined, size: 20)),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildSitesTab(cs),
                _buildMaterialsTab(cs),
                _buildLedgerTab(cs),
                _buildPayoutsTab(cs),
                _buildProfileTab(cs),
              ],
            ),
    );
  }

  // ============================================================================
  // TAB 1: ASSIGNED SITES
  // ============================================================================

  Widget _buildSitesTab(ColorScheme cs) {
    final filtered = _assignments.where((a) {
      final q = _searchQuery.toLowerCase();
      final cName = (a.customerName ?? '').toLowerCase();
      final cNo = (a.consumerNo ?? '').toLowerCase();
      final cCity = (a.customerVillageCity ?? '').toLowerCase();
      final matchSearch = cName.contains(q) || cNo.contains(q) || cCity.contains(q);
      final matchStatus = _statusFilter == 'All' || a.status == _statusFilter;
      return matchSearch && matchStatus;
    }).toList();

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _buildMetricsOverview(),
          const SizedBox(height: 12),

          // Search & Filter
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search customer, CA no, village...',
                    hintStyle: const TextStyle(fontSize: 12),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                  onChanged: (val) => setState(() => _searchQuery = val),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _statusFilter,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A), fontWeight: FontWeight.bold),
                    items: ['All', 'Assigned', 'In Progress', 'Completed', 'Settled']
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _statusFilter = val);
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Sites List
          if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Icon(Icons.assignment_outlined, size: 48, color: Colors.grey.shade400),
                  const SizedBox(height: 8),
                  const Text('No assigned sites found', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                ],
              ),
            )
          else
            ...filtered.map((a) {
              final detail = _summary?.siteDetails.firstWhere(
                (d) => d.assignment.id == a.id,
                orElse: () => SiteFinancialDetail.compute(
                  assignment: a,
                  materials: _getSiteMaterials(a, null),
                  payouts: _payouts.where((p) => p.assignmentId == a.id).toList(),
                ),
              ) ??
                  SiteFinancialDetail.compute(
                    assignment: a,
                    materials: _getSiteMaterials(a, null),
                    payouts: _payouts.where((p) => p.assignmentId == a.id).toList(),
                  );
              return _buildSiteCard(a, detail, cs);
            }),
        ],
      ),
    );
  }

  Widget _buildMetricsOverview() {
    final s = _summary;
    if (s == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Financial Performance Summary',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${s.totalCapacityKw.toStringAsFixed(1)} kW Total',
                  style: const TextStyle(color: Color(0xFF047857), fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _metricPill('Sites Assigned', '${s.totalAssignedSites}', const Color(0xFF0D2B6F), Icons.home_work_outlined),
              const SizedBox(width: 8),
              _metricPill('Completed', '${s.completedSites}', const Color(0xFF047857), Icons.task_alt_outlined),
              const SizedBox(width: 8),
              _metricPill('Pending', '${s.pendingSites}', const Color(0xFFD97706), Icons.pending_actions_outlined),
            ],
          ),
          const Divider(height: 20, color: Color(0xFFE2E8F0)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _metricFinancial('SIYA Charges', _currency.format(s.totalVendorCharges), const Color(0xFF0D2B6F), 'kW × ₹1,000'),
              const SizedBox(width: 4),
              _metricFinancial('Material Cost', _currency.format(s.combinedMaterialCost), const Color(0xFFDC2626), 'Site + Outward'),
              const SizedBox(width: 4),
              _metricFinancial(
                s.netSettlementPayable >= 0 ? 'Net Payable' : 'Recoverable',
                _currency.format(s.netSettlementPayable.abs()),
                s.netSettlementPayable >= 0 ? const Color(0xFF047857) : const Color(0xFFDC2626),
                s.netSettlementPayable >= 0 ? 'Payable' : 'Dr Due',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricPill(String label, String value, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color)),
            ),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
          ],
        ),
      ),
    );
  }

  Widget _metricFinancial(String label, String value, Color color, String sub) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color)),
          ),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: Color(0xFF94A3B8))),
        ],
      ),
    );
  }

  Widget _buildSiteCard(VendorSiteAssignment a, SiteFinancialDetail? detail, ColorScheme cs) {
    Color statusColor;
    switch (a.status) {
      case 'Completed':
      case 'Settled':
        statusColor = const Color(0xFF047857);
        break;
      case 'In Progress':
        statusColor = const Color(0xFFD97706);
        break;
      default:
        statusColor = const Color(0xFF0D2B6F);
    }

    final displayName = (a.customerName != null && a.customerName!.isNotEmpty) ? a.customerName! : 'Site Customer';
    final consumerNumber = (a.consumerNo != null && a.consumerNo!.isNotEmpty) ? a.consumerNo! : 'CA Pending';
    final location = (a.customerVillageCity != null && a.customerVillageCity!.isNotEmpty) ? a.customerVillageCity! : 'Site Location';

    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showSiteDetailsSheet(a, detail),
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
                      displayName,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0F172A)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      a.status,
                      style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'CA No: $consumerNumber • $location',
                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
              const Divider(height: 16, color: Color(0xFFF1F5F9)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: _infoTile('Capacity', '${a.siteCapacityKw} kW')),
                  const SizedBox(width: 4),
                  Expanded(child: _infoTile('Vendor Charges', _currency.format(a.vendorCharges))),
                  const SizedBox(width: 4),
                  Expanded(child: _infoTile('Material Cost', _currency.format(detail?.totalMaterialCost ?? 0))),
                  const SizedBox(width: 4),
                  Expanded(child: _infoTile('Settlement', _currency.format(detail?.totalVendorPayable ?? a.vendorCharges))),
                ],
              ),
              const SizedBox(height: 8),
              // Customer Payment & Loan Overview Banner (Read-Only)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: a.isBankLoan ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: a.isBankLoan ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              a.isBankLoan ? Icons.account_balance : Icons.payments_outlined,
                              size: 13,
                              color: a.isBankLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              a.paymentType,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: a.isBankLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Cust. Received: ${_currency.format(a.effectiveReceivedAmount)} / ${_currency.format(a.effectiveSiteAmount)}',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    if (a.isBankLoan) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Loan Status: ${a.loanStatus}',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF047857)),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Pending: ${_currency.format(a.loanPendingCredit)}',
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFFB45309)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (a.financialApproved) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_rounded, size: 14, color: Color(0xFF047857)),
                      SizedBox(width: 4),
                      Text('Financial Settlement Approved by SIYA Admin', style: TextStyle(color: Color(0xFF047857), fontSize: 10, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoTile(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 9, color: Color(0xFF64748B)), maxLines: 1, overflow: TextOverflow.ellipsis),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
        ),
      ],
    );
  }

  List<VendorMaterialTransaction> _getSiteMaterials(
    VendorSiteAssignment a,
    SiteFinancialDetail? detail,
  ) {
    if (detail != null && detail.materials.isNotEmpty) {
      return [...detail.materials]
        ..sort((x, y) => y.transactionDate.compareTo(x.transactionDate));
    }
    return [
      ..._materials.where((m) => m.assignmentId == a.id),
      ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
        _outwards,
        assignmentIdFilter: a.id,
      ),
    ]..sort((x, y) => y.transactionDate.compareTo(x.transactionDate));
  }

  void _showSiteDetailsSheet(VendorSiteAssignment a, SiteFinancialDetail? detail) {
    final displayName = (a.customerName != null && a.customerName!.isNotEmpty) ? a.customerName! : 'Site Customer';
    final consumerNumber = (a.consumerNo != null && a.consumerNo!.isNotEmpty) ? a.consumerNo! : 'CA Pending';
    final location = (a.customerVillageCity != null && a.customerVillageCity!.isNotEmpty) ? a.customerVillageCity! : 'Site Location';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final siteMats = _getSiteMaterials(a, detail);

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          builder: (_, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(displayName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                          Text('CA: $consumerNumber • $location', style: const TextStyle(color: Color(0xFF64748B), fontSize: 12)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D2B6F).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('${a.siteCapacityKw} kW', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F))),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Calculation Breakdown Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _breakdownRow('Installed Capacity', '${a.siteCapacityKw} kW'),
                      _breakdownRow('Agreed Rate / kW', '₹${a.ratePerKw.toStringAsFixed(0)} / kW'),
                      _breakdownRow('SIYA Vendor Charges', _currency.format(a.vendorCharges), isBold: true),
                      const Divider(height: 12),
                      _breakdownRow('Dynamic Material Cost', _currency.format(detail?.totalMaterialCost ?? 0), color: const Color(0xFFDC2626)),
                      _breakdownRow('  • 5% Category (Panels & Inverters)', _currency.format(detail?.material5Total ?? 0)),
                      _breakdownRow('  • 18% Category (Solar BOS & Electricals)', _currency.format(detail?.material18Total ?? 0)),
                      if (a.otherExpenses > 0)
                        _breakdownRow('Other Approved Expenses', _currency.format(a.otherExpenses), color: const Color(0xFF047857)),
                      const Divider(height: 14),
                      _breakdownRow('Net Settlement Amount', _currency.format(detail?.totalVendorPayable ?? a.vendorCharges), isBold: true, color: const Color(0xFF0D2B6F)),
                      _breakdownRow('Amount Paid to Vendor', _currency.format(detail?.totalPaidToVendor ?? 0), color: const Color(0xFF047857)),
                      _breakdownRow('Remaining Settlement Balance', _currency.format(detail?.outstandingVendorPayable ?? a.vendorCharges), isBold: true, color: const Color(0xFFD97706)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Customer Payment & Loan Tracking Card (Read-Only)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: a.isBankLoan ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: a.isBankLoan ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'CUSTOMER PAYMENT & LOAN STATUS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: a.isBankLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(4)),
                            child: const Text('View Only', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.black54)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _breakdownRow('Payment Category', a.paymentType),
                      _breakdownRow('Total Site Contract Amount', _currency.format(a.effectiveSiteAmount)),
                      _breakdownRow('Cash Payment Received', _currency.format(a.totalCashReceived)),
                      if (a.isBankLoan) ...[
                        _breakdownRow('Financing Bank', a.loanBankName ?? 'Not specified'),
                        if (a.loanApplicationId != null && a.loanApplicationId!.isNotEmpty)
                          _breakdownRow('Loan Application ID', a.loanApplicationId!),
                        _breakdownRow('Loan Sanctioned Amount', _currency.format(a.loanSanctionedAmount)),
                        _breakdownRow('Bank Loan Credited to SIYA', _currency.format(a.totalLoanCredited), color: const Color(0xFF047857)),
                        _breakdownRow('Pending Loan Credit', _currency.format(a.loanPendingCredit), color: const Color(0xFFD97706)),
                        _breakdownRow('Loan Credit Status', a.loanStatus, isBold: true, color: const Color(0xFF047857)),
                      ],
                      const Divider(height: 10),
                      _breakdownRow('Total Customer Collection', _currency.format(a.effectiveReceivedAmount), isBold: true, color: const Color(0xFF047857)),
                      _breakdownRow('Outstanding Due from Customer', _currency.format(a.effectiveCustomerOutstanding), isBold: true, color: const Color(0xFFDC2626)),
                      Builder(
                        builder: (_) {
                          final sitePayments = _customerPayments
                              .where((p) => p.assignmentId == a.id || (a.customerId.isNotEmpty && p.customerId == a.customerId))
                              .toList();
                          if (sitePayments.isEmpty) return const SizedBox.shrink();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Divider(height: 14),
                              const Text(
                                'CUSTOMER PAYMENT INSTALLMENTS',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                              ),
                              const SizedBox(height: 6),
                              ...sitePayments.map((cp) => _buildCustomerPaymentMiniRow(cp)),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Material Items Issued/Returned Table
                const Text('Material Tracking (Issued & Returned)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 8),
                if (siteMats.isEmpty)
                  const Text('No material transactions recorded yet for this site.', style: TextStyle(color: Colors.grey, fontSize: 12))
                else
                  ...siteMats.map((m) {
                    final isReturn = m.isReturn;
                    final isOutwardItem = m.id.startsWith('mo_item_');
                    final matchingOutward = isOutwardItem
                        ? _outwards.cast<SubVendorMaterialOutward?>().firstWhere(
                              (o) => o != null && m.id.startsWith('mo_item_${o.id}'),
                              orElse: () => null,
                            )
                        : null;
                    return InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _showMaterialDetailsSheet(
                        UnifiedSubVendorMaterialEntry(
                          id: m.id,
                          vendorId: m.vendorId,
                          vendorName: _vendor?.name ?? 'Sub-Vendor',
                          assignmentId: m.assignmentId,
                          customerId: m.customerId,
                          customerName: displayName,
                          transactionDate: m.transactionDate,
                          sourceType: isReturn
                              ? 'SITE_RETURN'
                              : (isOutwardItem ? 'MATERIAL_OUTWARD' : 'SITE_ISSUE'),
                          itemName: m.itemName,
                          itemCategory: m.itemCategory,
                          quantity: m.quantity,
                          unit: m.unit,
                          unitRate: m.unitRate,
                          gstRate: m.gstRate,
                          taxableAmount: m.taxableAmount,
                          gstAmount: m.gstAmount,
                          totalAmount: m.totalAmount,
                          referenceNo: m.challanNumber ?? m.invoiceNumber,
                          remarks: m.remarks,
                          originalSiteMaterial: isOutwardItem ? null : m,
                          originalOutward: matchingOutward,
                        ),
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isReturn
                              ? const Color(0xFFFEF2F2)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isReturn
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: isReturn ? Colors.red : Colors.blue.shade700,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          isReturn ? 'RETURN' : 'ISSUE',
                                          style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          m.itemName,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    'Qty: ${m.quantity} ${m.unit} @ ₹${m.unitRate.toStringAsFixed(0)} | GST: ${m.gstRate.toStringAsFixed(0)}%${m.challanNumber != null && m.challanNumber!.isNotEmpty ? " | Ref: ${m.challanNumber}" : ""}',
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${isReturn ? "- " : "+ "}${_currency.format(m.totalAmount)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: isReturn ? Colors.red : const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.chevron_right, size: 15, color: Color(0xFF94A3B8)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                const SizedBox(height: 16),
                // Action to advance status if not locked
                if (!a.financialApproved && a.status != 'Completed' && a.status != 'Settled') ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF047857)),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Mark Site Work as Completed'),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _updateSiteStatus(a.id, 'Completed');
                    },
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _breakdownRow(String label, String value, {bool isBold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
                color: const Color(0xFF475569),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
                color: color ?? const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _updateSiteStatus(String assignmentId, String status) async {
    try {
      await SubVendorService.updateAssignmentStatus(assignmentId: assignmentId, status: status);
      await _loadDashboardData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Site status successfully updated to $status!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Status update error: $e')),
        );
      }
    }
  }

  // ============================================================================
  // TAB 2: DYNAMIC MATERIAL TRANSACTIONS (SITE ISSUES + OUTWARD DISPATCHES)
  // ============================================================================

  Widget _buildMaterialsTab(ColorScheme cs) {
    final customerNameByAssign = {
      for (final a in _assignments) a.id: a.customerName ?? 'Site',
    };
    final unified = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: _materials,
      materialOutwards: _outwards,
      accountLedgerEntries: _ledgerEntries,
      vendorNameById: {_vendor?.id ?? '': _vendor?.name ?? 'Sub-Vendor'},
      customerNameByAssignmentId: customerNameByAssign,
      vendorIdFilter: _vendor?.id,
    );

    if (unified.entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadDashboardData,
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: const [
            Center(child: Text('No material transactions recorded yet.', style: TextStyle(color: Colors.grey))),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: unified.entries.length,
        itemBuilder: (ctx, i) {
          final e = unified.entries[i];
          final isReturn = e.isReturn;
          final isOutward = e.isOutward;
          final hasLinkedSite =
              (e.assignmentId != null && e.assignmentId!.isNotEmpty) ||
              (e.customerName != null && e.customerName!.trim().isNotEmpty);
          final isUnlinkedOutward = isOutward && !hasLinkedSite;
          final isBos = e.itemCategory == 'BOS';

          return Card(
            elevation: 1,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: isReturn
                    ? Colors.red.shade200
                    : (isUnlinkedOutward ? Colors.amber.shade200 : const Color(0xFFE2E8F0)),
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _showMaterialDetailsSheet(e),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isReturn
                                      ? Colors.red
                                      : (isUnlinkedOutward ? Colors.amber.shade800 : Colors.blue.shade800),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  isReturn ? 'RETURN' : (isUnlinkedOutward ? 'OUTWARD' : 'ISSUE'),
                                  style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  e.itemName,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isUnlinkedOutward
                                ? const Color(0xFFFFFBEB)
                                : (isBos ? const Color(0xFFFEF3C7) : const Color(0xFFE0F2FE)),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isUnlinkedOutward
                                ? 'Outward (${e.gstRate.toStringAsFixed(0)}% GST)'
                                : '${e.gstRate.toStringAsFixed(0)}% GST (${isBos ? "Solar BOS" : "Panels/Inverters"})',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: isUnlinkedOutward
                                  ? const Color(0xFFB45309)
                                  : (isBos ? const Color(0xFF92400E) : const Color(0xFF0369A1)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Transaction Date: ${_dateFormat.format(e.transactionDate)}${e.customerName != null ? " | Site: ${e.customerName}" : ""}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                    if (e.referenceNo != null && e.referenceNo!.isNotEmpty)
                      Text('Ref / Challan No: ${e.referenceNo}', style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                    const Divider(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              Text('Qty: ${e.quantity} ${e.unit} @ ₹${e.unitRate.toStringAsFixed(0)}', style: const TextStyle(fontSize: 11)),
                              Text('Taxable: ₹${e.taxableAmount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                              Text('GST: ₹${e.gstAmount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${isReturn ? "- " : "+ "}${_currency.format(e.totalAmount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: isReturn ? Colors.red : const Color(0xFF047857),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, size: 16, color: Color(0xFF94A3B8)),
                          ],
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

  void _showMaterialDetailsSheet(UnifiedSubVendorMaterialEntry e) {
    final outward = e.originalOutward;
    final site = _assignments.cast<VendorSiteAssignment?>().firstWhere(
          (a) => a?.id == e.assignmentId,
          orElse: () => null,
        );
    final isReturn = e.isReturn;
    final isOutward = e.isOutward;
    final accentColor = isReturn
        ? Colors.red
        : (isOutward ? Colors.amber.shade800 : const Color(0xFF0D2B6F));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollCtrl) {
            return ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        e.sourceLabel.toUpperCase(),
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _dateFormat.format(e.transactionDate),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  e.itemName,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                if (e.referenceNo != null && e.referenceNo!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Reference / Challan No: ${e.referenceNo}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                  ),
                ],
                const SizedBox(height: 14),

                // Financial & Quantity Breakdown Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _breakdownRow('Transaction Type', e.sourceLabel, isBold: true),
                      _breakdownRow('Category', e.itemCategory),
                      _breakdownRow(
                        'Customer Site',
                        site != null
                            ? '${site.customerName ?? e.customerName ?? 'Assigned Site'} (${site.consumerNo ?? 'CA'})'
                            : (e.customerName ?? 'Unallocated Warehouse Stock'),
                      ),
                      const Divider(height: 12),
                      _breakdownRow('Quantity', '${e.quantity} ${e.unit}'),
                      _breakdownRow('Unit Rate', _currency.format(e.unitRate)),
                      _breakdownRow('Taxable Amount', _currency.format(e.taxableAmount)),
                      _breakdownRow('GST Rate', '${e.gstRate.toStringAsFixed(0)}%'),
                      _breakdownRow('GST Amount', _currency.format(e.gstAmount)),
                      const Divider(height: 12),
                      _breakdownRow(
                        'Total Material Value',
                        '${isReturn ? "- " : ""}${_currency.format(e.totalAmount)}',
                        isBold: true,
                        color: isReturn ? Colors.red : const Color(0xFF047857),
                      ),
                      if (e.remarks != null && e.remarks!.trim().isNotEmpty) ...[
                        const Divider(height: 12),
                        _breakdownRow('Remarks', e.remarks!.trim()),
                      ],
                    ],
                  ),
                ),

                if (outward != null && outward.items.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Outward Dispatch Line Items (${outward.outwardNumber})',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  ...outward.items.map((item) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.materialName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                Text(
                                  '${item.quantity} ${item.unit} @ ₹${item.unitRate.toStringAsFixed(2)} • ${item.gstPercentage.toStringAsFixed(0)}% GST',
                                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(_currency.format(item.totalPrice), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                              Text(
                                'Base ${_currency.format(item.baseAmount)} + GST ${_currency.format(item.gstAmount)}',
                                style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Column(
                      children: [
                        _breakdownRow('Dispatch Subtotal', _currency.format(outward.subtotal)),
                        _breakdownRow('Dispatch Total GST', _currency.format(outward.totalGst)),
                        _breakdownRow('Dispatch Grand Total', _currency.format(outward.totalValue), isBold: true, color: const Color(0xFFB45309)),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCustomerPaymentMiniRow(VendorCustomerPayment cp) {
    final isLoan = cp.isLoan;
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${isLoan ? "Bank Loan" : "Cash"} • ${cp.paymentMode}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: isLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                  ),
                ),
                Text(
                  '${_dateFormat.format(cp.paymentDate)}${cp.referenceNumber != null && cp.referenceNumber!.isNotEmpty ? " | UTR: ${cp.referenceNumber}" : ""}',
                  style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          Text(
            _currency.format(cp.amount),
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF047857)),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 3: PASSBOOK LEDGER & CUSTOMER PAYMENTS
  // ============================================================================

  Widget _buildLedgerTab(ColorScheme cs) {
    final v = _vendor;
    if (v == null) return const SizedBox.shrink();

    final ledger = SubVendorLedgerBuilder.buildLedger(
      vendorId: v.id,
      vendorName: v.name,
      vendorCode: v.vendorCode,
      assignments: _assignments,
      materials: _materials,
      payouts: _payouts,
      customerPayments: _customerPayments,
      materialOutwards: _outwards,
      accountLedgerEntries: _ledgerEntries,
    );

    final siteById = {for (final a in _assignments) a.id: a};
    final activeSites = _assignments.where((a) => a.status.toLowerCase() != 'cancelled').toList();

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Passbook Ledger', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _ledgerMode == 'all',
                onSelected: (_) => setState(() => _ledgerMode = 'all'),
                selectedColor: const Color(0xFF0D2B6F),
                labelStyle: TextStyle(color: _ledgerMode == 'all' ? Colors.white : const Color(0xFF0F172A)),
              ),
              ChoiceChip(
                label: const Text('Customer Payments', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                selected: _ledgerMode == 'payments',
                onSelected: (_) => setState(() => _ledgerMode = 'payments'),
                selectedColor: const Color(0xFF047857),
                labelStyle: TextStyle(color: _ledgerMode == 'payments' ? Colors.white : const Color(0xFF0F172A)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_ledgerMode == 'payments')
            ..._buildCustomerPaymentsView(activeSites, siteById)
          else
            ..._buildPassbookLedgerView(ledger),
        ],
      ),
    );
  }

  List<Widget> _buildPassbookLedgerView(SubVendorLedgerSummary ledger) {
    final entriesNewestFirst = ledger.entries.reversed.toList();
    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF0D2B6F),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ACCOUNT PASSBOOK LEDGER', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _whiteRow('+ Total Credits (Cr / जमा)', _currency.format(ledger.totalCredit), isGreen: true),
            _whiteRow('- Total Debits (Dr / नावे)', _currency.format(ledger.totalDebit), isRed: true),
            const Divider(color: Colors.white24, height: 14),
            _whiteRow(
              ledger.isPayable ? 'Closing Balance (Cr Payable)' : 'Closing Balance (Dr Recoverable)',
              '${_currency.format(ledger.closingBalance.abs())} ${ledger.closingBalanceIndicator}',
              isBold: true,
              fontSize: 13,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text('Passbook Transactions (${entriesNewestFirst.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
      const SizedBox(height: 8),
      if (entriesNewestFirst.isEmpty)
        Container(
          padding: const EdgeInsets.all(24),
          alignment: Alignment.center,
          child: const Text('No ledger transactions recorded yet.', style: TextStyle(color: Colors.grey)),
        )
      else
        ...entriesNewestFirst.map((entry) {
          final isCr = entry.isCredit;
          final amt = isCr ? entry.credit : entry.debit;
          final accent = isCr ? const Color(0xFF047857) : const Color(0xFFDC2626);
          return Card(
            elevation: 1,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: isCr ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isCr ? 'CR (+)' : 'DR (-)',
                                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                              ),
                            ),
                            Text(entry.voucherType, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ],
                        ),
                      ),
                      Text(
                        '${isCr ? "+" : "-"}${_currency.format(amt)}',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(entry.particulars, style: const TextStyle(fontSize: 11.5, color: Color(0xFF1E293B))),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${_dateFormat.format(entry.date)}${entry.referenceNo != null && entry.referenceNo != "-" && entry.referenceNo!.isNotEmpty ? " • Ref: ${entry.referenceNo}" : ""}',
                          style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        'Bal: ${_currency.format(entry.runningBalance.abs())} ${entry.balanceIndicator}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: entry.runningBalance >= 0 ? const Color(0xFF047857) : const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
    ];
  }

  List<Widget> _buildCustomerPaymentsView(
    List<VendorSiteAssignment> activeSites,
    Map<String, VendorSiteAssignment> siteById,
  ) {
    final s = _summary;
    final totalCash = _customerPayments.isNotEmpty
        ? SubVendorFinancialEngine.sumPaise(_customerPayments.where((p) => p.isApproved && !p.isLoan), (p) => p.amount)
        : (s?.totalCashReceived ?? 0.0);
    final totalLoan = _customerPayments.isNotEmpty
        ? SubVendorFinancialEngine.sumPaise(_customerPayments.where((p) => p.isApproved && p.isLoan), (p) => p.amount)
        : (s?.totalLoanCredited ?? 0.0);
    final totalRecv = s?.effectiveTotalCollection ?? SubVendorFinancialEngine.round2(totalCash + totalLoan);

    // Combine itemized customer payments + any site-level collections lacking itemized records
    final paidByAssign = <String, double>{};
    for (final p in _customerPayments.where((e) => e.isApproved)) {
      paidByAssign[p.assignmentId] = (paidByAssign[p.assignmentId] ?? 0.0) + p.amount;
    }
    final siteSummariesOnly = activeSites.where((a) {
      final rec = paidByAssign[a.id] ?? 0.0;
      return a.effectiveReceivedAmount - rec > 1.0;
    }).toList();

    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF065F46),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('CUSTOMER PAYMENTS & BANK LOAN RECEIPTS', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _whiteRow('Total Realized Collections', _currency.format(totalRecv), isBold: true, fontSize: 13),
            _whiteRow('Cash Payments Received', _currency.format(totalCash)),
            _whiteRow('Bank Loan Credited', _currency.format(totalLoan), isGreen: true),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Customer Payment Transactions (${_customerPayments.length + siteSummariesOnly.length})',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
      ),
      const SizedBox(height: 8),
      if (_customerPayments.isEmpty && siteSummariesOnly.isEmpty)
        Container(
          padding: const EdgeInsets.all(24),
          alignment: Alignment.center,
          child: const Text('No customer payments recorded yet for your assigned sites.', style: TextStyle(color: Colors.grey)),
        )
      else ...[
        ..._customerPayments.map((cp) {
          final site = siteById[cp.assignmentId];
          final custName = cp.customerName ?? site?.customerName ?? 'Customer';
          final caNo = cp.consumerNo ?? site?.consumerNo ?? '-';
          final isLoan = cp.isLoan;
          return Card(
            elevation: 1,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isLoan ? 'BANK LOAN' : 'CASH',
                                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(custName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text('CA: $caNo • ${cp.paymentMode} • ${_dateFormat.format(cp.paymentDate)}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                        if (cp.referenceNumber != null && cp.referenceNumber!.isNotEmpty)
                          Text('UTR / Ref: ${cp.referenceNumber}', style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_currency.format(cp.amount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF047857))),
                      Text(cp.status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF047857))),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
        ...siteSummariesOnly.map((a) {
          final residual = a.effectiveReceivedAmount - (paidByAssign[a.id] ?? 0.0);
          return Card(
            elevation: 1,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.customerName ?? 'Site Customer', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        Text('CA: ${a.consumerNo ?? "-"} • ${a.paymentType}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                      ],
                    ),
                  ),
                  Text(_currency.format(residual), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF047857))),
                ],
              ),
            ),
          );
        }),
      ],
    ];
  }

  // ============================================================================
  // TAB 4: PAYOUTS & DISBURSEMENTS
  // ============================================================================

  Widget _buildPayoutsTab(ColorScheme cs) {
    final s = _summary;

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // Settlement Math Banner
          if (s != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF0D2B6F),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('SETTLEMENT CALCULATION SUMMARY', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _whiteRow('+ Customer Collections Realized', _currency.format(s.effectiveTotalCollection)),
                  if (s.totalDirectVendorPayments > 0)
                    _whiteRow('+ Direct Material Payments Paid', _currency.format(s.totalDirectVendorPayments)),
                  if (s.totalDirectAdvanceRefunds > 0)
                    _whiteRow('+ Advance / Deposit Refunds', _currency.format(s.totalDirectAdvanceRefunds)),
                  _whiteRow('- Combined Material Cost (Site + Outward)', _currency.format(s.combinedMaterialCost), isRed: true),
                  _whiteRow('- SIYA Vendor Charges (kW Basis)', _currency.format(s.totalVendorCharges), isRed: true),
                  if (s.totalOtherExpenses > 0)
                    _whiteRow('- Approved Other Expenses', _currency.format(s.totalOtherExpenses), isRed: true),
                  if (s.totalNetGstLiability > 0)
                    _whiteRow('- Net Statutory GST Liability', _currency.format(s.totalNetGstLiability), isRed: true),
                  if (s.totalApprovedGstRecovery > 0)
                    _whiteRow('- Approved GST Recovery', _currency.format(s.totalApprovedGstRecovery), isRed: true),
                  const Divider(color: Colors.white24, height: 16),
                  _whiteRow('= Net Vendor Entitlement', _currency.format(s.netVendorEntitlement), isBold: true),
                  _whiteRow('- Disbursed Payouts & Advances Given', _currency.format(s.combinedPaidAndAdvances), isBold: true, isGreen: true),
                  const Divider(color: Colors.white24, height: 16),
                  _whiteRow(
                    s.netSettlementPayable >= 0
                        ? 'NET SETTLEMENT PAYABLE'
                        : 'RECOVERABLE FROM VENDOR',
                    _currency.format(s.netSettlementPayable.abs()),
                    isBold: true,
                    fontSize: 14,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),

          const Text('Payout Disbursements & Advances History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 8),

          ..._buildPayoutAndAdvanceHistoryWidgets(),
        ],
      ),
    );
  }

  List<Widget> _buildPayoutAndAdvanceHistoryWidgets() {
    final directEntries = SubVendorFinancialEngine.filterDirectLedgerEntries(
      vendorIdFilter: _vendor?.id,
      accountLedgerEntries: _ledgerEntries,
      knownRawIds: {
        ..._payouts.map((p) => p.id),
        ..._materials.map((m) => m.id),
        ..._outwards.map((o) => o.id),
      },
      outwardVendorKeys: _outwards
          .where((o) => o.isActive && o.outwardNumber.trim().isNotEmpty)
          .map((o) => '${o.vendorId}::${o.outwardNumber.trim().toUpperCase()}')
          .toSet(),
    );

    final advanceEntries = directEntries
        .where((e) => e.transactionType.toUpperCase() == 'ADVANCE_GIVEN')
        .toList();
    final directMaterialPaymentsAndRefunds = directEntries
        .where((e) {
          final t = e.transactionType.toUpperCase();
          return t == 'MATERIAL_PAYMENT' || t == 'ADVANCE_REFUND';
        })
        .toList()
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));

    final List<({DateTime date, Widget card})> payoutAndAdvanceItems = [
      ..._payouts.map((p) => (
            date: p.payoutDate,
            card: _buildLedgerOrPayoutCard(
              title: p.paymentMode,
              date: p.payoutDate,
              subtitle: null,
              reference: p.referenceNumber,
              amount: p.amount,
              badge: p.status,
              icon: Icons.check_circle,
              accentColor: const Color(0xFF047857),
              badgeBg: const Color(0xFFECFDF5),
            ),
          )),
      ...advanceEntries.map((le) => (
            date: le.transactionDate,
            card: _buildLedgerOrPayoutCard(
              title: 'Advance Given • ${le.paymentMode}',
              date: le.transactionDate,
              subtitle: le.particulars,
              reference: le.referenceNumber,
              amount: le.debitAmount,
              badge: 'ADVANCE',
              icon: Icons.payments_outlined,
              accentColor: const Color(0xFF0D2B6F),
              badgeBg: const Color(0xFFEFF6FF),
            ),
          )),
    ]..sort((a, b) => b.date.compareTo(a.date));

    final widgets = <Widget>[];
    if (payoutAndAdvanceItems.isEmpty) {
      widgets.add(
        Container(
          padding: const EdgeInsets.all(24),
          alignment: Alignment.center,
          child: const Text('No payout or advance transactions recorded yet.', style: TextStyle(color: Colors.grey)),
        ),
      );
    } else {
      widgets.addAll(payoutAndAdvanceItems.map((item) => item.card));
    }

    if (directMaterialPaymentsAndRefunds.isNotEmpty) {
      widgets.add(const SizedBox(height: 14));
      widgets.add(
        const Text(
          'Direct Material Payments & Refunds',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
      );
      widgets.add(const SizedBox(height: 8));
      widgets.addAll(
        directMaterialPaymentsAndRefunds.map((le) {
          final isRefund = le.transactionType.toUpperCase() == 'ADVANCE_REFUND';
          return _buildLedgerOrPayoutCard(
            title: '${isRefund ? 'Advance Refund' : 'Direct Material Payment'} • ${le.paymentMode}',
            date: le.transactionDate,
            subtitle: le.particulars,
            reference: le.referenceNumber,
            amount: le.creditAmount,
            badge: isRefund ? 'REFUND' : 'PAID',
            icon: Icons.receipt_long_outlined,
            accentColor: const Color(0xFF047857),
            badgeBg: const Color(0xFFECFDF5),
          );
        }),
      );
    }

    return widgets;
  }

  Widget _buildLedgerOrPayoutCard({
    required String title,
    required DateTime date,
    required String? subtitle,
    required String? reference,
    required double amount,
    required String badge,
    required IconData icon,
    required Color accentColor,
    required Color badgeBg,
  }) {
    final cleanRef = reference?.trim() ?? '';
    final cleanSub = subtitle?.trim() ?? '';
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 16, color: accentColor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text('Date: ${_dateFormat.format(date)}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  if (cleanSub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(cleanSub, style: const TextStyle(fontSize: 11, color: Color(0xFF334155))),
                    ),
                  if (cleanRef.isNotEmpty)
                    Text('UTR / Ref: $cleanRef', style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_currency.format(amount), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: accentColor)),
                const SizedBox(height: 2),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(badge, style: TextStyle(color: accentColor, fontSize: 9, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _whiteRow(String label, String value, {bool isBold = false, bool isRed = false, bool isGreen = false, double fontSize = 11}) {
    Color valColor = Colors.white;
    if (isRed) valColor = const Color(0xFFFCA5A5);
    if (isGreen) valColor = const Color(0xFF6EE7B7);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: Colors.white70, fontSize: fontSize, fontWeight: isBold ? FontWeight.bold : FontWeight.normal),
            ),
          ),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(color: valColor, fontSize: fontSize, fontWeight: isBold ? FontWeight.bold : FontWeight.w600)),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 4: VENDOR PROFILE & BANK ACCOUNT
  // ============================================================================

  Widget _buildProfileTab(ColorScheme cs) {
    final v = _vendor;
    if (v == null) return const SizedBox.shrink();

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(v.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: v.isActive ? const Color(0xFFECFDF5) : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        v.status,
                        style: TextStyle(color: v.isActive ? const Color(0xFF047857) : Colors.red, fontWeight: FontWeight.bold, fontSize: 11),
                      ),
                    ),
                  ],
                ),
                Text('Vendor ID: ${v.vendorCode}', style: const TextStyle(color: Color(0xFF64748B), fontSize: 12)),
                const Divider(height: 20),
                _profileDetail('Contact Person', v.contactPerson ?? '—'),
                _profileDetail('Mobile / Login', v.mobile),
                _profileDetail('Email', v.email),
                _profileDetail('Address', v.address ?? 'Betawad / Shindkheda / Dhule'),
                _profileDetail('Default Rate per kW', '₹${v.defaultRatePerKw.toStringAsFixed(0)} / kW'),
                if (v.panNumber != null && v.panNumber!.isNotEmpty) _profileDetail('PAN Number', v.panNumber!),
                if (v.gstNumber != null && v.gstNumber!.isNotEmpty) _profileDetail('GST Number', v.gstNumber!),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Bank Details
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.account_balance, color: Color(0xFF0D2B6F), size: 18),
                    SizedBox(width: 8),
                    Text('Bank Account for Direct Payouts', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  ],
                ),
                const Divider(height: 16),
                _profileDetail('Bank Name', v.bankName ?? 'Not Configured'),
                _profileDetail('Account Number', v.accountNumber ?? 'Not Configured'),
                _profileDetail('IFSC Code', v.ifscCode ?? 'Not Configured'),
                if (v.upiId != null && v.upiId!.isNotEmpty) _profileDetail('UPI ID', v.upiId!),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileDetail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
        ],
      ),
    );
  }
}
