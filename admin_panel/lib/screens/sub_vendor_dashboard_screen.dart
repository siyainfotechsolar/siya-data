import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_service.dart';
import '../services/sub_vendor_account_ledger_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_pdf_service.dart';
import '../services/supabase_service.dart';
import '../widgets/sub_vendor_dialogs.dart';
import 'login_screen.dart';
import 'sub_vendor_complete_financial_dashboard_screen.dart';

final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _dateFormat = DateFormat('dd-MM-yyyy');

/// Sub-Vendor Dashboard — dedicated responsive portal for Solar Installation Sub-Vendors.
/// Shows strictly their own assigned sites, dynamic material costs, vendor charges, and settlements.
class SubVendorDashboardScreen extends StatefulWidget {
  final SubVendor? preloadedVendor;

  const SubVendorDashboardScreen({super.key, this.preloadedVendor});

  @override
  State<SubVendorDashboardScreen> createState() => _SubVendorDashboardScreenState();
}

class _SubVendorDashboardScreenState extends State<SubVendorDashboardScreen>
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

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _vendor = widget.preloadedVendor;
    _loadDashboardData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    try {
      // 1. Resolve current vendor profile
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

      // 2. Load assignments, materials, outwards, payouts, customer payments, ledger & canonical financial summary
      final results = await Future.wait([
        SubVendorService.fetchAssignments(vendorId: v.id),
        SubVendorService.fetchVendorMaterials(v.id),
        SubVendorMaterialOutwardService.fetchOutwards().catchError((_) => <SubVendorMaterialOutward>[]),
        SubVendorService.fetchVendorPayouts(v.id),
        SubVendorService.fetchCustomerPayments(vendorId: v.id).catchError((_) => <VendorCustomerPayment>[]),
        SubVendorAccountLedgerService.fetchLedgerEntries(vendorId: v.id).catchError((_) => <SubVendorAccountLedgerEntry>[]),
        SubVendorService.getVendorFinancialSummary(v.id),
      ]);
      final assignments = results[0] as List<VendorSiteAssignment>;
      final materials = results[1] as List<VendorMaterialTransaction>;
      final outwards = (results[2] as List<SubVendorMaterialOutward>)
          .where((o) => o.vendorId == v.id && o.isActive)
          .toList();
      final payouts = results[3] as List<VendorPayout>;
      final customerPayments = results[4] as List<VendorCustomerPayment>;
      final ledgerEntries = results[5] as List<SubVendorAccountLedgerEntry>;
      final summary = results[6] as VendorFinancialSummary;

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
          SnackBar(content: Text('Error loading vendor dashboard: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _handleLogout() async {
    await SupabaseService.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
        (route) => false,
      );
    }
  }

  List<VendorSiteAssignment> get _filteredAssignments {
    return _assignments.where((a) {
      final matchesQuery = _searchQuery.isEmpty ||
          (a.customerName?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false) ||
          (a.consumerNo?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false) ||
          (a.customerAddress?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false);

      final matchesStatus = _statusFilter == 'All' || a.status.toLowerCase() == _statusFilter.toLowerCase();
      return matchesQuery && matchesStatus;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B6F),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.solar_power, size: 20, color: Color(0xFFF59E0B)),
                const SizedBox(width: 8),
                Text(_vendor?.name ?? 'Sub-Vendor Dashboard', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                if (_vendor?.vendorCode.isNotEmpty == true) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(_vendor!.vendorCode, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
            const Text(
              'SIYA INFOTECH & SOLAR ENERGY — PARTNER PORTAL',
              style: TextStyle(fontSize: 9.5, color: Color(0xFFBAE6FD), letterSpacing: 0.5),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Data',
            onPressed: _loadDashboardData,
          ),
          if (_summary != null && _vendor != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
              child: ElevatedButton.icon(
                icon: const Icon(Icons.dashboard, size: 16),
                label: const Text('Complete Financial Dashboard'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SubVendorCompleteFinancialDashboardScreen(
                        vendor: _vendor!,
                        isAdmin: false,
                      ),
                    ),
                  );
                },
              ),
            ),
          if (_summary != null)
            IconButton(
              icon: const Icon(Icons.picture_as_pdf),
              tooltip: 'Download Master Statement',
              onPressed: () => SubVendorPdfService.printOrShareVendorOverallStatement(_summary!, vendor: _vendor),
            ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: _handleLogout,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: const Color(0xFFF59E0B),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.assignment, size: 18), text: 'Assigned Sites'),
            Tab(icon: Icon(Icons.inventory_2, size: 18), text: 'Material Issued'),
            Tab(icon: Icon(Icons.receipt_long, size: 18), text: 'Customer Payments'),
            Tab(icon: Icon(Icons.menu_book, size: 18), text: 'Passbook Ledger'),
            Tab(icon: Icon(Icons.payments, size: 18), text: 'Payouts & Balance'),
            Tab(icon: Icon(Icons.account_balance, size: 18), text: 'Profile & Bank'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadDashboardData,
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildSitesTab(),
                  _buildMaterialsTab(),
                  _buildCustomerPaymentsTab(),
                  _buildPassbookLedgerTab(),
                  _buildPayoutsTab(),
                  _buildProfileTab(),
                ],
              ),
            ),
    );
  }

  // ============================================================================
  // TAB 1: ASSIGNED SITES
  // ============================================================================

  Widget _buildSitesTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // KPI Metric Cards Row
          if (_summary != null) _buildKpiGrid(),

          const SizedBox(height: 16),

          // Search and Filters Bar
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search by Customer Name, CA No, Village...',
                        prefixIcon: Icon(Icons.search),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onChanged: (val) => setState(() => _searchQuery = val),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _statusFilter,
                    underline: const SizedBox(),
                    items: const [
                      DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                      DropdownMenuItem(value: 'Assigned', child: Text('Assigned')),
                      DropdownMenuItem(value: 'In Progress', child: Text('In Progress')),
                      DropdownMenuItem(value: 'Completed', child: Text('Completed')),
                      DropdownMenuItem(value: 'Settled', child: Text('Settled')),
                    ],
                    onChanged: (val) => setState(() => _statusFilter = val ?? 'All'),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Sites List
          if (_filteredAssignments.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(40.0),
                child: Column(
                  children: [
                    Icon(Icons.solar_power_outlined, size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 12),
                    Text(
                      _assignments.isEmpty
                          ? 'No sites assigned to your account yet.'
                          : 'No sites match your filter criteria.',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _filteredAssignments.length,
              itemBuilder: (context, index) {
                final assignment = _filteredAssignments[index];
                return _buildSiteCard(assignment);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid() {
    final s = _summary!;
    return LayoutBuilder(builder: (context, constraints) {
      final isWide = constraints.maxWidth > 800;
      return Column(
        children: [
          Row(
            children: [
              _kpiCard('Assigned Sites', '${s.totalAssignedSites}', '${s.completedSites} Completed', Icons.home_work, const Color(0xFF0D2B6F)),
              const SizedBox(width: 8),
              _kpiCard('Total Capacity', '${s.totalCapacityKw} kW', 'Installed', Icons.bolt, const Color(0xFFF59E0B)),
              if (isWide) ...[
                const SizedBox(width: 8),
                _kpiCard('Combined Material', _currency.format(s.combinedMaterialCost), 'Site + Outward', Icons.inventory, Colors.blueGrey),
                const SizedBox(width: 8),
                _kpiCard('SIYA Charges & GST', _currency.format(s.totalVendorCharges + s.totalNetGstLiability + s.totalApprovedGstRecovery), 'Charges + Net GST', Icons.handshake, const Color(0xFF047857)),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!isWide) ...[
                _kpiCard('Combined Material', _currency.format(s.combinedMaterialCost), 'Site + Outward', Icons.inventory, Colors.blueGrey),
                const SizedBox(width: 8),
                _kpiCard('SIYA Charges & GST', _currency.format(s.totalVendorCharges + s.totalNetGstLiability + s.totalApprovedGstRecovery), 'Charges + Net GST', Icons.handshake, const Color(0xFF047857)),
              ] else ...[
                _kpiCard('Paid & Advances', _currency.format(s.combinedPaidAndAdvances), 'Disbursed to Vendor', Icons.check_circle, const Color(0xFF047857)),
                const SizedBox(width: 8),
                _kpiCard(
                  s.netSettlementPayable >= 0 ? 'Net Payable Due' : 'Recoverable (Dr)',
                  _currency.format(s.netSettlementPayable.abs()),
                  s.netSettlementPayable >= 0 ? 'Receivable from SIYA' : 'Due to SIYA',
                  Icons.account_balance_wallet,
                  s.netSettlementPayable >= 0 ? const Color(0xFF0D2B6F) : Colors.red.shade700,
                  isHighlight: true,
                ),
              ],
            ],
          ),
          if (!isWide) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                _kpiCard('Paid & Advances', _currency.format(s.combinedPaidAndAdvances), 'Disbursed to Vendor', Icons.check_circle, const Color(0xFF047857)),
                const SizedBox(width: 8),
                _kpiCard(
                  s.netSettlementPayable >= 0 ? 'Net Payable Due' : 'Recoverable (Dr)',
                  _currency.format(s.netSettlementPayable.abs()),
                  s.netSettlementPayable >= 0 ? 'Receivable from SIYA' : 'Due to SIYA',
                  Icons.account_balance_wallet,
                  s.netSettlementPayable >= 0 ? const Color(0xFF0D2B6F) : Colors.red.shade700,
                  isHighlight: true,
                ),
              ],
            ),
          ],
        ],
      );
    });
  }

  Widget _kpiCard(String title, String value, String subtitle, IconData icon, Color color, {bool isHighlight = false}) {
    return Expanded(
      child: Card(
        elevation: 0,
        color: isHighlight ? const Color(0xFFE0F2FE) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: isHighlight ? const Color(0xFF0D2B6F) : Colors.grey.shade300),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withOpacity(0.12),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                    const SizedBox(height: 2),
                    Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
                    Text(subtitle, style: TextStyle(fontSize: 9.5, color: Colors.grey.shade500)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSiteCard(VendorSiteAssignment assignment) {
    Color statusColor = Colors.orange;
    if (assignment.status.toLowerCase() == 'completed') statusColor = Colors.blue;
    if (assignment.status.toLowerCase() == 'settled') statusColor = Colors.green;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 14,
                        backgroundColor: Color(0xFFE0F2FE),
                        child: Icon(Icons.solar_power, size: 16, color: Color(0xFF0D2B6F)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          assignment.customerName ?? 'Site Customer',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: statusColor.withOpacity(0.4)),
                  ),
                  child: Text(
                    assignment.status,
                    style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 11),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _chipInfo(Icons.tag, 'CA / Consumer No: ${assignment.consumerNo ?? "-"}'),
                _chipInfo(Icons.bolt, 'Capacity: ${assignment.siteCapacityKw} kW'),
                _chipInfo(Icons.calendar_today, 'Assigned: ${_dateFormat.format(assignment.assignedDate)}'),
                if (assignment.customerAddress != null)
                  _chipInfo(Icons.location_on, assignment.customerAddress!),
              ],
            ),
            const Divider(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Vendor Installation Charges:', style: TextStyle(fontSize: 11, color: Colors.grey)),
                    Text(
                      _currency.format(assignment.vendorCharges),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F)),
                    ),
                  ],
                ),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.visibility, size: 15),
                      label: const Text('Materials & Details'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: const Color(0xFF0D2B6F),
                      ),
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) => VendorSiteDetailDialog(assignment: assignment),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.picture_as_pdf, size: 15),
                      label: const Text('PDF Statement'),
                      style: ElevatedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: const Color(0xFF0D2B6F),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final d = await SubVendorService.getSiteFinancialDetail(assignment);
                        SubVendorPdfService.printOrShareSiteStatement(d, vendor: _vendor);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chipInfo(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.grey.shade600),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
      ],
    );
  }

  // ============================================================================
  // TAB 2: MATERIAL ISSUES & RETURNS
  // ============================================================================

  Widget _buildMaterialsTab() {
    final s = _summary;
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

    final hasOutwards = (s?.totalMaterialOutwardCost ?? 0) > 0;
    if (unified.entries.isEmpty && !hasOutwards) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.inventory_2_outlined, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text('No materials issued to your sites yet.', style: TextStyle(fontSize: 14, color: Colors.grey)),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        if (s != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                Text(
                  'Site Materials: ${_currency.format(s.totalMaterialCost)}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: Color(0xFF0F172A)),
                ),
                Text(
                  'Material Outwards: ${_currency.format(s.totalMaterialOutwardCost)}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: Color(0xFF7C3AED)),
                ),
                Text(
                  'Combined Total: ${_currency.format(s.combinedMaterialCost)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF0D2B6F)),
                ),
              ],
            ),
          ),
        if (unified.entries.isEmpty && hasOutwards)
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.purple.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(
                'Direct warehouse Material Outwards totalling ${_currency.format(s!.totalMaterialOutwardCost)} are recorded in your account ledger. Open Complete Financial Dashboard for full itemised bills.',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF334155)),
              ),
            ),
          ),
        ...unified.entries.map((e) {
          final isRet = e.isReturn;
          final isOut = e.isOutward;
          final hasLinkedSite =
              (e.assignmentId != null && e.assignmentId!.isNotEmpty) ||
              (e.customerName != null && e.customerName!.trim().isNotEmpty);
          final isUnlinkedOut = isOut && !hasLinkedSite;
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: isUnlinkedOut ? Colors.purple.shade200 : Colors.grey.shade300),
            ),
            child: ListTile(
              onTap: () => _showMaterialDetailDialog(e),
              leading: CircleAvatar(
                backgroundColor: isRet
                    ? Colors.red.shade100
                    : (isUnlinkedOut ? Colors.purple.shade50 : Colors.green.shade100),
                child: Icon(
                  isRet ? Icons.arrow_downward : (isUnlinkedOut ? Icons.local_shipping_outlined : Icons.arrow_upward),
                  color: isRet ? Colors.red : (isUnlinkedOut ? const Color(0xFF7C3AED) : Colors.green),
                  size: 18,
                ),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: isRet ? Colors.red : (isUnlinkedOut ? const Color(0xFF7C3AED) : const Color(0xFF0D2B6F)),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      isRet ? 'RETURN' : (isUnlinkedOut ? 'OUTWARD' : 'ISSUE'),
                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Expanded(
                    child: Text(e.itemName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ],
              ),
              subtitle: Text(
                '${e.quantity} ${e.unit} @ ${_currency.format(e.unitRate)} | GST: ${e.gstRate.toStringAsFixed(0)}% (Taxable: ${_currency.format(e.taxableAmount)}) | ${_dateFormat.format(e.transactionDate)}${e.customerName != null ? " | Site: ${e.customerName}" : ""}${e.referenceNo != null && e.referenceNo!.isNotEmpty ? " | Ref: ${e.referenceNo}" : ""}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${isRet ? "-" : ""}${_currency.format(e.totalAmount)}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isRet ? Colors.red.shade700 : const Color(0xFF0D2B6F),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  void _showMaterialDetailDialog(UnifiedSubVendorMaterialEntry e) {
    final outward = e.originalOutward;
    final site = _assignments.cast<VendorSiteAssignment?>().firstWhere(
          (a) => a?.id == e.assignmentId,
          orElse: () => null,
        );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Expanded(child: Text(e.itemName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            Text(e.sourceLabel, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _profileField('Transaction Date', _dateFormat.format(e.transactionDate)),
                if (e.referenceNo != null && e.referenceNo!.isNotEmpty)
                  _profileField('Reference / Challan', e.referenceNo!),
                _profileField(
                  'Linked Site',
                  site != null
                      ? '${site.customerName ?? e.customerName ?? 'Assigned Site'} (${site.consumerNo ?? 'CA'})'
                      : (e.customerName ?? 'Unallocated Warehouse Stock'),
                ),
                _profileField('Category', e.itemCategory),
                const Divider(),
                _profileField('Quantity', '${e.quantity} ${e.unit}'),
                _profileField('Unit Rate', _currency.format(e.unitRate)),
                _profileField('Taxable Value', _currency.format(e.taxableAmount)),
                _profileField('GST (${e.gstRate.toStringAsFixed(0)}%)', _currency.format(e.gstAmount)),
                _profileField('Total Amount', _currency.format(e.totalAmount)),
                if (e.remarks != null && e.remarks!.trim().isNotEmpty) _profileField('Remarks', e.remarks!.trim()),
                if (outward != null && outward.items.isNotEmpty) ...[
                  const Divider(height: 20),
                  Text('Outward Dispatch Line Items (${outward.outwardNumber})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 8),
                  ...outward.items.map((item) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${item.materialName} (${item.quantity} ${item.unit} @ ${_currency.format(item.unitRate)}, ${item.gstPercentage.toStringAsFixed(0)}% GST)',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(_currency.format(item.totalPrice),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ],
                        ),
                      )),
                  const Divider(),
                  _profileField('Dispatch Subtotal', _currency.format(outward.subtotal)),
                  _profileField('Dispatch Total GST', _currency.format(outward.totalGst)),
                  _profileField('Dispatch Grand Total', _currency.format(outward.totalValue)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 3: CUSTOMER PAYMENTS & LOAN RECEIPTS
  // ============================================================================

  Widget _buildCustomerPaymentsTab() {
    final siteById = {for (final a in _assignments) a.id: a};
    final activeSites = _assignments.where((a) => a.status.toLowerCase() != 'cancelled').toList();

    // Include CRM customer payment entries (`cpt_`) synced via ledger when not already in _customerPayments
    final crmLedgerPayments = _ledgerEntries
        .where((le) => le.isActive && le.id.startsWith('cpt_'))
        .toList();

    final paidByAssign = <String, double>{};
    for (final p in _customerPayments.where((e) => e.isApproved)) {
      paidByAssign[p.assignmentId] = (paidByAssign[p.assignmentId] ?? 0.0) + p.amount;
    }
    final siteResiduals = activeSites.where((a) {
      final rec = paidByAssign[a.id] ?? 0.0;
      return a.effectiveReceivedAmount - rec > 1.0 &&
          !crmLedgerPayments.any((le) => le.creditAmount > 0 && le.particulars.toLowerCase().contains((a.customerName ?? '').toLowerCase()));
    }).toList();

    if (_customerPayments.isEmpty && crmLedgerPayments.isEmpty && siteResiduals.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.receipt_long_outlined, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text('No customer payments recorded yet.', style: TextStyle(fontSize: 14, color: Colors.grey)),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        if (_summary != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                Text(
                  'Total Customer Collections: ${_currency.format(_summary!.effectiveTotalCollection)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF065F46)),
                ),
                Text(
                  'Cash Received: ${_currency.format(_summary!.totalCashReceived)}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: Color(0xFF0D2B6F)),
                ),
                Text(
                  'Bank Loan Credited: ${_currency.format(_summary!.totalLoanCredited)}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: Color(0xFF047857)),
                ),
              ],
            ),
          ),
        ..._customerPayments.map((cp) {
          final site = siteById[cp.assignmentId];
          final custName = cp.customerName ?? site?.customerName ?? 'Customer';
          final caNo = cp.consumerNo ?? site?.consumerNo ?? '-';
          final isLoan = cp.isLoan;
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: isLoan ? Colors.green.shade200 : Colors.blue.shade200),
            ),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: isLoan ? const Color(0xFFDCFCE7) : const Color(0xFFE0F2FE),
                child: Icon(
                  isLoan ? Icons.account_balance : Icons.payments_outlined,
                  color: isLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                  size: 18,
                ),
              ),
              title: Text('$custName (CA: $caNo)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              subtitle: Text(
                '${isLoan ? "Bank Loan" : "Cash"} • ${cp.paymentMode} | Date: ${_dateFormat.format(cp.paymentDate)}${cp.referenceNumber != null && cp.referenceNumber!.isNotEmpty ? " | UTR: ${cp.referenceNumber}" : ""}',
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_currency.format(cp.amount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF047857))),
                  Text(cp.status, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF047857))),
                ],
              ),
            ),
          );
        }),
        ...crmLedgerPayments.map((le) => Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.green.shade200),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFDCFCE7),
                  child: Icon(Icons.payments_outlined, color: Color(0xFF047857), size: 18),
                ),
                title: Text(le.particulars, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  '${le.paymentMode} | Date: ${_dateFormat.format(le.transactionDate)}${le.referenceNumber.isNotEmpty ? " | Ref: ${le.referenceNumber}" : ""}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Text(_currency.format(le.creditAmount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF047857))),
              ),
            )),
        ...siteResiduals.map((a) {
          final residual = a.effectiveReceivedAmount - (paidByAssign[a.id] ?? 0.0);
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFECFDF5),
                child: Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF047857), size: 18),
              ),
              title: Text('${a.customerName ?? "Site Customer"} (CA: ${a.consumerNo ?? "-"})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              subtitle: Text('Realized Collection • ${a.paymentType}', style: const TextStyle(fontSize: 11.5)),
              trailing: Text(_currency.format(residual), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF047857))),
            ),
          );
        }),
      ],
    );
  }

  // ============================================================================
  // TAB 4: PASSBOOK LEDGER (CR / DR)
  // ============================================================================

  Widget _buildPassbookLedgerTab() {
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
    final entriesNewestFirst = ledger.entries.reversed.toList();

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0D2B6F),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              Text('Total Credits (+Cr): ${_currency.format(ledger.totalCredit)}',
                  style: const TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.bold, fontSize: 13)),
              Text('Total Debits (-Dr): ${_currency.format(ledger.totalDebit)}',
                  style: const TextStyle(color: Color(0xFFFCA5A5), fontWeight: FontWeight.bold, fontSize: 13)),
              Text(
                'Closing Balance: ${_currency.format(ledger.closingBalance.abs())} ${ledger.closingBalanceIndicator}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
            ],
          ),
        ),
        if (entriesNewestFirst.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: Text('No ledger transactions recorded yet.', style: TextStyle(color: Colors.grey))),
          )
        else
          ...entriesNewestFirst.map((entry) {
            final isCr = entry.isCredit;
            final amt = isCr ? entry.credit : entry.debit;
            final accent = isCr ? const Color(0xFF047857) : const Color(0xFFDC2626);
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: isCr ? Colors.green.shade200 : Colors.red.shade200),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: isCr ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                  child: Text(isCr ? 'Cr' : 'Dr', style: TextStyle(color: accent, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                title: Text('${entry.voucherType} — ${entry.particulars}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                subtitle: Text(
                  '${_dateFormat.format(entry.date)}${entry.referenceNo != null && entry.referenceNo != "-" && entry.referenceNo!.isNotEmpty ? " | Ref: ${entry.referenceNo}" : ""} | Bal: ${_currency.format(entry.runningBalance.abs())} ${entry.balanceIndicator}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: Text(
                  '${isCr ? "+" : "-"}${_currency.format(amt)}',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent),
                ),
              ),
            );
          }),
      ],
    );
  }

  // ============================================================================
  // TAB 5: PAYOUTS & DISBURSEMENTS HISTORY
  // ============================================================================

  Widget _buildPayoutsTab() {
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
    final directPaymentsAndRefunds = directEntries
        .where((e) {
          final t = e.transactionType.toUpperCase();
          return t == 'MATERIAL_PAYMENT' || t == 'ADVANCE_REFUND';
        })
        .toList()
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));

    final List<({DateTime date, Widget card})> items = [
      ..._payouts.map((p) => (
            date: p.payoutDate,
            card: Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFDCFCE7),
                  child: Icon(Icons.check, color: Color(0xFF16A34A), size: 18),
                ),
                title: Text(_currency.format(p.amount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF047857))),
                subtitle: Text(
                  '${p.paymentMode} | Date: ${_dateFormat.format(p.payoutDate)} ${p.referenceNumber != null ? "| UTR: " + p.referenceNumber! : ""}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Text(p.status, style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold, fontSize: 11)),
                ),
              ),
            ),
          )),
      ...advanceEntries.map((le) => (
            date: le.transactionDate,
            card: Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.blue.shade200),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFEFF6FF),
                  child: Icon(Icons.payments_outlined, color: Color(0xFF0D2B6F), size: 18),
                ),
                title: Text(_currency.format(le.debitAmount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0D2B6F))),
                subtitle: Text(
                  'Advance Given • ${le.paymentMode} | Date: ${_dateFormat.format(le.transactionDate)}${le.particulars.isNotEmpty ? " | ${le.particulars}" : ""}${le.referenceNumber.isNotEmpty ? " | Ref: ${le.referenceNumber}" : ""}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: const Text('ADVANCE', style: TextStyle(color: Color(0xFF0D2B6F), fontWeight: FontWeight.bold, fontSize: 11)),
                ),
              ),
            ),
          )),
    ]..sort((a, b) => b.date.compareTo(a.date));

    if (items.isEmpty && directPaymentsAndRefunds.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.payments_outlined, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text('No payment disbursements recorded yet.', style: TextStyle(fontSize: 14, color: Colors.grey)),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        if (items.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Payouts & Advances History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          ),
          ...items.map((item) => item.card),
        ],
        if (directPaymentsAndRefunds.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 12, bottom: 8),
            child: Text('Direct Material Payments & Refunds', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          ),
          ...directPaymentsAndRefunds.map((le) {
            final isRefund = le.transactionType.toUpperCase() == 'ADVANCE_REFUND';
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.green.shade200),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFECFDF5),
                  child: Icon(Icons.receipt_long_outlined, color: Color(0xFF047857), size: 18),
                ),
                title: Text(_currency.format(le.creditAmount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF047857))),
                subtitle: Text(
                  '${isRefund ? "Advance Refund" : "Direct Material Payment"} • ${le.paymentMode} | Date: ${_dateFormat.format(le.transactionDate)}${le.particulars.isNotEmpty ? " | ${le.particulars}" : ""}${le.referenceNumber.isNotEmpty ? " | Ref: ${le.referenceNumber}" : ""}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Text(isRefund ? 'REFUND' : 'PAID', style: const TextStyle(color: Color(0xFF047857), fontWeight: FontWeight.bold, fontSize: 11)),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  // ============================================================================
  // TAB 4: PROFILE & BANK DETAILS
  // ============================================================================

  Widget _buildProfileTab() {
    final v = _vendor;
    if (v == null) return const SizedBox();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        radius: 24,
                        backgroundColor: Color(0xFF0D2B6F),
                        foregroundColor: Colors.white,
                        child: Icon(Icons.business, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(v.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                            Text('Vendor Code: ${v.vendorCode} | Status: ${v.status}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  const Text('Contact Information', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blueGrey)),
                  const SizedBox(height: 8),
                  _profileField('Contact Person:', v.contactPerson ?? '-'),
                  _profileField('Mobile (Username):', v.mobile),
                  _profileField('Email Address:', v.email),
                  _profileField('Address:', v.address ?? '-'),
                  const Divider(height: 24),
                  const Text('Banking & Tax Information', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blueGrey)),
                  const SizedBox(height: 8),
                  _profileField('Bank Name:', v.bankName ?? '-'),
                  _profileField('Account Number:', v.accountNumber ?? '-'),
                  _profileField('IFSC Code:', v.ifscCode ?? '-'),
                  _profileField('UPI ID:', v.upiId ?? '-'),
                  _profileField('PAN Number:', v.panNumber ?? '-'),
                  _profileField('GST Number:', v.gstNumber ?? '-'),
                  _profileField('Contract Rate:', '${_currency.format(v.defaultRatePerKw)}/kW'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileField(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 140, child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
        ],
      ),
    );
  }
}

