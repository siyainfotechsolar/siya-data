import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_account_ledger_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import '../utils/universal_file_saver.dart';

/// Admin-only Cross-Section Sub-Vendor Calculation Reconciliation Screen.
///
/// Inspects every Sub-Vendor across all 10 accounting & operational sections,
/// displaying formulas, source transaction IDs, included vs. excluded/cancelled
/// items, expected totals, displayed totals, variance, and root causes.
/// Read-only audit tool: prohibits manual balance overrides without an
/// authorized, auditable transaction.
class SubVendorCalculationReconciliationScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorMaterialTransaction>? preloadedMaterials;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final List<VendorPayout>? preloadedPayouts;
  final List<VendorCustomerPayment>? preloadedCustomerPayments;
  final List<VendorGstRecovery>? preloadedGstRecoveries;
  final List<SubVendorAccountLedgerEntry>? preloadedLedgerEntries;
  final String? initialVendorId;

  const SubVendorCalculationReconciliationScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedAssignments,
    this.preloadedMaterials,
    this.preloadedOutwards,
    this.preloadedPayouts,
    this.preloadedCustomerPayments,
    this.preloadedGstRecoveries,
    this.preloadedLedgerEntries,
    this.initialVendorId,
  });

  @override
  State<SubVendorCalculationReconciliationScreen> createState() =>
      _SubVendorCalculationReconciliationScreenState();
}

