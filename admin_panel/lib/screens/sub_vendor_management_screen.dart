import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:csv/csv.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_service.dart';
import '../services/sub_vendor_account_ledger_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_pdf_service.dart';
import '../services/sub_vendor_portal_service.dart';
import '../services/sub_vendor_realtime_sync.dart';
import '../widgets/sub_vendor_dialogs.dart';
import 'sub_vendor_account_dashboard_screen.dart';
import 'sub_vendor_calculation_reconciliation_screen.dart';
import 'sub_vendor_complete_financial_dashboard_screen.dart';
import 'sub_vendor_material_outward_screen.dart';
import '../utils/universal_file_saver.dart';

final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _dateFormat = DateFormat('dd-MM-yyyy');

/// Sub-Vendor Management Screen — Master Admin control panel for all Sub-Vendor accounts,
/// site assignments, dynamic material issue/return, payouts, and final settlement approvals.
class SubVendorManagementScreen extends StatefulWidget {
  final int initialTabIndex;
  final List<SubVendor>? debugVendors;
  final List<VendorSiteAssignment>? debugAssignments;
  final List<VendorMaterialTransaction>? debugMaterials;
  final List<SubVendorMaterialOutward>? debugOutwards;
  final List<VendorPayout>? debugPayouts;
  final List<VendorCustomerPayment>? debugCustomerPayments;
  final List<VendorGstRecovery>? debugGstRecoveries;
  final List<CustomerMarginReceipt>? debugMarginReceipts;
  final Map<String, Map<String, double>>? debugCentralExtras;

  const SubVendorManagementScreen({
    super.key,
    this.initialTabIndex = 0,
    this.debugVendors,
    this.debugAssignments,
    this.debugMaterials,
    this.debugOutwards,
    this.debugPayouts,
    this.debugCustomerPayments,
    this.debugGstRecoveries,
    this.debugMarginReceipts,
    this.debugCentralExtras,
  });

  @override
  State<SubVendorManagementScreen> createState() => _SubVendorManagementScreenState();
}