class _SubVendorCalculationReconciliationScreenState
    extends State<SubVendorCalculationReconciliationScreen> {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF047857);
  static const Color _red = Color(0xFFDC2626);
  static const Color _amber = Color(0xFFD97706);

  static final _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );
  static final _dateFormat = DateFormat('dd-MM-yyyy');

  bool _isLoading = true;
  bool _isAuthorizedAdmin = false;
  String? _errorMessage;

  List<SubVendor> _vendors = [];
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _materials = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<VendorPayout> _payouts = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<VendorGstRecovery> _gstRecoveries = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];

  String _selectedVendorId = 'All';
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _mismatchesOnly = false;

  bool get _hasPreloadedData => widget.preloadedVendors != null;

  @override
  void initState() {
    super.initState();
    _selectedVendorId = widget.initialVendorId ?? 'All';
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (_hasPreloadedData) {
      setState(() {
        _isAuthorizedAdmin = true;
        _vendors = widget.preloadedVendors ?? [];
        _assignments = widget.preloadedAssignments ?? [];
        _materials = widget.preloadedMaterials ?? [];
        _outwards = widget.preloadedOutwards ?? [];
        _payouts = widget.preloadedPayouts ?? [];
        _customerPayments = widget.preloadedCustomerPayments ?? [];
        _gstRecoveries = widget.preloadedGstRecoveries ?? [];
        _ledgerEntries = widget.preloadedLedgerEntries ?? [];
        _isLoading = false;
      });
      return;
    }

    try {
      final user = SupabaseService.currentUser;
      if (user == null) {
        setState(() {
          _isAuthorizedAdmin = false;
          _isLoading = false;
          _errorMessage = 'Authentication required. Admin access only.';
        });
        return;
      }
      final profile = await SupabaseService.client
          .from('user_profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      final role = (profile?['role']?.toString() ?? '').trim().toLowerCase();
      if (role != 'admin' && role != 'super_admin' && role != 'owner') {
        setState(() {
          _isAuthorizedAdmin = false;
          _isLoading = false;
          _errorMessage = 'Restricted: Admin / Owner role is required to view Calculation Reconciliation.';
        });
        return;
      }

      _isAuthorizedAdmin = true;

      final results = await Future.wait([
        SubVendorService.fetchAllVendors(),
        SubVendorService.fetchAssignments(),
        SubVendorService.fetchAllVendorMaterials(),
        SubVendorMaterialOutwardService.fetchOutwards(),
        SubVendorService.fetchAllVendorPayouts(),
        SubVendorService.fetchCustomerPayments(),
        SubVendorService.fetchAllVendorGstRecoveries(),
        SubVendorAccountLedgerService.fetchLedgerEntries(statusFilter: 'All'),
      ]);

      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _assignments = results[1] as List<VendorSiteAssignment>;
        _materials = results[2] as List<VendorMaterialTransaction>;
        _outwards = results[3] as List<SubVendorMaterialOutward>;
        _payouts = results[4] as List<VendorPayout>;
        _customerPayments = results[5] as List<VendorCustomerPayment>;
        _gstRecoveries = results[6] as List<VendorGstRecovery>;
        _ledgerEntries = results[7] as List<SubVendorAccountLedgerEntry>;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  List<SubVendorReconciliationRow> _buildRows() {
    final targetVendors = _selectedVendorId == 'All'
        ? _vendors
        : _vendors.where((v) => v.id == _selectedVendorId).toList();

    final List<SubVendorReconciliationRow> allRows = [];
    for (final v in targetVendors) {
      // Also evaluate live legacy/screen-comparable values to expose any variance:
      final rows = SubVendorReconciliationEngine.buildAuditReport(
        vendorId: v.id,
        vendorName: v.name,
        vendorCode: v.vendorCode,
        assignments: _assignments,
        siteMaterials: _materials,
        materialOutwards: _outwards,
        payouts: _payouts,
        customerPayments: _customerPayments,
        gstRecoveries: _gstRecoveries,
        accountLedgerEntries: _ledgerEntries,
        fromDate: _fromDate,
        toDate: _toDate,
      );
      allRows.addAll(rows);
    }

    if (_mismatchesOnly) {
      return allRows.where((r) => !r.isMatched).toList();
    }
    return allRows;
  }

  Future<void> _exportCsv(List<SubVendorReconciliationRow> rows) async {
    final csvRows = <List<dynamic>>[
      [
        'Sub Vendor Name',
        'Section',
        'Separated Account',
        'Calculation Formula',
        'Source Transaction IDs Count',
        'Included Transactions Count',
        'Excluded / Cancelled Count',
        'Expected Total (INR)',
        'Displayed Total (INR)',
        'Difference (INR)',
        'Status',
        'Root Cause',
      ],
      ...rows.map((r) => [
            r.vendorName,
            r.sectionName,
            r.accountBucket,
            r.calculationFormula,
            r.sourceTransactionIds.length,
            r.includedTransactions.length,
            r.excludedTransactions.length,
            r.expectedTotal,
            r.displayedTotal,
            r.difference,
            r.isMatched ? 'MATCHED' : 'MISMATCH',
            r.rootCause,
          ]),
    ];
    final csvStr = const ListToCsvConverter().convert(csvRows);
    await saveFileUniversal(
      bytes: Uint8List.fromList(utf8.encode(csvStr)),
      fileName: 'SubVendor_Reconciliation_Audit_${DateFormat('yyyyMMdd').format(DateTime.now())}.csv',
    );
  }

  void _showTransactionTraceDialog(SubVendorReconciliationRow row) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${row.vendorName} — ${row.sectionName}'),
        content: SizedBox(
          width: 780,
          height: 520,
          child: DefaultTabController(
            length: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Formula: ${row.calculationFormula}',
                  style: const TextStyle(fontSize: 12, color: Colors.black87, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  'Account: ${row.accountBucket}  |  Expected: ${_currency.format(row.expectedTotal)}  |  Displayed: ${_currency.format(row.displayedTotal)}',
                  style: TextStyle(fontSize: 12, color: row.isMatched ? _green : _red, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                TabBar(
                  labelColor: _navy,
                  tabs: [
                    Tab(text: 'Included (${row.includedTransactions.length})'),
                    Tab(text: 'Excluded / Cancelled (${row.excludedTransactions.length})'),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: TabBarView(
                    children: [
                      _txRefListView(row.includedTransactions, isExcluded: false),
                      _txRefListView(row.excludedTransactions, isExcluded: true),
                    ],
                  ),
                ),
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

  Widget _txRefListView(List<SubVendorReconciliationTxRef> list, {required bool isExcluded}) {
    if (list.isEmpty) {
      return Center(
        child: Text(isExcluded ? 'No excluded or cancelled transactions.' : 'No included transactions.'),
      );
    }
    return ListView.separated(
      itemCount: list.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, idx) {
        final tx = list[idx];
        return ListTile(
          dense: true,
          title: Text(
            '${tx.type} • ${tx.referenceNo.isEmpty ? tx.id : tx.referenceNo}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            'ID: ${tx.id} | Table: ${tx.sourceTable} | Date: ${_dateFormat.format(tx.date)} | Status: ${tx.status}'
            '${tx.exclusionReason != null ? "\nExcluded Reason: ${tx.exclusionReason}" : ""}',
            style: const TextStyle(fontSize: 11),
          ),
          trailing: Text(
            _currency.format(tx.amount),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: isExcluded ? _red : _green,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = (!_isLoading && _isAuthorizedAdmin) ? _buildRows() : const <SubVendorReconciliationRow>[];
    final mismatchCount = rows.where((r) => !r.isMatched).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Calculation Reconciliation Tool (Admin Only)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text('Cross-Section Audit Matrix • 5 Separated Accounts • Read-Only Verification', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          if (_isAuthorizedAdmin && rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.download, size: 16, color: Colors.white),
                label: const Text('Export Audit CSV', style: TextStyle(color: Colors.white)),
                style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white38)),
                onPressed: () => _exportCsv(rows),
              ),
            ),
          if (!_hasPreloadedData)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Re-run Live Audit',
              onPressed: _initAndLoad,
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : (!_isAuthorizedAdmin || _errorMessage != null)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _errorMessage ?? 'Access denied.',
                      style: const TextStyle(color: _red, fontWeight: FontWeight.bold),
                    ),
                  ),
                )
              : Column(
                  children: [
                    // Strict Governance Banner
                    Container(
                      width: double.infinity,
                      color: mismatchCount == 0 ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                mismatchCount == 0 ? Icons.verified : Icons.warning_amber_rounded,
                                color: mismatchCount == 0 ? _green : _red,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                mismatchCount == 0
                                    ? 'ALL SECTIONS RECONCILED (${rows.length} checks passed across 5 separated accounts)'
                                    : '$mismatchCount MISMATCHES DETECTED across ${rows.length} section checks',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: mismatchCount == 0 ? _green : _red,
                                ),
                              ),
                            ],
                          ),
                          const Text(
                            'Governance Policy: Manual balance overrides disabled. Fix variances only via audited transactions.',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                          ),
                        ],
                      ),
                    ),

                    // Filter Bar
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 260,
                            child: DropdownButtonFormField<String>(
                              value: _vendors.any((v) => v.id == _selectedVendorId)
                                  ? _selectedVendorId
                                  : 'All',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Sub-Vendor',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 'All',
                                  child: Text('All Sub-Vendors', overflow: TextOverflow.ellipsis),
                                ),
                                ..._vendors.map(
                                  (v) => DropdownMenuItem(
                                    value: v.id,
                                    child: Text(
                                      '${v.name} (${v.vendorCode})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (val) => setState(() => _selectedVendorId = val ?? 'All'),
                            ),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.date_range, size: 16),
                            label: Text(
                              _fromDate != null && _toDate != null
                                  ? '${_dateFormat.format(_fromDate!)} → ${_dateFormat.format(_toDate!)}'
                                  : 'Filter Date Range (All Dates)',
                            ),
                            onPressed: () async {
                              final picked = await showDateRangePicker(
                                context: context,
                                firstDate: DateTime(2024),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null && mounted) {
                                setState(() {
                                  _fromDate = picked.start;
                                  _toDate = picked.end;
                                });
                              }
                            },
                          ),
                          if (_fromDate != null || _toDate != null)
                            TextButton(
                              onPressed: () => setState(() {
                                _fromDate = null;
                                _toDate = null;
                              }),
                              child: const Text('Clear Dates'),
                            ),
                          FilterChip(
                            selected: _mismatchesOnly,
                            label: const Text('Mismatches Only'),
                            onSelected: (v) => setState(() => _mismatchesOnly = v),
                          ),
                        ],
                      ),
                    ),

                    // Audit Matrix Table
                    Expanded(
                      child: rows.isEmpty
                          ? const Center(child: Text('No reconciliation rows match the current filter.'))
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: Card(
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: Colors.grey.shade300),
                                ),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                                    dataRowMinHeight: 54,
                                    dataRowMaxHeight: 78,
                                    columns: const [
                                      DataColumn(label: Text('Sub Vendor', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Section', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Formula', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Source IDs', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Included', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Excluded / Cancelled', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Expected Total', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Displayed Total', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Difference', style: TextStyle(fontWeight: FontWeight.bold))),
                                      DataColumn(label: Text('Root Cause', style: TextStyle(fontWeight: FontWeight.bold))),
                                    ],
                                    rows: rows.map((r) {
                                      return DataRow(
                                        color: r.isMatched
                                            ? null
                                            : MaterialStateProperty.all(const Color(0xFFFEF2F2)),
                                        cells: [
                                          DataCell(Text(r.vendorName, style: const TextStyle(fontWeight: FontWeight.bold))),
                                          DataCell(Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Text(r.sectionName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                                              Text(r.accountBucket, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                                            ],
                                          )),
                                          DataCell(SizedBox(
                                            width: 240,
                                            child: Text(r.calculationFormula, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                                          )),
                                          DataCell(TextButton(
                                            onPressed: () => _showTransactionTraceDialog(r),
                                            child: Text('${r.sourceTransactionIds.length} IDs (Inspect)'),
                                          )),
                                          DataCell(Text('${r.includedTransactions.length}', style: const TextStyle(color: _green, fontWeight: FontWeight.bold))),
                                          DataCell(Text('${r.excludedTransactions.length}', style: TextStyle(color: r.excludedTransactions.isEmpty ? Colors.grey : _amber, fontWeight: FontWeight.bold))),
                                          DataCell(Text(_currency.format(r.expectedTotal), style: const TextStyle(fontWeight: FontWeight.bold))),
                                          DataCell(Text(_currency.format(r.displayedTotal), style: const TextStyle(fontWeight: FontWeight.bold))),
                                          DataCell(Text(
                                            _currency.format(r.difference),
                                            style: TextStyle(fontWeight: FontWeight.bold, color: r.isMatched ? _green : _red),
                                          )),
                                          DataCell(SizedBox(
                                            width: 220,
                                            child: Text(
                                              r.rootCause,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 11.5, color: r.isMatched ? _green : _red),
                                            ),
                                          )),
                                        ],
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
    );
  }
}