class _SubVendorManagementScreenState extends State<SubVendorManagementScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  List<SubVendor> _vendors = [];
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _allMaterials = [];
  List<SubVendorMaterialOutward> _allOutwards = [];
  List<SubVendorAccountLedgerEntry> _allLedgerEntries = [];
  List<VendorPayout> _allPayouts = [];
  List<VendorCustomerPayment> _allCustomerPayments = [];
  List<CustomerMarginReceipt> _allMarginReceipts = [];
  List<VendorGstRecovery> _allGstRecoveries = [];
  Map<String, Map<String, double>> _vendorCentralExtras = {};

  bool _isLoading = true;
  String? _errorMessage;
  String? _selectedVendorFilter;
  String _assignmentStatusFilter = 'All';
  String _vendorSearchQuery = '';
  String _customerPaymentCategoryFilter = 'All';
  String _customerPaymentSearchQuery = '';
  String _materialSourceFilter = 'All';
  String _materialSearchQuery = '';
  SubVendorRealtimeSyncManager? _realtimeSync;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 7,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 6),
    );
    if (widget.debugVendors != null) {
      _vendors = widget.debugVendors!;
      _assignments = widget.debugAssignments ?? [];
      _allMaterials = widget.debugMaterials ?? [];
      _allOutwards = widget.debugOutwards ?? [];
      _allPayouts = widget.debugPayouts ?? [];
      _allCustomerPayments = widget.debugCustomerPayments ?? [];
      _allMarginReceipts = widget.debugMarginReceipts ?? [];
      _allGstRecoveries = widget.debugGstRecoveries ?? [];
      _vendorCentralExtras = widget.debugCentralExtras ?? {};
      _isLoading = false;
    } else {
      _tabController.addListener(() {
        if (!_tabController.indexIsChanging && mounted) {
          // Silently sync latest Material Outward / Ledger / Assignment changes
          // when switching back to Material Tracking, Site Assignments, or Summaries.
          if (_tabController.index == 0 ||
              _tabController.index == 2 ||
              _tabController.index == 3 ||
              _tabController.index == 6) {
            _loadAllData(silent: true);
          }
        }
      });
      _realtimeSync = SubVendorRealtimeSyncManager(
        onSyncRequested: () => _loadAllData(silent: true),
      )..start(channelPrefix: 'admin_sub_vendor_mgmt');
      _loadAllData();
    }
  }

  @override
  void dispose() {
    _realtimeSync?.dispose();
    _realtimeSync = null;
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAllData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final baseResults = await Future.wait([
        SubVendorService.fetchAllVendors(),
        SubVendorService.fetchAssignments(),
      ]);
      final vendors = baseResults[0] as List<SubVendor>;
      final assignments = baseResults[1] as List<VendorSiteAssignment>;

      Future<T> safeFetch<T>(String label, Future<T> future, T fallback) async {
        try {
          return await future;
        } catch (e) {
          debugPrint('$label fetch: $e');
          return fallback;
        }
      }

      final detailResults = await Future.wait([
        safeFetch('All vendor payouts', SubVendorService.fetchAllVendorPayouts(), <VendorPayout>[]),
        safeFetch('All vendor materials', SubVendorService.fetchAllVendorMaterials(), <VendorMaterialTransaction>[]),
        safeFetch('Customer payments', SubVendorService.fetchCustomerPayments(assignments: assignments), <VendorCustomerPayment>[]),
        safeFetch('Customer margin receipts', SubVendorService.fetchMarginReceipts(assignments: assignments), <CustomerMarginReceipt>[]),
        safeFetch('All material outwards', SubVendorMaterialOutwardService.fetchOutwards(), <SubVendorMaterialOutward>[]),
        safeFetch('All account ledger', SubVendorAccountLedgerService.fetchLedgerEntries(statusFilter: 'Active'), <SubVendorAccountLedgerEntry>[]),
        safeFetch('All vendor GST recoveries', SubVendorService.fetchAllVendorGstRecoveries(), <VendorGstRecovery>[]),
      ]);

      final payouts = detailResults[0] as List<VendorPayout>;
      final materials = detailResults[1] as List<VendorMaterialTransaction>;
      final customerPayments = detailResults[2] as List<VendorCustomerPayment>;
      final marginReceipts = detailResults[3] as List<CustomerMarginReceipt>;
      final outwards = detailResults[4] as List<SubVendorMaterialOutward>;
      final ledgerEntries = detailResults[5] as List<SubVendorAccountLedgerEntry>;
      final gstRecoveries = detailResults[6] as List<VendorGstRecovery>;

      final centralExtras = await safeFetch(
        'Central ledger extras',
        SubVendorService.fetchAllVendorCentralLedgerExtras(
          knownRawIds: {
            ...assignments.map((a) => a.id),
            ...materials.map((m) => m.id),
            ...payouts.map((p) => p.id),
            ...customerPayments.map((c) => c.id),
          },
        ),
        <String, Map<String, double>>{},
      );

      if (mounted) {
        setState(() {
          _vendors = vendors;
          _assignments = assignments;
          _allMaterials = materials;
          _allOutwards = outwards;
          _allLedgerEntries = ledgerEntries;
          _allPayouts = payouts;
          _allCustomerPayments = customerPayments;
          _allMarginReceipts = marginReceipts;
          _allGstRecoveries = gstRecoveries;
          _vendorCentralExtras = centralExtras;
          _errorMessage = null;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        final errText = e.toString();
        setState(() {
          _errorMessage = errText;
          _isLoading = false;
        });
        final isTableMissing = errText.contains('sub_vendors') || errText.contains('PGRST205');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isTableMissing
                  ? 'Supabase Database setup required: Tables not found in schema cache. Please execute 20261108000036_sub_vendor_management_module.sql in Supabase SQL Editor.'
                  : 'Failed to load sub-vendor data: $e',
            ),
            backgroundColor: Colors.red.shade700,
            duration: const Duration(seconds: 10),
            action: isTableMissing
                ? SnackBarAction(
                    label: 'Setup Guide',
                    textColor: Colors.yellowAccent,
                    onPressed: _showMigrationSqlHelpDialog,
                  )
                : null,
          ),
        );
      }
    }
  }

  List<SubVendor> get _filteredVendors {
    return _vendors.where((v) {
      final q = _vendorSearchQuery.toLowerCase();
      return q.isEmpty ||
          v.name.toLowerCase().contains(q) ||
          v.vendorCode.toLowerCase().contains(q) ||
          v.mobile.contains(q);
    }).toList();
  }

  List<VendorSiteAssignment> get _filteredAssignments {
    return _assignments.where((a) {
      final matchesVendor = _selectedVendorFilter == null || a.vendorId == _selectedVendorFilter;
      final matchesStatus = _assignmentStatusFilter == 'All' ||
          (_assignmentStatusFilter == 'UNISSUED'
              ? (a.status.toLowerCase() != 'cancelled' &&
                  !SubVendorFinancialEngine.hasSiteMaterialIssued(
                    a,
                    materials: _allMaterials,
                    outwards: _allOutwards,
                  ))
              : a.status.toLowerCase() == _assignmentStatusFilter.toLowerCase());
      return matchesVendor && matchesStatus;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompactHeader = screenWidth < 960;
    final isUltraCompact = screenWidth < 560;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B6F),
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sub-Vendor & Financial Management',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'SIYA INFOTECH & SOLAR ENERGY — SUB-VENDOR OPERATIONS',
              style: TextStyle(fontSize: 9.5, color: Color(0xFFBAE6FD), letterSpacing: 0.5),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh All',
            onPressed: _loadAllData,
          ),
          if (isUltraCompact) ...[
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white),
              tooltip: 'Sub-Vendor Actions',
              onSelected: (val) async {
                if (val == 'add') {
                  final created = await showDialog<bool>(
                    context: context,
                    builder: (_) => const AddEditSubVendorDialog(),
                  );
                  if (created == true) _loadAllData();
                } else if (val == 'assign') {
                  final assigned = await showDialog<bool>(
                    context: context,
                    builder: (_) => AssignSiteDialog(vendors: _vendors),
                  );
                  if (assigned == true) _loadAllData();
                } else if (val == 'settle') {
                  _openQuickSettlementCalculatorDialog();
                } else if (val == 'notice') {
                  _showSendNotificationDialog();
                } else if (val == 'queries') {
                  _showQueriesInboxDialog();
                } else if (val == 'audit') {
                  _showAuditHistoryDialog();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'add', child: Text('Add Sub-Vendor')),
                PopupMenuItem(value: 'assign', child: Text('Assign Site')),
                PopupMenuItem(value: 'settle', child: Text('Settlement Calculator')),
                PopupMenuItem(value: 'notice', child: Text('Send Notice')),
                PopupMenuItem(value: 'queries', child: Text('Disputes & Queries')),
                PopupMenuItem(value: 'audit', child: Text('Audit History')),
              ],
            ),
          ] else ...[
            if (screenWidth >= 1160) ...[
              IconButton(
                icon: const Icon(Icons.campaign_outlined, color: Color(0xFFFDE047)),
                tooltip: 'Send Notice to Sub-Vendors',
                onPressed: _showSendNotificationDialog,
              ),
              IconButton(
                icon: const Icon(Icons.support_agent, color: Color(0xFFBAE6FD)),
                tooltip: 'Disputes & Queries Inbox',
                onPressed: _showQueriesInboxDialog,
              ),
              IconButton(
                icon: const Icon(Icons.history_edu, color: Color(0xFFCBD5E1)),
                tooltip: 'Transaction Audit History',
                onPressed: _showAuditHistoryDialog,
              ),
              IconButton(
                icon: const Icon(Icons.rule_folder_outlined, color: Color(0xFF86EFAC)),
                tooltip: 'Admin Calculation Reconciliation',
                onPressed: _openCalculationReconciliationScreen,
              ),
            ] else
              PopupMenuButton<String>(
                icon: const Icon(Icons.support_agent, color: Color(0xFFFDE047)),
                tooltip: 'Notices, Queries & Audit',
                onSelected: (val) {
                  if (val == 'notice') _showSendNotificationDialog();
                  if (val == 'queries') _showQueriesInboxDialog();
                  if (val == 'audit') _showAuditHistoryDialog();
                  if (val == 'reconcile') _openCalculationReconciliationScreen();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'notice', child: Text('Send Notice')),
                  PopupMenuItem(value: 'queries', child: Text('Disputes & Queries')),
                  PopupMenuItem(value: 'audit', child: Text('Audit History')),
                  PopupMenuItem(value: 'reconcile', child: Text('Calculation Reconciliation')),
                ],
              ),
            const SizedBox(width: 6),
            ElevatedButton.icon(
              icon: const Icon(Icons.person_add, size: 16),
              label: Text(isCompactHeader ? 'Vendor' : 'Add Sub-Vendor'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF59E0B),
                foregroundColor: Colors.black87,
                padding: EdgeInsets.symmetric(horizontal: isCompactHeader ? 10 : 14, vertical: 8),
              ),
              onPressed: () async {
                final created = await showDialog<bool>(
                  context: context,
                  builder: (_) => const AddEditSubVendorDialog(),
                );
                if (created == true) _loadAllData();
              },
            ),
            const SizedBox(width: 6),
            ElevatedButton.icon(
              icon: const Icon(Icons.add_task, size: 16),
              label: Text(isCompactHeader ? 'Assign' : 'Assign Site'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: isCompactHeader ? 10 : 14, vertical: 8),
              ),
              onPressed: () async {
                final assigned = await showDialog<bool>(
                  context: context,
                  builder: (_) => AssignSiteDialog(vendors: _vendors),
                );
                if (assigned == true) _loadAllData();
              },
            ),
            const SizedBox(width: 6),
            ElevatedButton.icon(
              icon: const Icon(Icons.calculate, size: 16),
              label: Text(isCompactHeader ? 'Settle' : 'Settlement Calculator'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: isCompactHeader ? 10 : 14, vertical: 8),
              ),
              onPressed: _openQuickSettlementCalculatorDialog,
            ),
            const SizedBox(width: 12),
          ],
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: const Color(0xFFF59E0B),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.people, size: 18), text: 'Vendor Accounts'),
            Tab(icon: Icon(Icons.account_balance_wallet_rounded, size: 18), text: 'Account Dashboard & Ledger'),
            Tab(icon: Icon(Icons.assignment, size: 18), text: 'Site Assignments'),
            Tab(icon: Icon(Icons.inventory, size: 18), text: 'Material Tracking'),
            Tab(icon: Icon(Icons.outbox_rounded, size: 18), text: 'Material Outward'),
            Tab(icon: Icon(Icons.account_balance, size: 18), text: 'Customer Payments & Loans'),
            Tab(icon: Icon(Icons.assessment, size: 18), text: 'Financial Summaries'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildVendorsListTab(),
                const SubVendorAccountDashboardScreen(),
                _buildAssignmentsTab(),
                _buildMaterialTrackingTab(),
                const SubVendorMaterialOutwardScreen(),
                _buildCustomerPaymentsTab(),
                _buildFinancialSummariesTab(),
              ],
            ),
    );
  }

  // ============================================================================
  // TAB 1: VENDOR ACCOUNTS
  // ============================================================================

  Widget _buildVendorsListTab() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          if (_errorMessage != null) _buildSetupRequiredBanner(),
          // Search Bar
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search vendors by Name, Vendor Code, or Mobile Number...',
                  prefixIcon: Icon(Icons.search),
                  border: InputBorder.none,
                ),
                onChanged: (val) => setState(() => _vendorSearchQuery = val),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _filteredVendors.isEmpty
                ? Center(
                    child: Builder(
                      builder: (context) {
                        final isMissingTables = _errorMessage != null &&
                            (_errorMessage!.contains('PGRST205') || _errorMessage!.contains('sub_vendors'));
                        if (isMissingTables) {
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.warning_amber_rounded, size: 48, color: Color(0xFFDC2626)),
                              const SizedBox(height: 12),
                              const Text(
                                'Sub-Vendor Tables Not Initialized in Supabase',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Table "public.sub_vendors" is missing from the database schema cache.\nPlease run the migration in Supabase SQL editor to create the tables.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.code),
                                label: const Text('View Supabase Setup Instructions'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D2B6F),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                ),
                                onPressed: _showMigrationSqlHelpDialog,
                              ),
                            ],
                          );
                        }

                        if (_errorMessage != null) {
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.error_outline, size: 48, color: Color(0xFFDC2626)),
                              const SizedBox(height: 12),
                              const Text(
                                'Failed to Load Sub-Vendor Data',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                              ),
                              const SizedBox(height: 6),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 32.0),
                                child: Text(
                                  _errorMessage!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D2B6F),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _loadAllData,
                              ),
                            ],
                          );
                        }

                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.people_outline, size: 52, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            const Text(
                              'No Sub-Vendors Added Yet',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Register your first solar contractor to assign sites and track materials.',
                              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              icon: const Icon(Icons.person_add, size: 16),
                              label: const Text('Add Sub-Vendor'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFF59E0B),
                                foregroundColor: Colors.black87,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              ),
                              onPressed: () async {
                                final created = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => const AddEditSubVendorDialog(),
                                );
                                if (created == true) _loadAllData();
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  )
                : ListView.builder(
                    itemCount: _filteredVendors.length,
                    itemBuilder: (context, index) {
                      final v = _filteredVendors[index];
                      final isBlocked = v.isBlocked;

                      // Live aggregated metrics for this vendor across active (non-cancelled) sites
                      final vendorAssignments = SubVendorFinancialEngine.filterActiveAssignments(
                        _assignments,
                        vendorId: v.id,
                      );
                      final totalSites = vendorAssignments.length;
                      final totalKw = SubVendorFinancialEngine.sumPaise(
                        vendorAssignments,
                        (a) => a.siteCapacityKw,
                      );
                      final totalQuotation = SubVendorFinancialEngine.sumPaise(
                        vendorAssignments,
                        (a) => a.effectiveSiteAmount,
                      );
                      final totalReceivable = SubVendorFinancialEngine.sumPaise(
                        vendorAssignments,
                        (a) => a.effectiveReceivedAmount,
                      );
                      final totalLoanCredited = SubVendorFinancialEngine.sumPaise(
                        vendorAssignments,
                        (a) => a.totalLoanCredited,
                      );
                      final totalPending = SubVendorFinancialEngine.sumPaise(
                        vendorAssignments,
                        (a) => a.effectiveCustomerOutstanding,
                      );

                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: isBlocked ? Colors.red.shade200 : Colors.grey.shade300),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SubVendorCompleteFinancialDashboardScreen(
                                  vendor: v,
                                  isAdmin: true,
                                ),
                              ),
                            );
                            _loadAllData();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Top Header Row: Vendor Info & Administrative Controls
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: isBlocked ? Colors.red.shade100 : const Color(0xFFE0F2FE),
                                      child: Icon(
                                        isBlocked ? Icons.block : Icons.business,
                                        color: isBlocked ? Colors.red : const Color(0xFF0D2B6F),
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  v.name,
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.blueGrey.shade50,
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(color: Colors.blueGrey.shade200),
                                                ),
                                                child: Text(
                                                  'ID: ${v.vendorCode}',
                                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: isBlocked ? Colors.red.shade50 : Colors.green.shade50,
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(color: isBlocked ? Colors.red.shade200 : Colors.green.shade200),
                                                ),
                                                child: Text(
                                                  v.status,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: isBlocked ? Colors.red.shade800 : Colors.green.shade800,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 12,
                                            runSpacing: 4,
                                            children: [
                                              Text('📱 ${v.mobile}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                              if (v.address != null && v.address!.trim().isNotEmpty)
                                                Text('📍 ${v.address}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                              Text(
                                                (v.authUserId != null && v.authUserId!.isNotEmpty)
                                                    ? '🔐 Login Active'
                                                    : '🔒 Login Not Created',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: (v.authUserId != null && v.authUserId!.isNotEmpty)
                                                      ? const Color(0xFF047857)
                                                      : Colors.deepOrange,
                                                ),
                                              ),
                                              Text(
                                                '🕒 Last Login: ${v.lastLoginAt != null ? DateFormat('dd-MM-yyyy hh:mm a').format(v.lastLoginAt!.toLocal()) : 'Never'}',
                                                style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                              ),
                                              Text('🏗️ Sites: ${vendorAssignments.length}', style: const TextStyle(fontSize: 12, color: Color(0xFF0D2B6F), fontWeight: FontWeight.w600)),
                                              if (v.email.trim().isNotEmpty)
                                                Text('✉️ ${v.email}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Quick Admin Action Icons
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.payment, color: Color(0xFF047857), size: 20),
                                          tooltip: 'Record Payout',
                                          onPressed: () async {
                                            final recorded = await showDialog<bool>(
                                              context: context,
                                              builder: (_) => RecordVendorPayoutDialog(
                                                vendor: v,
                                                assignments: vendorAssignments,
                                              ),
                                            );
                                            if (recorded == true) _loadAllData();
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.edit, color: Colors.blue, size: 20),
                                          tooltip: 'Edit Vendor Details',
                                          onPressed: () async {
                                            final updated = await showDialog<bool>(
                                              context: context,
                                              builder: (_) => AddEditSubVendorDialog(vendor: v),
                                            );
                                            if (updated == true) _loadAllData();
                                          },
                                        ),
                                        IconButton(
                                          icon: Icon(
                                            Icons.lock_reset,
                                            color: (v.authUserId == null || v.authUserId!.isEmpty) ? Colors.deepOrange : Colors.orange,
                                            size: 20,
                                          ),
                                          tooltip: (v.authUserId == null || v.authUserId!.isEmpty)
                                              ? 'Activate Login & Set Password'
                                              : 'Reset Password',
                                          onPressed: () async {
                                            final updated = await showDialog<bool>(
                                              context: context,
                                              builder: (_) => ResetVendorPasswordDialog(vendor: v),
                                            );
                                            if (updated == true) _loadAllData();
                                          },
                                        ),
                                        Switch(
                                          value: !isBlocked,
                                          activeColor: const Color(0xFF047857),
                                          onChanged: (val) async {
                                            final newStatus = val ? 'Active' : 'Blocked';
                                            await SubVendorService.toggleVendorStatus(v.id, newStatus);
                                            _loadAllData();
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const Divider(height: 20),

                                // 6+ Aggregated Metrics Row (Canonical Live Aggregation)
                                () {
                                  final vendorMaterials = _allMaterials.where((m) => m.vendorId == v.id).toList();
                                  final vendorOutwards = _allOutwards.where((o) => o.vendorId == v.id).toList();
                                  final vendorPayouts = _allPayouts.where((p) => p.vendorId == v.id).toList();
                                  final vendorPayments = _allCustomerPayments.where((c) => c.vendorId == v.id).toList();
                                  final vendorRecoveries = _allGstRecoveries.where((g) => g.vendorId == v.id).toList();
                                  final extras = _vendorCentralExtras[v.id] ?? const <String, double>{};
                                  final cardSummary = VendorFinancialSummary.compute(
                                    vendorId: v.id,
                                    vendorCode: v.vendorCode,
                                    vendorName: v.name,
                                    assignments: vendorAssignments,
                                    allMaterials: vendorMaterials,
                                    allPayouts: vendorPayouts,
                                    customerPayments: vendorPayments,
                                    gstRecoveries: vendorRecoveries,
                                    materialOutwards: vendorOutwards,
                                    extraMaterialOutwardCost: extras['materialOutwardCost'] ?? 0.0,
                                    extraDirectVendorPayments: extras['directVendorPayments'] ?? 0.0,
                                    extraDirectAdvancesGiven: extras['directAdvancesGiven'] ?? 0.0,
                                    extraDirectAdvanceRefunds: extras['directAdvanceRefunds'] ?? 0.0,
                                  );
                                  final isPayable = cardSummary.netSettlementPayable >= 0;
                                  final issuedCounts = SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
                                    siteMaterials: vendorMaterials,
                                    materialOutwards: vendorOutwards,
                                    vendorId: v.id,
                                  );
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 16,
                                        runSpacing: 8,
                                        children: [
                                          _buildVendorCardKpi('Total Sites', '$totalSites Sites', Icons.layers, const Color(0xFF0D2B6F)),
                                          _buildVendorCardKpi('Installed Capacity', '${totalKw.toStringAsFixed(1)} kW', Icons.solar_power, const Color(0xFF0284C7)),
                                          _buildVendorCardKpi('Total Quotation', _currency.format(totalQuotation), Icons.receipt, const Color(0xFF1E3A8A)),
                                          _buildVendorCardKpi('Total Received', _currency.format(totalReceivable), Icons.payments, const Color(0xFF0D9488)),
                                          _buildVendorCardKpi('Loan Credited', _currency.format(totalLoanCredited), Icons.account_balance, const Color(0xFF047857)),
                                          _buildVendorCardKpi(
                                            'Combined Material',
                                            _currency.format(cardSummary.combinedMaterialCost),
                                            Icons.inventory_2,
                                            const Color(0xFF7C3AED),
                                          ),
                                          _buildVendorCardKpi(
                                            'Output GST Total',
                                            _currency.format(cardSummary.totalOutputGst),
                                            Icons.trending_up,
                                            const Color(0xFF7C3AED),
                                          ),
                                          _buildVendorCardKpi(
                                            'Input GST Total',
                                            _currency.format(cardSummary.totalCombinedInputGst),
                                            Icons.input,
                                            const Color(0xFF059669),
                                          ),
                                          _buildVendorCardKpi(
                                            'Net GST Payable',
                                            _currency.format(cardSummary.totalNetGstLiability),
                                            Icons.receipt_long,
                                            const Color(0xFFB45309),
                                          ),
                                          _buildVendorCardKpi(
                                            'Pending Amount',
                                            _currency.format(totalPending),
                                            Icons.hourglass_bottom,
                                            totalPending > 0 ? const Color(0xFFD97706) : Colors.grey,
                                          ),
                                          _buildVendorCardKpi(
                                            isPayable ? 'Net Due (Cr)' : 'Recoverable (Dr)',
                                            _currency.format(cardSummary.netSettlementPayable.abs()),
                                            Icons.account_balance_wallet,
                                            isPayable ? const Color(0xFF047857) : const Color(0xFFDC2626),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          const Text(
                                            'Issued Material (Till Today):',
                                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0D2B6F)),
                                          ),
                                          _buildVendorCardKpi('Solar Panels', SubVendorCumulativeMaterialCounts.formatQty(issuedCounts.solarPanels), Icons.solar_power_rounded, const Color(0xFF0284C7)),
                                          _buildVendorCardKpi('Inverters', SubVendorCumulativeMaterialCounts.formatQty(issuedCounts.inverters), Icons.electric_bolt_rounded, const Color(0xFF7C3AED)),
                                          _buildVendorCardKpi('ACDB / DCDB', SubVendorCumulativeMaterialCounts.formatQty(issuedCounts.acdbDcdb), Icons.electrical_services_rounded, const Color(0xFFD97706)),
                                          _buildVendorCardKpi('Cables', SubVendorCumulativeMaterialCounts.formatQty(issuedCounts.cables), Icons.cable_rounded, const Color(0xFF0D9488)),
                                          _buildVendorCardKpi('GI Structure', SubVendorCumulativeMaterialCounts.formatQty(issuedCounts.giStructure), Icons.foundation_rounded, const Color(0xFF475569)),
                                          _buildVendorCardKpi('Other Materials', SubVendorCumulativeMaterialCounts.formatQty(issuedCounts.otherMaterials), Icons.category_outlined, const Color(0xFF0D2B6F)),
                                        ],
                                      ),
                                    ],
                                  );
                                }(),
                                const SizedBox(height: 12),

                                // Click to Open Complete Dashboard Banner Button
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    ElevatedButton.icon(
                                      icon: const Icon(Icons.dashboard, size: 16),
                                      label: const Text('Open Complete Financial Dashboard →'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF0D2B6F),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                      ),
                                      onPressed: () async {
                                        await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => SubVendorCompleteFinancialDashboardScreen(
                                              vendor: v,
                                              isAdmin: true,
                                            ),
                                          ),
                                        );
                                        _loadAllData();
                                      },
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
      ),
    );
  }

  Widget _buildVendorCardKpi(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w500)),
              Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 2: SITE ASSIGNMENTS
  // ============================================================================

  Widget _buildAssignmentsTab() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          // Filter Row
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: _selectedVendorFilter,
                  decoration: const InputDecoration(
                    labelText: 'Filter by Sub-Vendor',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Sub-Vendors')),
                    ..._vendors.map((v) => DropdownMenuItem(value: v.id, child: Text('${v.name} (${v.vendorCode})'))),
                  ],
                  onChanged: (val) => setState(() => _selectedVendorFilter = val),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _assignmentStatusFilter,
                  decoration: const InputDecoration(
                    labelText: 'Filter by Status',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                    DropdownMenuItem(
                      value: 'UNISSUED',
                      child: Text(
                        'Material Not Issued (${_assignments.where((a) => a.status.toLowerCase() != 'cancelled' && !SubVendorFinancialEngine.hasSiteMaterialIssued(a, materials: _allMaterials, outwards: _allOutwards)).length})',
                      ),
                    ),
                    const DropdownMenuItem(value: 'Assigned', child: Text('Assigned')),
                    const DropdownMenuItem(value: 'In Progress', child: Text('In Progress')),
                    const DropdownMenuItem(value: 'Completed', child: Text('Completed')),
                    const DropdownMenuItem(value: 'Settled', child: Text('Settled')),
                    const DropdownMenuItem(value: 'Cancelled', child: Text('Unassigned / Cancelled')),
                  ],
                  onChanged: (val) => setState(() => _assignmentStatusFilter = val ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _filteredAssignments.isEmpty
                ? const Center(child: Text('No site assignments found.'))
                : ListView.builder(
                    itemCount: _filteredAssignments.length,
                    itemBuilder: (context, index) {
                      final a = _filteredAssignments[index];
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
                                  Row(
                                    children: [
                                      Text(
                                        a.customerName ?? 'Customer',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.blue.shade50,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text('CA: ${a.consumerNo ?? "-"}', style: const TextStyle(fontSize: 11)),
                                      ),
                                      if (a.status.toLowerCase() != 'cancelled' &&
                                          !SubVendorFinancialEngine.hasSiteMaterialIssued(
                                            a,
                                            materials: _allMaterials,
                                            outwards: _allOutwards,
                                          )) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: a.status.toLowerCase() == 'cancelled' ? Colors.red.shade50 : Colors.green.shade50,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: a.status.toLowerCase() == 'cancelled' ? Colors.red.shade200 : Colors.green.shade200,
                                      ),
                                    ),
                                    child: Text(
                                      a.status.toLowerCase() == 'cancelled'
                                          ? 'UNASSIGNED (${a.vendorName ?? "Sub-Vendor"})'
                                          : 'Vendor: ${a.vendorName ?? "Sub-Vendor"} (${a.vendorCode ?? ""})',
                                      style: TextStyle(
                                        color: a.status.toLowerCase() == 'cancelled' ? Colors.red.shade800 : Colors.green.shade900,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 16,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Tooltip(
                                    message: 'Click to Edit Capacity (kW) & Vendor Rate',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () async {
                                        final ok = await showEditSiteCapacityDialog(context, a);
                                        if (ok) _loadAllData();
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE0F2FE),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFF7DD3FC)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Capacity: ${a.siteCapacityKw} kW',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF0D2B6F),
                                                fontSize: 12.5,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            const Icon(Icons.edit, size: 13, color: Color(0xFF0284C7)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text('Vendor Rate: ${_currency.format(a.ratePerKw)}/kW'),
                                  Text('Vendor Charges: ${_currency.format(a.vendorCharges)}'),
                                  Text('Status: ${a.status}'),
                                  Text('Assigned: ${_dateFormat.format(a.assignedDate)}'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              // Customer Payment & Loan Lifecycle Overview Banner
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: a.isBankLoan ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: a.isBankLoan ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              a.isBankLoan ? Icons.account_balance : Icons.payments_outlined,
                                              size: 15,
                                              color: a.isBankLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              a.paymentType,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                                color: a.isBankLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                                              ),
                                            ),
                                            if (a.isBankLoan) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: a.loanStatus == 'Fully Credited' ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  'Loan: ${a.loanStatus}',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: a.loanStatus == 'Fully Credited' ? const Color(0xFF166534) : const Color(0xFF92400E),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Row(
                                          children: [
                                            Text(
                                              'Site Total: ${_currency.format(a.effectiveSiteAmount)}',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                            ),
                                            const SizedBox(width: 12),
                                            Text(
                                              'Received: ${_currency.format(a.effectiveReceivedAmount)}',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF047857)),
                                            ),
                                            const SizedBox(width: 12),
                                            Text(
                                              'Due: ${_currency.format(a.effectiveCustomerOutstanding)}',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.deepOrange),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    if (a.isBankLoan && (a.loanSanctionedAmount > 0 || a.totalLoanCredited > 0)) ...[
                                      const SizedBox(height: 6),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Bank: ${a.loanBankName ?? "Not specified"} ${a.loanApplicationId != null && a.loanApplicationId!.isNotEmpty ? "(${a.loanApplicationId})" : ""}',
                                            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                          ),
                                          Text(
                                            'Sanctioned: ${_currency.format(a.loanSanctionedAmount)} | Credited: ${_currency.format(a.totalLoanCredited)} | Pending: ${_currency.format(a.loanPendingCredit)}',
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF047857)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                      // Customer Payment / Bank Credit Button
                                      ElevatedButton.icon(
                                        icon: const Icon(Icons.add_card, size: 14),
                                        label: const Text('+ Payment / Credit'),
                                        style: ElevatedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor: const Color(0xFF047857),
                                          foregroundColor: Colors.white,
                                        ),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (_) => RecordCustomerPaymentDialog(assignment: a),
                                          );
                                          if (ok == true) _loadAllData();
                                        },
                                      ),
                                      // Customer Payment Ledger Dialog Button
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.receipt, size: 14),
                                        label: const Text('Ledger'),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          foregroundColor: const Color(0xFF0D2B6F),
                                        ),
                                        onPressed: () async {
                                          await showDialog(
                                            context: context,
                                            builder: (_) => SitePaymentLedgerDialog(assignment: a),
                                          );
                                          _loadAllData();
                                        },
                                      ),
                                      // Edit Quotation (App-Wide Sync)
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.edit_document, size: 14),
                                        label: const Text('Edit Quotation'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFF0D2B6F),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () async {
                                          final ok = await showEditSiteQuotationDialog(context, a);
                                          if (ok) _loadAllData();
                                        },
                                      ),
                                      // Configure Payment & Loan Settings Button
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.settings, size: 14),
                                        label: const Text('Config'),
                                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (_) => ConfigureSitePaymentDialog(assignment: a),
                                          );
                                          if (ok == true) _loadAllData();
                                        },
                                      ),
                                      // Final Settlement Calculator Dialog Button
                                      ElevatedButton.icon(
                                        icon: const Icon(Icons.calculate, size: 14),
                                        label: const Text('Settlement Calculator'),
                                        style: ElevatedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor: const Color(0xFF0D2B6F),
                                          foregroundColor: Colors.white,
                                        ),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (_) => SubVendorFinalSettlementCalculatorDialog(assignment: a),
                                          );
                                          if (ok == true) _loadAllData();
                                        },
                                      ),
                                      // Issue Material Button
                                      ElevatedButton.icon(
                                        icon: const Icon(Icons.arrow_upward, size: 14),
                                        label: const Text('Issue Material'),
                                        style: ElevatedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor: const Color(0xFF0D2B6F),
                                          foregroundColor: Colors.white,
                                        ),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (_) => IssueReturnMaterialDialog(assignment: a, transactionType: 'ISSUE'),
                                          );
                                          if (ok == true) _loadAllData();
                                        },
                                      ),
                                      // Return Material Button
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.arrow_downward, size: 14),
                                        label: const Text('Material Return'),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          foregroundColor: Colors.red.shade800,
                                        ),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (_) => IssueReturnMaterialDialog(assignment: a, transactionType: 'RETURN'),
                                          );
                                          if (ok == true) _loadAllData();
                                        },
                                      ),
                                      if (a.status.toLowerCase() != 'cancelled')
                                        OutlinedButton.icon(
                                          icon: const Icon(Icons.link_off, size: 14),
                                          label: const Text('Unassign Site'),
                                          style: OutlinedButton.styleFrom(
                                            visualDensity: VisualDensity.compact,
                                            foregroundColor: Colors.red.shade700,
                                          ),
                                          onPressed: () => _confirmUnassignSite(a),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Row(
                                    children: [
                                      // Details Dialog
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.receipt_long, size: 14),
                                        label: const Text('Site Financials'),
                                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                        onPressed: () {
                                          showDialog(
                                            context: context,
                                            builder: (_) => VendorSiteDetailDialog(assignment: a, isAdmin: true),
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 8),
                                      // Statement PDF
                                      IconButton(
                                        icon: const Icon(Icons.picture_as_pdf, color: Color(0xFF0D2B6F)),
                                        tooltip: 'Generate PDF Statement',
                                        onPressed: () async {
                                          final d = await SubVendorService.getSiteFinancialDetail(a);
                                          SubVendorPdfService.printOrShareSiteStatement(d);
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
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 3: MATERIAL TRACKING (UNIFIED SITE ISSUES + OUTWARDS + LEDGER)
  // ============================================================================

  Widget _buildMaterialTrackingTab() {
    final validVendorFilter = (_selectedVendorFilter != null &&
            _vendors.any((v) => v.id == _selectedVendorFilter))
        ? _selectedVendorFilter
        : null;
    final validSourceFilter = const {
      'All',
      'SITE',
      'OUTWARD',
      'OUTWARD_UNALLOCATED',
    }.contains(_materialSourceFilter)
        ? _materialSourceFilter
        : 'All';

    final vendorNameById = {for (final v in _vendors) v.id: v.name};
    final customerNameByAssignmentId = {
      for (final a in _assignments)
        a.id: '${a.customerName ?? "Site"}${a.consumerNo != null && a.consumerNo!.isNotEmpty ? " (${a.consumerNo})" : ""}',
    };

    final unified = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: _allMaterials,
      materialOutwards: _allOutwards,
      accountLedgerEntries: _allLedgerEntries,
      vendorNameById: vendorNameById,
      customerNameByAssignmentId: customerNameByAssignmentId,
      vendorIdFilter: validVendorFilter,
    );

    final q = _materialSearchQuery.trim().toLowerCase();
    final filteredEntries = unified.entries.where((e) {
      if (validSourceFilter == 'SITE' && !e.isSiteMaterial) return false;
      if (validSourceFilter == 'OUTWARD' && !e.isOutward) return false;
      if (validSourceFilter == 'OUTWARD_UNALLOCATED' &&
          !(e.isOutward &&
              (e.customerName == null || e.customerName!.isEmpty) &&
              (e.assignmentId == null || e.assignmentId!.isEmpty))) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.itemName.toLowerCase().contains(q) ||
          e.vendorName.toLowerCase().contains(q) ||
          (e.customerName ?? '').toLowerCase().contains(q) ||
          (e.referenceNo ?? '').toLowerCase().contains(q) ||
          (e.remarks ?? '').toLowerCase().contains(q);
    }).toList();

    final hasActiveFilter = validVendorFilter != null ||
        validSourceFilter != 'All' ||
        q.isNotEmpty;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Colors.blue.shade50,
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.info_outline, color: Color(0xFF0D2B6F), size: 20),
                    const SizedBox(width: 10),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620),
                        child: const Text(
                          'Unified Material Tracking: Combines Site Material Issues/Returns AND Material Outward Dispatches (OUT-...). Solar Panels & Inverters: 5% GST | BOS: 18% GST.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF1E3A8A)),
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.outbox_rounded, size: 16),
                      label: const Text('Material Outward Tracking'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0D2B6F),
                        side: const BorderSide(color: Color(0xFF0D2B6F)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      ),
                      onPressed: () => _tabController.animateTo(4),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Issue Material to Site'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D2B6F),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      ),
                      onPressed: _openQuickIssueDialog,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        // KPI Summary Strip + Filters
        SliverToBoxAdapter(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            color: Colors.white,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 760;
                final vendorDropdown = DropdownButtonFormField<String?>(
                  value: validVendorFilter,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Sub-Vendor',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All Sub-Vendors', overflow: TextOverflow.ellipsis),
                    ),
                    ..._vendors.map(
                      (v) => DropdownMenuItem(
                        value: v.id,
                        child: Text('${v.name} (${v.vendorCode})', overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() => _selectedVendorFilter = v),
                );
                final sourceDropdown = DropdownButtonFormField<String>(
                  value: validSourceFilter,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Material Source',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'All',
                      child: Text('All Sources (Site + Outward)', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'SITE',
                      child: Text('Site Issues & Returns', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'OUTWARD',
                      child: Text('Material Outwards (OUT-...)', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'OUTWARD_UNALLOCATED',
                      child: Text('Unallocated Outwards (Link Site)', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  onChanged: (v) => setState(() => _materialSourceFilter = v ?? 'All'),
                );
                final searchField = TextField(
                  decoration: InputDecoration(
                    hintText: 'Search Material Name, Outward No (OUT-...), Sub-Vendor, or Site...',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (v) => setState(() => _materialSearchQuery = v),
                );

                return Column(
                  children: [
                    if (isNarrow)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SizedBox(
                            width: (constraints.maxWidth - 8) / 2,
                            child: _metricSummaryCardBody(
                              'Combined Material Value',
                              _currency.format(unified.combinedMaterialTotal),
                              const Color(0xFF0D2B6F),
                              icon: Icons.inventory_2_outlined,
                              subtitle: '5%: ${_currency.format(unified.material5Total)} | 18%: ${_currency.format(unified.material18Total)}',
                            ),
                          ),
                          SizedBox(
                            width: (constraints.maxWidth - 8) / 2,
                            child: _metricSummaryCardBody(
                              'Site Material Issues (Net)',
                              _currency.format(unified.netSiteMaterialTotal),
                              const Color(0xFF047857),
                              icon: Icons.home_repair_service_outlined,
                              subtitle: '${unified.siteEntryCount} Site Entries',
                            ),
                          ),
                          SizedBox(
                            width: constraints.maxWidth,
                            child: _metricSummaryCardBody(
                              'Material Outward Dispatches',
                              _currency.format(unified.outwardTotal),
                              const Color(0xFFD97706),
                              icon: Icons.local_shipping_outlined,
                              subtitle: '${unified.outwardDispatchCount} Outward Dispatches',
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        children: [
                          _metricSummaryCard(
                            'Combined Material Value',
                            _currency.format(unified.combinedMaterialTotal),
                            const Color(0xFF0D2B6F),
                            icon: Icons.inventory_2_outlined,
                            subtitle: '5%: ${_currency.format(unified.material5Total)} | 18%: ${_currency.format(unified.material18Total)}',
                          ),
                          _metricSummaryCard(
                            'Site Material Issues (Net)',
                            _currency.format(unified.netSiteMaterialTotal),
                            const Color(0xFF047857),
                            icon: Icons.home_repair_service_outlined,
                            subtitle: '${unified.siteEntryCount} Site Entries',
                          ),
                          _metricSummaryCard(
                            'Material Outward Dispatches',
                            _currency.format(unified.outwardTotal),
                            const Color(0xFFD97706),
                            icon: Icons.local_shipping_outlined,
                            subtitle: '${unified.outwardDispatchCount} Outward Dispatches',
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (isNarrow) ...[
                      searchField,
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: vendorDropdown),
                          const SizedBox(width: 8),
                          Expanded(child: sourceDropdown),
                        ],
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(flex: 3, child: searchField),
                          const SizedBox(width: 10),
                          Expanded(flex: 2, child: vendorDropdown),
                          const SizedBox(width: 10),
                          Expanded(flex: 2, child: sourceDropdown),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: Divider(height: 1)),
        if (filteredEntries.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.inventory_2_outlined, size: 42, color: Colors.grey),
                    const SizedBox(height: 8),
                    Text(
                      hasActiveFilter
                          ? 'No material entries match the selected filter (${unified.entries.length} total available).'
                          : 'No material transactions recorded yet.',
                      style: const TextStyle(color: Colors.grey),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    if (hasActiveFilter)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.filter_alt_off, size: 16),
                        label: const Text('Reset Filters & Show All'),
                        onPressed: () {
                          setState(() {
                            _selectedVendorFilter = null;
                            _materialSourceFilter = 'All';
                            _materialSearchQuery = '';
                          });
                        },
                      )
                    else if (widget.debugVendors == null)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Reload Material Tracking'),
                        onPressed: _loadAllData,
                      ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.builder(
              itemCount: filteredEntries.length,
              itemBuilder: (context, i) {
                final e = filteredEntries[i];
                final isRet = e.isReturn;
                final isOut = e.isOutward;
                final hasLinkedSite =
                    (e.assignmentId != null && e.assignmentId!.isNotEmpty) ||
                    (e.customerName != null && e.customerName!.trim().isNotEmpty);
                final isUnlinkedOut = isOut && !hasLinkedSite;

                final Color iconBg = isRet
                    ? Colors.red.shade100
                    : (isUnlinkedOut ? Colors.amber.shade100 : Colors.green.shade100);
                final Color iconFg = isRet
                    ? Colors.red
                    : (isUnlinkedOut ? Colors.amber.shade800 : Colors.green.shade700);
                final IconData iconData = isRet
                    ? Icons.arrow_downward
                    : (isUnlinkedOut ? Icons.local_shipping_outlined : Icons.arrow_upward);

                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: isUnlinkedOut ? Colors.amber.shade200 : Colors.grey.shade300),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          backgroundColor: iconBg,
                          child: Icon(iconData, color: iconFg),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(e.itemName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: iconBg.withOpacity(0.75),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      isRet
                                          ? e.sourceLabel
                                          : (isUnlinkedOut ? e.sourceLabel : 'Site Material Issue'),
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: iconFg),
                                    ),
                                  ),
                                  if (e.referenceNo != null && e.referenceNo!.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: const Color(0xFFBFDBFE)),
                                      ),
                                      child: Text(
                                        'Ref: ${e.referenceNo}',
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F)),
                                      ),
                                    ),
                                  if (e.customerName != null && e.customerName!.isNotEmpty)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(4),
                                      onTap: (e.originalOutward != null ||
                                              e.originalSiteMaterial != null ||
                                              e.originalLedgerEntry != null)
                                          ? () => _linkMaterialTrackingEntryToSite(e)
                                          : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFECFDF5),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: const Color(0xFFA7F3D0)),
                                        ),
                                        child: Text(
                                          '📍 Site: ${e.customerName}',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF047857),
                                          ),
                                        ),
                                      ),
                                    )
                                  else if (e.isOutward)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(4),
                                      onTap: (e.originalOutward != null || e.originalLedgerEntry != null)
                                          ? () => _linkMaterialTrackingEntryToSite(e)
                                          : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFBEB),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: const Color(0xFFFDE68A)),
                                        ),
                                        child: const Text(
                                          '🏭 Unlinked — Click to Link Site',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFFB45309),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${e.quantity} ${e.unit} @ ${_currency.format(e.unitRate)} | GST ${e.gstRate.toStringAsFixed(0)}% (Taxable: ${_currency.format(e.taxableAmount)}) | Date: ${_dateFormat.format(e.transactionDate)}\nSub-Vendor: ${e.vendorName}${e.customerName != null ? " | Site: ${e.customerName}" : ""}${e.remarks != null && e.remarks!.isNotEmpty ? " | Note: ${e.remarks}" : ""}',
                                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${isRet ? "-" : ""}${_currency.format(e.totalAmount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isRet
                                    ? Colors.red.shade700
                                    : (isUnlinkedOut ? Colors.amber.shade900 : const Color(0xFF0D2B6F)),
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (e.originalSiteMaterial != null) ...[
                                  IconButton(
                                    icon: const Icon(Icons.edit_location_alt_outlined, size: 18, color: Color(0xFF0284C7)),
                                    tooltip: 'Change / Re-link Customer Site',
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    onPressed: () => _linkMaterialTrackingEntryToSite(e),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                    tooltip: 'Delete Site Material Entry',
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    onPressed: () async {
                                      final confirm = await showDialog<bool>(
                                        context: context,
                                        builder: (_) => AlertDialog(
                                          title: const Text('Delete Material Entry?'),
                                          content: const Text('This will dynamically adjust the site material cost.'),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
                                            ElevatedButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
                                          ],
                                        ),
                                      );
                                      if (confirm == true) {
                                        await SubVendorService.deleteMaterialTransaction(e.originalSiteMaterial!.id);
                                        _loadAllData();
                                      }
                                    },
                                  ),
                                ] else if (e.originalOutward != null) ...[
                                  if (!e.originalOutward!.isSiteAllocated)
                                    TextButton.icon(
                                      icon: const Icon(Icons.add_location_alt_outlined, size: 15),
                                      label: const Text('Link Site', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(0xFF0284C7),
                                        backgroundColor: const Color(0xFFE0F2FE),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      ),
                                      onPressed: () => _linkMaterialTrackingEntryToSite(e),
                                    )
                                  else
                                    IconButton(
                                      icon: const Icon(Icons.edit_location_alt_outlined, size: 18, color: Color(0xFF0284C7)),
                                      tooltip: 'Change / Unlink Customer Site',
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      padding: EdgeInsets.zero,
                                      onPressed: () => _linkMaterialTrackingEntryToSite(e),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.open_in_new, size: 18, color: Color(0xFF0D2B6F)),
                                    tooltip: 'Open in Material Outward Tab',
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    onPressed: () => _tabController.animateTo(4),
                                  ),
                                ] else if (e.originalLedgerEntry != null) ...[
                                  if (e.customerName == null || e.customerName!.isEmpty)
                                    TextButton.icon(
                                      icon: const Icon(Icons.add_location_alt_outlined, size: 15),
                                      label: const Text('Link Site', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(0xFF0284C7),
                                        backgroundColor: const Color(0xFFE0F2FE),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      ),
                                      onPressed: () => _linkMaterialTrackingEntryToSite(e),
                                    )
                                  else
                                    IconButton(
                                      icon: const Icon(Icons.edit_location_alt_outlined, size: 18, color: Color(0xFF0284C7)),
                                      tooltip: 'Change / Unlink Customer Site',
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      padding: EdgeInsets.zero,
                                      onPressed: () => _linkMaterialTrackingEntryToSite(e),
                                    ),
                                ],
                              ],
                            ),
                          ],
                        ),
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

  /// Links or re-links a Material Tracking entry (Outward, Site Material, or Ledger Outward) to a Customer Site.
  Future<void> _linkMaterialTrackingEntryToSite(UnifiedSubVendorMaterialEntry entry) async {
    final outward = entry.originalOutward;
    final siteMat = entry.originalSiteMaterial;
    final ledgerEntry = entry.originalLedgerEntry;
    if (outward == null && siteMat == null && ledgerEntry == null) return;

    String? feedback;
    final saved = await showLinkMaterialSiteDialog(
      context: context,
      title: outward != null
          ? 'Link Site — ${outward.outwardNumber}'
          : (ledgerEntry != null
              ? 'Link Site — ${ledgerEntry.referenceNumber.isNotEmpty ? ledgerEntry.referenceNumber : "Manual Outward"}'
              : 'Change Site — ${entry.itemName}'),
      subtitle: outward != null
          ? 'Outward: ${outward.outwardNumber} | ${entry.vendorName}'
          : (ledgerEntry != null
              ? 'Ledger Outward: ${ledgerEntry.referenceNumber} | ${entry.vendorName}'
              : 'Site Material: ${entry.itemName} (${entry.quantity} ${entry.unit}) | ${entry.vendorName}'),
      vendorId: entry.vendorId,
      vendors: _vendors,
      initialAssignments: _assignments,
      currentAssignmentId: outward?.assignmentId ?? siteMat?.assignmentId ?? entry.assignmentId,
      allowWarehouseUnallocated: outward != null || ledgerEntry != null,
      onConfirm: (picked) async {
        if (outward != null) {
          await SubVendorMaterialOutwardService.linkSiteToOutward(
            outwardId: outward.id,
            assignment: picked,
            existingOutward: outward,
          );
          feedback = picked != null
              ? 'Linked ${outward.outwardNumber} to Site: ${picked.customerName ?? picked.id}'
              : 'Moved ${outward.outwardNumber} back to Warehouse (Unallocated)';
        } else if (siteMat != null && picked != null) {
          await SubVendorService.relinkMaterialTransactionSite(
            txId: siteMat.id,
            assignment: picked,
          );
          feedback = 'Re-linked "${entry.itemName}" to Site: ${picked.customerName ?? picked.id}';
        } else if (ledgerEntry != null) {
          await SubVendorAccountLedgerService.linkSiteToLedgerOutward(
            entry: ledgerEntry,
            assignment: picked,
          );
          feedback = picked != null
              ? 'Linked ledger outward ${ledgerEntry.referenceNumber} to Site: ${picked.customerName ?? picked.id}'
              : 'Unlinked ledger outward ${ledgerEntry.referenceNumber} back to Warehouse';
        }
      },
    );

    if (saved && mounted) {
      await _loadAllData();
      if (mounted && feedback != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(feedback!), backgroundColor: const Color(0xFF047857)),
        );
      }
    }
  }

  // ============================================================================
  // TAB 4: CUSTOMER PAYMENTS & BANK LOAN DISBURSEMENT TRACKING
  // ============================================================================

  Widget _buildCustomerPaymentsTab() {
    final receivables = SubVendorFinancialEngine.computeCustomerReceivables(
      assignments: _assignments,
      customerPayments: _allCustomerPayments,
      marginReceipts: _allMarginReceipts,
      vendorId: _selectedVendorFilter,
    );

    final filtered = _allCustomerPayments.where((p) {
      final matchesVendor = _selectedVendorFilter == null || p.vendorId == _selectedVendorFilter;
      final matchesCat = _customerPaymentCategoryFilter == 'All' ||
          p.paymentType == _customerPaymentCategoryFilter ||
          SubVendorCustomerReceivablesSummary.classifyPayment(
                p,
                site: _assignments.where((a) => a.id == p.assignmentId).firstOrNull,
              ).category.code ==
              _customerPaymentCategoryFilter;
      final q = _customerPaymentSearchQuery.toLowerCase();
      final matchesSearch = q.isEmpty ||
          (p.customerName ?? '').toLowerCase().contains(q) ||
          (p.consumerNo ?? '').toLowerCase().contains(q) ||
          (p.referenceNumber ?? '').toLowerCase().contains(q) ||
          (p.bankName ?? '').toLowerCase().contains(q) ||
          (p.vendorName ?? '').toLowerCase().contains(q);
      return matchesVendor && matchesCat && matchesSearch;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 5 Separate Clickable Customer Receivables Cards (Unified Engine)
          LayoutBuilder(
            builder: (context, constraints) {
              final cards = [
                _adminReceivableSummaryCard(
                  title: 'Total Receivables',
                  primaryValue: _currency.format(receivables.totalPendingAmount),
                  total: receivables.totalReceivablesContractValue,
                  received: receivables.totalAmountReceived,
                  pending: receivables.totalPendingAmount,
                  extraLabel: 'Overdue: ${_currency.format(receivables.totalOverdueAmount)}',
                  accent: const Color(0xFF0D2B6F),
                  icon: Icons.account_balance_wallet,
                  onTap: () => _showAdminCustomerReceivablesDialog(receivables, initialCategory: null),
                ),
                _adminReceivableSummaryCard(
                  title: 'Margin Receipt',
                  primaryValue: _currency.format(receivables.marginReceipt.pendingAmount),
                  total: receivables.marginReceipt.totalAmount,
                  received: receivables.marginReceipt.receivedAmount,
                  pending: receivables.marginReceipt.pendingAmount,
                  accent: const Color(0xFF7C3AED),
                  icon: Icons.receipt_long,
                  onTap: () => _showAdminCustomerReceivablesDialog(
                    receivables,
                    initialCategory: CustomerReceivableCategory.marginReceipt,
                  ),
                ),
                _adminReceivableSummaryCard(
                  title: 'Customer Cash',
                  primaryValue: _currency.format(receivables.customerCash.pendingAmount),
                  total: receivables.customerCash.totalAmount,
                  received: receivables.customerCash.receivedAmount,
                  pending: receivables.customerCash.pendingAmount,
                  accent: const Color(0xFF059669),
                  icon: Icons.payments,
                  onTap: () => _showAdminCustomerReceivablesDialog(
                    receivables,
                    initialCategory: CustomerReceivableCategory.customerCash,
                  ),
                ),
                _adminReceivableSummaryCard(
                  title: 'Loan Account',
                  primaryValue: _currency.format(receivables.loanAccount.pendingAmount),
                  total: receivables.loanAccount.totalAmount,
                  received: receivables.loanAccount.receivedAmount,
                  pending: receivables.loanAccount.pendingAmount,
                  receivedLabel: 'Disbursed',
                  accent: const Color(0xFF1D4ED8),
                  icon: Icons.account_balance,
                  onTap: () => _showAdminCustomerReceivablesDialog(
                    receivables,
                    initialCategory: CustomerReceivableCategory.loanAccount,
                  ),
                ),
                _adminReceivableSummaryCard(
                  title: 'Other Receivables',
                  primaryValue: _currency.format(receivables.otherReceivables.pendingAmount),
                  total: receivables.otherReceivables.totalAmount,
                  received: receivables.otherReceivables.receivedAmount,
                  pending: receivables.otherReceivables.pendingAmount,
                  accent: const Color(0xFFD97706),
                  icon: Icons.add_card,
                  onTap: () => _showAdminCustomerReceivablesDialog(
                    receivables,
                    initialCategory: CustomerReceivableCategory.otherReceivable,
                  ),
                ),
              ];
              if (constraints.maxWidth >= 980) {
                return Row(
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              }
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: cards
                    .map((c) => SizedBox(width: 240, child: c))
                    .toList(),
              );
            },
          ),
          if (receivables.flaggedForAdminReviewCount > 0) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () => _showAdminCustomerReceivablesDialog(
                receivables,
                initialCategory: CustomerReceivableCategory.unclassified,
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFB45309)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${receivables.flaggedForAdminReviewCount} payment record(s) require Admin review to identify their receivable category.',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                      ),
                    ),
                    const Text('Inspect Flagged ›', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF92400E))),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Search, Filter & Quick Action Row
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search by Customer, CA No, Bank, or UTR / Txn ID...',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (val) => setState(() => _customerPaymentSearchQuery = val),
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  value: _selectedVendorFilter,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Sub-Vendor',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Sub-Vendors', overflow: TextOverflow.ellipsis)),
                    ..._vendors.map(
                      (v) => DropdownMenuItem(
                        value: v.id,
                        child: Text('${v.name} (${v.vendorCode})', overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() => _selectedVendorFilter = v),
                ),
              ),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<String>(
                  value: _customerPaymentCategoryFilter,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Category',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Categories', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'MARGIN_RECEIPT', child: Text('Margin Receipt', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'CUSTOMER_CASH', child: Text('Customer Cash', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'LOAN_ACCOUNT', child: Text('Loan Account', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'OTHER_RECEIVABLE', child: Text('Other Receivables', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'UNCLASSIFIED', child: Text('Needs Admin Review', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'CASH', child: Text('All Cash Entries', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'BANK_LOAN', child: Text('All Bank Loan Entries', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _customerPaymentCategoryFilter = v ?? 'All'),
                ),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Record Payment / Credit'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _openQuickRecordPaymentDialog,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.file_download, size: 16),
                label: const Text('Export CSV'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => _exportPaymentsCsv(filtered),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.calculate, size: 16),
                label: const Text('Settlement Calculator'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _openQuickSettlementCalculatorDialog,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Table / List of Payments
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.account_balance_wallet_outlined, size: 48, color: Colors.grey.shade400),
                        const SizedBox(height: 8),
                        const Text('No customer payments or bank loan credits found.'),
                        const SizedBox(height: 6),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('Record Payment / Loan Credit'),
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D2B6F), foregroundColor: Colors.white),
                          onPressed: _openQuickRecordPaymentDialog,
                        ),
                      ],
                    ),
                  )
                : Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final p = filtered[idx];
                        final isLoan = p.isLoan;
                        return ListTile(
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: isLoan ? const Color(0xFFD1FAE5) : const Color(0xFFE0E7FF),
                            child: Icon(
                              isLoan ? Icons.account_balance : Icons.payments,
                              size: 18,
                              color: isLoan ? const Color(0xFF047857) : const Color(0xFF4338CA),
                            ),
                          ),
                          title: Row(
                            children: [
                              Text(p.customerName ?? 'Customer', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text('CA: ${p.consumerNo ?? "-"}', style: const TextStyle(fontSize: 11)),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isLoan ? const Color(0xFFDCFCE7) : const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  isLoan ? 'BANK LOAN' : 'CASH (${p.paymentStage})',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isLoan ? const Color(0xFF166534) : const Color(0xFF3730A3),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Wrap(
                              spacing: 14,
                              children: [
                                Text('Date: ${_dateFormat.format(p.paymentDate)}'),
                                Text('Vendor: ${p.vendorCode ?? "VND"} - ${p.vendorName ?? "Sub-Vendor"}'),
                                if (p.referenceNumber != null && p.referenceNumber!.isNotEmpty)
                                  Text('UTR / Txn: ${p.referenceNumber}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                if (p.bankName != null && p.bankName!.isNotEmpty)
                                  Text('Bank: ${p.bankName}'),
                                if (p.remarks != null && p.remarks!.isNotEmpty)
                                  Text('Remarks: ${p.remarks}'),
                              ],
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _currency.format(p.amount),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: isLoan ? const Color(0xFF047857) : const Color(0xFF0D2B6F),
                                ),
                              ),
                              const SizedBox(width: 12),
                              // Ledger button
                              IconButton(
                                icon: const Icon(Icons.receipt_long, color: Color(0xFF0D2B6F)),
                                tooltip: 'View Customer Ledger',
                                onPressed: () {
                                  final match = _assignments.firstWhere(
                                    (a) => a.id == p.assignmentId,
                                    orElse: () => _assignments.first,
                                  );
                                  showDialog(
                                    context: context,
                                    builder: (_) => SitePaymentLedgerDialog(assignment: match),
                                  ).then((_) => _loadAllData());
                                },
                              ),
                              // Settlement Calculator button
                              IconButton(
                                icon: const Icon(Icons.calculate, color: Color(0xFF2563EB)),
                                tooltip: 'Sub-Vendor Settlement Calculator',
                                onPressed: () {
                                  final match = _assignments.firstWhere(
                                    (a) => a.id == p.assignmentId,
                                    orElse: () => _assignments.first,
                                  );
                                  showDialog(
                                    context: context,
                                    builder: (_) => SubVendorFinalSettlementCalculatorDialog(assignment: match),
                                  ).then((_) => _loadAllData());
                                },
                              ),
                              // Delete button
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red),
                                tooltip: 'Delete Payment Record',
                                onPressed: () => _handleDeleteCustomerPayment(p.id),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openQuickRecordPaymentDialog() async {
    if (_assignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please assign at least one site first.')),
      );
      return;
    }

    VendorSiteAssignment? selected = _assignments.first;
    final pickedAssignment = await showDialog<VendorSiteAssignment>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDlgState) {
            return AlertDialog(
              title: const Text('Select Site for Payment Entry'),
              content: SizedBox(
                width: 480,
                child: DropdownButtonFormField<VendorSiteAssignment>(
                  value: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Customer Site',
                    border: OutlineInputBorder(),
                  ),
                  items: _assignments.map((a) {
                    return DropdownMenuItem(
                      value: a,
                      child: Text('${a.customerName ?? "Customer"} (CA: ${a.consumerNo ?? "-"}) - ${a.vendorName ?? "Vendor"}'),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setDlgState(() => selected = val);
                  },
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
                  onPressed: () => Navigator.of(ctx).pop(selected),
                  child: const Text('Continue'),
                ),
              ],
            );
          },
        );
      },
    );

    if (pickedAssignment == null) return;

    final recorded = await showDialog<bool>(
      context: context,
      builder: (_) => RecordCustomerPaymentDialog(assignment: pickedAssignment),
    );
    if (recorded == true) _loadAllData();
  }

  Future<void> _handleDeleteCustomerPayment(String paymentId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Payment Record?'),
        content: const Text('Are you sure you want to delete this payment record? Recalculation will happen automatically.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await SubVendorService.deleteCustomerPayment(paymentId);
      _loadAllData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment record deleted successfully.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete payment: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _openQuickSettlementCalculatorDialog() {
    if (_assignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No site assignments found to calculate settlement.')),
      );
      return;
    }

    if (_assignments.length == 1) {
      showDialog(
        context: context,
        builder: (_) => SubVendorFinalSettlementCalculatorDialog(assignment: _assignments.first),
      ).then((_) => _loadAllData());
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.calculate, color: Color(0xFF0D2B6F)),
            SizedBox(width: 8),
            Text('Select Site for Settlement Calculation'),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _assignments.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final a = _assignments[i];
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFE0F2FE),
                  child: Text('${a.siteCapacityKw.toStringAsFixed(0)}k',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F))),
                ),
                title: Text(a.customerName ?? 'Customer', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Vendor: ${a.vendorName ?? "Sub-Vendor"} (${a.vendorCode ?? "VND"}) | CA: ${a.consumerNo ?? "-"}'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showDialog(
                    context: context,
                    builder: (_) => SubVendorFinalSettlementCalculatorDialog(assignment: a),
                  ).then((_) => _loadAllData());
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
        ],
      ),
    );
  }

  Future<void> _exportPaymentsCsv(List<VendorCustomerPayment> payments) async {
    try {
      final rows = <List<dynamic>>[];
      rows.add([
        'Payment ID',
        'Date',
        'Customer Name',
        'Consumer No',
        'Sub-Vendor Code',
        'Sub-Vendor Name',
        'Category',
        'Stage',
        'Amount (INR)',
        'Mode',
        'UTR / Txn ID',
        'Bank Name',
        'Loan App ID',
        'Status',
        'Remarks',
      ]);
      for (final p in payments) {
        rows.add([
          p.id,
          _dateFormat.format(p.paymentDate),
          p.customerName ?? '',
          p.consumerNo ?? '',
          p.vendorCode ?? '',
          p.vendorName ?? '',
          p.paymentType,
          p.paymentStage,
          p.amount,
          p.paymentMode,
          p.referenceNumber ?? '',
          p.bankName ?? '',
          p.loanApplicationId ?? '',
          p.status,
          p.remarks ?? '',
        ]);
      }
      final csvString = const ListToCsvConverter().convert(rows);
      final bytes = utf8.encode(csvString);
      final fileName = 'siya_customer_payments_${DateTime.now().millisecondsSinceEpoch}.csv';

      final result = await saveFileUniversal(
        dialogTitle: 'Export Payments as CSV',
        fileName: fileName,
        bytes: Uint8List.fromList(bytes),
      );

      if (result != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported CSV successfully: $fileName'), backgroundColor: const Color(0xFF047857)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to export CSV: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _metricSummaryCard(String title, String value, Color color, {IconData? icon, String? subtitle}) {
    return Expanded(
      child: _metricSummaryCardBody(title, value, color, icon: icon, subtitle: subtitle),
    );
  }

  Widget _metricSummaryCardBody(String title, String value, Color color, {IconData? icon, String? subtitle}) {
    return Card(
      color: color.withOpacity(0.07),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: color.withOpacity(0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (icon != null) Icon(icon, size: 18, color: color),
              ],
            ),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
            ],
          ],
        ),
      ),
    );
  }

  // ============================================================================
  // TAB 5: FINANCIAL SUMMARIES MATRIX
  // ============================================================================

  Widget _buildFinancialSummariesTab() {
    if (_vendors.isEmpty) return const Center(child: Text('No vendors registered yet.'));

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _vendors.length,
      itemBuilder: (context, index) {
        final v = _vendors[index];
        final vendorAssignments = _assignments.where((a) => a.vendorId == v.id).toList();
        final vendorMaterials = _allMaterials.where((m) => m.vendorId == v.id).toList();
        final vendorOutwards = _allOutwards.where((o) => o.vendorId == v.id).toList();
        final vendorPayouts = _allPayouts.where((p) => p.vendorId == v.id).toList();
        final vendorPayments = _allCustomerPayments.where((c) => c.vendorId == v.id).toList();
        final vendorGstRecoveries = _allGstRecoveries.where((g) => g.vendorId == v.id).toList();
        final extras = _vendorCentralExtras[v.id] ?? const <String, double>{};

        final summary = VendorFinancialSummary.compute(
          vendorId: v.id,
          vendorCode: v.vendorCode,
          vendorName: v.name,
          assignments: vendorAssignments,
          allMaterials: vendorMaterials,
          allPayouts: vendorPayouts,
          customerPayments: vendorPayments,
          gstRecoveries: vendorGstRecoveries,
          materialOutwards: vendorOutwards,
          extraMaterialOutwardCost: extras['materialOutwardCost'] ?? 0.0,
          extraDirectVendorPayments: extras['directVendorPayments'] ?? 0.0,
          extraDirectAdvancesGiven: extras['directAdvancesGiven'] ?? 0.0,
          extraDirectAdvanceRefunds: extras['directAdvanceRefunds'] ?? 0.0,
        );

        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: Colors.grey.shade300),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xFF0D2B6F),
                          child: Icon(Icons.business, size: 18, color: Colors.white),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            v.name,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('(${v.vendorCode})', style: const TextStyle(color: Colors.grey)),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          icon: const Icon(Icons.calculate, size: 14),
                          label: const Text('Settlement Calculator'),
                          style: ElevatedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: const Color(0xFF2563EB),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {
                            final activeSites = SubVendorFinancialEngine.filterActiveAssignments(
                              vendorAssignments,
                              vendorId: v.id,
                            );
                            if (activeSites.isNotEmpty) {
                              showDialog(
                                context: context,
                                builder: (_) => SubVendorFinalSettlementCalculatorDialog(assignment: activeSites.first),
                              ).then((_) => _loadAllData());
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('No active sites assigned to this sub-vendor yet.')),
                              );
                            }
                          },
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.picture_as_pdf, size: 14),
                          label: const Text('Export Statement'),
                          style: ElevatedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: const Color(0xFF0D2B6F),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => SubVendorPdfService.printOrShareVendorOverallStatement(summary, vendor: v),
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.account_balance, size: 14),
                          label: const Text('Bank Master Ledger'),
                          style: ElevatedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: const Color(0xFF0D2B6F),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {
                            showDialog(
                              context: context,
                              builder: (_) => SubVendorFullLedgerDialog(vendor: v),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                const Divider(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _sumBox('Sites', '${summary.totalAssignedSites} (${summary.completedSites} Done)'),
                    _sumBox('Capacity', '${summary.totalCapacityKw} kW'),
                    _sumBox('Collection', _currency.format(summary.effectiveTotalCollection)),
                    _sumBox('Material Cost', '- ${_currency.format(summary.combinedMaterialCost)}'),
                    if (summary.totalDirectVendorPayments > 0)
                      _sumBox('Direct Paid', '+ ${_currency.format(summary.totalDirectVendorPayments)}'),
                    if (summary.totalDirectAdvanceRefunds > 0)
                      _sumBox('Adv. Refund', '+ ${_currency.format(summary.totalDirectAdvanceRefunds)}'),
                    _sumBox('SIYA Fee', '- ${_currency.format(summary.totalVendorCharges)}'),
                    if (summary.totalOtherExpenses > 0)
                      _sumBox('Expenses', '- ${_currency.format(summary.totalOtherExpenses)}'),
                    _sumBox('Output GST Total', _currency.format(summary.totalOutputGst)),
                    _sumBox('Input GST Total', '- ${_currency.format(summary.totalCombinedInputGst)}'),
                    _sumBox('Net GST', '- ${_currency.format(summary.totalNetGstLiability)}'),
                    if (summary.totalApprovedGstRecovery > 0)
                      _sumBox('GST Recov', '- ${_currency.format(summary.totalApprovedGstRecovery)}'),
                    if (summary.combinedPaidAndAdvances > 0)
                      _sumBox('Paid / Adv', '- ${_currency.format(summary.combinedPaidAndAdvances)}'),
                    _sumBox(
                      summary.netSettlementPayable >= 0 ? 'Net Due (Cr)' : 'Recoverable (Dr)',
                      _currency.format(summary.netSettlementPayable.abs()),
                      isHighlight: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sumBox(String label, String value, {bool isHighlight = false}) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 135),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isHighlight ? const Color(0xFFE0F2FE) : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: isHighlight ? const Color(0xFF0D2B6F) : Colors.grey.shade300),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: isHighlight ? const Color(0xFF0D2B6F) : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetupRequiredBanner() {
    final isMissingTables = _errorMessage != null &&
        (_errorMessage!.contains('PGRST205') || _errorMessage!.contains('sub_vendors'));
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        children: [
          Icon(isMissingTables ? Icons.warning_amber_rounded : Icons.error_outline,
              color: const Color(0xFFDC2626), size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isMissingTables
                      ? 'Database Setup Required (Migration Pending)'
                      : 'Error Loading Sub-Vendor Data',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF991B1B)),
                ),
                const SizedBox(height: 2),
                Text(
                  isMissingTables
                      ? 'The sub_vendors tables have not been created in Supabase yet. Please apply migration 20261108000036_sub_vendor_management_module.sql in Supabase SQL Editor.'
                      : (_errorMessage ?? ''),
                  style: const TextStyle(fontSize: 12, color: Color(0xFF7F1D1D)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isMissingTables)
            ElevatedButton.icon(
              onPressed: _showMigrationSqlHelpDialog,
              icon: const Icon(Icons.terminal, size: 15),
              label: const Text('Setup Guide'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            )
          else
            ElevatedButton.icon(
              onPressed: _loadAllData,
              icon: const Icon(Icons.refresh, size: 15),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D2B6F),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
        ],
      ),
    );
  }

  void _showMigrationSqlHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.terminal, color: Color(0xFF0D2B6F)),
            SizedBox(width: 8),
            Text('Supabase Database Setup Required'),
          ],
        ),
        content: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'To activate the Sub-Vendor and Customer Payment/Bank Loan modules, apply the database migrations in your Supabase project (Project: unueboqvasadiuvgcvvh):',
                style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const SelectableText(
                  '1. Open Supabase Dashboard SQL Editor:\n'
                  '   https://supabase.com/dashboard/project/unueboqvasadiuvgcvvh/sql/new\n\n'
                  '2. Core Sub-Vendor Module Migration:\n'
                  '   supabase/migrations/20261108000036_sub_vendor_management_module.sql\n\n'
                  '3. Customer Payments & Bank Loan Tracking Migration:\n'
                  '   supabase/migrations/20261108000037_sub_vendor_customer_payments.sql\n\n'
                  '4. Final Settlement & Payout Calculator Migration:\n'
                  '   supabase/migrations/20261108000038_sub_vendor_settlement_calculator.sql\n\n'
                  '5. Paste the SQL contents into the Supabase SQL Editor and click "RUN".\n\n'
                  '6. After successful run, return here and click "Refresh All".',
                  style: TextStyle(color: Color(0xFF38BDF8), fontFamily: 'monospace', fontSize: 12, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Refresh All Data'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0D2B6F)),
            onPressed: () {
              Navigator.pop(ctx);
              _loadAllData();
            },
          ),
        ],
      ),
    );
  }

  void _openQuickIssueDialog() async {
    if (_assignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please assign at least one site to a sub-vendor before issuing materials.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    VendorSiteAssignment? selected = _assignments.first;
    final confirmed = await showDialog<VendorSiteAssignment>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.inventory, color: Color(0xFF0D2B6F)),
              SizedBox(width: 8),
              Text('Select Site to Issue Material'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Select the customer site assigned to a sub-vendor:', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 12),
              DropdownButtonFormField<VendorSiteAssignment>(
                value: selected,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Assigned Site', border: OutlineInputBorder()),
                items: _assignments.map((a) {
                  return DropdownMenuItem(
                    value: a,
                    child: Text(
                      '${a.customerName ?? "Customer"} (${a.siteCapacityKw} kW) - ${a.vendorName ?? "Vendor"}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => selected = val);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, selected),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D2B6F), foregroundColor: Colors.white),
              child: const Text('Continue to Issue'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != null && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => IssueReturnMaterialDialog(assignment: confirmed, transactionType: 'ISSUE'),
      );
      if (ok == true) _loadAllData();
    }
  }

  Future<void> _showSendNotificationDialog() async {
    SubVendor? selectedVendor;
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    String category = 'ADMIN_NOTICE';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.campaign_outlined, color: Color(0xFF0D2B6F)),
              SizedBox(width: 8),
              Text('Send Sub-Vendor Notification'),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<SubVendor?>(
                  value: selectedVendor,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Recipient Sub-Vendor', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<SubVendor?>(value: null, child: Text('All Active Sub-Vendors (Broadcast)')),
                    ..._vendors.map((v) => DropdownMenuItem<SubVendor?>(
                          value: v,
                          child: Text('${v.name} (${v.vendorCode})'),
                        )),
                  ],
                  onChanged: (v) => setDlgState(() => selectedVendor = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Notice Type', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'ADMIN_NOTICE', child: Text('Important Notice')),
                    DropdownMenuItem(value: 'STATEMENT_AVAILABLE', child: Text('Account Statement Available')),
                  ],
                  onChanged: (v) => setDlgState(() => category = v ?? 'ADMIN_NOTICE'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: msgCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message *', border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D2B6F), foregroundColor: Colors.white),
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty || msgCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx);
                try {
                  final count = await SubVendorPortalService.sendNotification(
                    vendorId: selectedVendor?.id,
                    category: category,
                    title: titleCtrl.text.trim(),
                    message: msgCtrl.text.trim(),
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Notification sent ($count recipient(s)).'), backgroundColor: Colors.green),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Failed to send notice: $e'), backgroundColor: Colors.red),
                    );
                  }
                }
              },
              child: const Text('Send Notice'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQueriesInboxDialog() async {
    String statusFilter = 'All';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.support_agent, color: Color(0xFF0D2B6F)),
              SizedBox(width: 8),
              Text('Sub-Vendor Disputes & Queries'),
            ],
          ),
          content: SizedBox(
            width: 720,
            height: 480,
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('Status Filter: ', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(width: 8),
                    for (final st in const ['All', 'Open', 'In Review', 'Resolved'])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(st),
                          selected: statusFilter == st,
                          onSelected: (_) => setDlgState(() => statusFilter = st),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: FutureBuilder<List<SubVendorQuery>>(
                    future: SubVendorPortalService.fetchQueries(),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final queries = (snap.data ?? [])
                          .where((q) => statusFilter == 'All' || q.status == statusFilter)
                          .toList();
                      if (queries.isEmpty) {
                        return const Center(child: Text('No queries found.'));
                      }
                      return ListView.builder(
                        itemCount: queries.length,
                        itemBuilder: (context, i) {
                          final q = queries[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              title: Text('${q.queryNumber} — ${q.subject}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                '${q.vendorName} • ${q.category}${q.referenceNumber != null ? ' • Ref: ${q.referenceNumber}' : ''}\n${q.description}',
                              ),
                              isThreeLine: true,
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Chip(label: Text(q.status, style: const TextStyle(fontSize: 11))),
                                ],
                              ),
                              onTap: () => _showRespondToQueryDialog(q, () => setDlgState(() {})),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      ),
    );
  }

  Future<void> _showRespondToQueryDialog(SubVendorQuery query, VoidCallback refreshParent) async {
    String selectedStatus = query.status == 'Open' ? 'In Review' : query.status;
    final replyCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('${query.queryNumber} — ${query.vendorName}'),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(query.subject, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 6),
                  Text('Category: ${query.category}${query.referenceNumber != null ? ' | Ref: ${query.referenceNumber}' : ''}'),
                  const Divider(),
                  ...query.messages.map((m) => Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: m.senderRole == 'admin' ? const Color(0xFFEFF6FF) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${m.senderName} (${m.senderRole.toUpperCase()})', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text(m.message, style: const TextStyle(fontSize: 12.5)),
                          ],
                        ),
                      )),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedStatus,
                    decoration: const InputDecoration(labelText: 'Update Status', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'Open', child: Text('Open')),
                      DropdownMenuItem(value: 'In Review', child: Text('In Review')),
                      DropdownMenuItem(value: 'Resolved', child: Text('Resolved')),
                    ],
                    onChanged: (v) => setDlgState(() => selectedStatus = v ?? selectedStatus),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: replyCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Admin Response', border: OutlineInputBorder()),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0D2B6F), foregroundColor: Colors.white),
              onPressed: () async {
                Navigator.pop(ctx);
                await SubVendorPortalService.adminRespondToQuery(
                  queryId: query.id,
                  status: selectedStatus,
                  responseMessage: replyCtrl.text.trim(),
                );
                refreshParent();
              },
              child: const Text('Save Response'),
            ),
          ],
        ),
      ),
    );
  }

  void _openCalculationReconciliationScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubVendorCalculationReconciliationScreen(
          preloadedVendors: widget.debugVendors,
          preloadedAssignments: widget.debugAssignments,
          preloadedMaterials: widget.debugMaterials,
          preloadedOutwards: widget.debugOutwards,
          preloadedPayouts: widget.debugPayouts,
          preloadedCustomerPayments: widget.debugCustomerPayments,
          preloadedGstRecoveries: widget.debugGstRecoveries,
          preloadedLedgerEntries: widget.debugVendors != null ? _allLedgerEntries : null,
          initialVendorId: _selectedVendorFilter,
        ),
      ),
    );
  }

  Future<void> _confirmUnassignSite(VendorSiteAssignment a) async {
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.link_off, color: Colors.red.shade700),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Unassign Site: ${a.customerName ?? 'Customer'}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Form(
          key: formKey,
          child: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unassign CA ${a.consumerNo ?? '-'} from ${a.vendorName ?? 'Sub-Vendor'}? '
                  'The site will be removed from this Sub-Vendor\'s active My Sites while keeping financial & audit history intact.',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Unassignment Reason (Required for Audit) *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Please enter a reason' : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Back'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(ctx).pop(true);
            },
            child: const Text('Confirm Unassign'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed != true) return;

    try {
      await SubVendorService.unassignSite(assignment: a, reason: reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Site "${a.customerName ?? a.consumerNo}" unassigned with audit trail.'),
          backgroundColor: const Color(0xFF047857),
        ),
      );
      await _loadAllData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to unassign site: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _showAuditHistoryDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.history_edu, color: Color(0xFF0D2B6F)),
            SizedBox(width: 8),
            Text('Permanent Financial Audit History'),
          ],
        ),
        content: SizedBox(
          width: 740,
          height: 460,
          child: FutureBuilder<List<SubVendorTransactionAudit>>(
            future: SubVendorPortalService.fetchTransactionAudits(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final audits = snap.data ?? [];
              if (audits.isEmpty) {
                return const Center(child: Text('No audit history logs found yet.'));
              }
              return ListView.builder(
                itemCount: audits.length,
                itemBuilder: (context, i) {
                  final a = audits[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Chip(label: Text(a.action, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
                      title: Text('${a.entityType} • ${a.referenceNumber ?? a.entityId}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text(
                        '${a.reason ?? 'Recorded'} • ${DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal())}'
                        '${a.previousValues != null ? '\nPrev snapshot preserved' : ''}',
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Widget _adminReceivableSummaryCard({
    required String title,
    required String primaryValue,
    required double total,
    required double received,
    required double pending,
    String receivedLabel = 'Received',
    String? extraLabel,
    required Color accent,
    required IconData icon,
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
            border: Border.all(color: accent.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 15, color: accent),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: accent),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Icons.open_in_new, size: 13, color: accent),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                primaryValue,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: pending > 0.01 ? accent : const Color(0xFF059669)),
              ),
              const SizedBox(height: 4),
              Text(
                'Total: ${_currency.format(total)}',
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569)),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '$receivedLabel: ${_currency.format(received)}',
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF059669), fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Pending: ${_currency.format(pending)}',
                style: TextStyle(fontSize: 10.5, color: pending > 0.01 ? const Color(0xFFDC2626) : const Color(0xFF059669), fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
              if (extraLabel != null)
                Text(
                  extraLabel,
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFFB45309), fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      );
  }

  Future<void> _showAdminCustomerReceivablesDialog(
    SubVendorCustomerReceivablesSummary receivables, {
    CustomerReceivableCategory? initialCategory,
  }) async {
    CustomerReceivableCategory? selectedCat = initialCategory;
    String searchQuery = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final rows = receivables.transactionsForCategory(selectedCat).where((t) {
            if (searchQuery.trim().isEmpty) return true;
            final q = searchQuery.trim().toLowerCase();
            return '${t.customerName} ${t.assignmentId} ${t.consumerNo} ${t.receiptOrTransactionId} ${t.referenceNumber} ${t.vendorName}'
                .toLowerCase()
                .contains(q);
          }).toList();

          final catTotal = selectedCat == null
              ? CustomerReceivableCategoryTotal(
                  category: CustomerReceivableCategory.customerCash,
                  totalAmount: receivables.totalReceivablesContractValue,
                  receivedAmount: receivables.totalAmountReceived,
                  pendingAmount: receivables.totalPendingAmount,
                  overdueAmount: receivables.totalOverdueAmount,
                )
              : receivables.categoryTotal(selectedCat!);

          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.account_balance_wallet, color: Color(0xFF0D2B6F)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    selectedCat == null
                        ? 'All Customer Receivables — Customer-wise Transactions'
                        : '${selectedCat!.label} — Transaction List',
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 980,
              height: 540,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Total Receivables'),
                          selected: selectedCat == null,
                          onSelected: (_) => setDlgState(() => selectedCat = null),
                        ),
                        const SizedBox(width: 6),
                        for (final cat in [
                          CustomerReceivableCategory.marginReceipt,
                          CustomerReceivableCategory.customerCash,
                          CustomerReceivableCategory.loanAccount,
                          CustomerReceivableCategory.otherReceivable,
                          if (receivables.flaggedForAdminReviewCount > 0)
                            CustomerReceivableCategory.unclassified,
                        ]) ...[
                          ChoiceChip(
                            label: Text(cat.label),
                            selected: selectedCat == cat,
                            onSelected: (_) => setDlgState(() => selectedCat = cat),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      Text('Total: ${_currency.format(catTotal.totalAmount)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('Received: ${_currency.format(catTotal.receivedAmount)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF059669))),
                      Text('Pending: ${_currency.format(catTotal.pendingAmount)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                      Text('Overdue: ${_currency.format(catTotal.overdueAmount)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search Customer, Vendor, Site ID, Consumer No, Receipt ID, Ref No...',
                      prefixIcon: Icon(Icons.search, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setDlgState(() => searchQuery = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(child: Text('No transactions recorded in this category.'))
                        : SingleChildScrollView(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowColor: WidgetStateProperty.all(const Color(0xFFF1F5F9)),
                                columns: const [
                                  DataColumn(label: Text('Customer Name')),
                                  DataColumn(label: Text('Site ID')),
                                  DataColumn(label: Text('Consumer No')),
                                  DataColumn(label: Text('Total Amt'), numeric: true),
                                  DataColumn(label: Text('Received'), numeric: true),
                                  DataColumn(label: Text('Pending'), numeric: true),
                                  DataColumn(label: Text('Receipt / Txn ID')),
                                  DataColumn(label: Text('Date')),
                                  DataColumn(label: Text('Mode')),
                                  DataColumn(label: Text('Ref No')),
                                  DataColumn(label: Text('Status')),
                                ],
                                rows: rows
                                    .map(
                                      (tx) => DataRow(
                                        cells: [
                                          DataCell(Text('${tx.customerName}\n(${tx.vendorName})', style: const TextStyle(fontSize: 12))),
                                          DataCell(Text(tx.assignmentId, style: const TextStyle(fontSize: 11))),
                                          DataCell(Text(tx.consumerNo)),
                                          DataCell(Text(_currency.format(tx.totalAmount))),
                                          DataCell(Text(_currency.format(tx.receivedAmount), style: const TextStyle(color: Color(0xFF059669)))),
                                          DataCell(Text(_currency.format(tx.pendingAmount), style: TextStyle(color: tx.pendingAmount > 0.01 ? const Color(0xFFDC2626) : const Color(0xFF059669)))),
                                          DataCell(Text(tx.receiptOrTransactionId)),
                                          DataCell(Text(DateFormat('dd-MM-yyyy').format(tx.paymentDate))),
                                          DataCell(Text(tx.paymentMode)),
                                          DataCell(Text(tx.referenceNumber)),
                                          DataCell(
                                            Chip(
                                              label: Text(tx.paymentStatus, style: const TextStyle(fontSize: 11)),
                                              backgroundColor: tx.needsAdminReview
                                                  ? const Color(0xFFFEF3C7)
                                                  : (tx.isApproved
                                                      ? const Color(0xFFDCFCE7)
                                                      : const Color(0xFFFEE2E2)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );
  }
}

