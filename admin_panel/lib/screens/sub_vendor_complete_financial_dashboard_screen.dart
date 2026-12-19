import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_service.dart';
import '../services/sub_vendor_pdf_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_account_ledger_service.dart';
import '../widgets/sub_vendor_dialogs.dart';
import '../utils/universal_file_saver.dart';

final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _dateFormat = DateFormat('dd-MM-yyyy');

/// SubVendorCompleteFinancialDashboardScreen
///
/// Comprehensive click-to-open financial dashboard for a Sub-Vendor.
/// Aggregates live data across all assigned sites:
///   1. Complete Vendor Overview (Live math aggregation, KPI cards, Final Settlement banner)
///   2. Loan Account (All sites, sanction, 90% expected, bank credits, UTR, 10% diff)
///   3. Material Account (Item-by-item issued/returned, dynamic 5% & 18% cost, net cost)
///   4. GST Account (Taxable billing, Output GST, Eligible ITC, Net GST payable)
///   5. SIYA Vendor Charges (₹1,000/kW calculation & approval audit)
///   6. Payment & Final Settlement (Option A net contract settlement, previous advances, disbursals)
///   7. Site-wise Drill Down (Clicking any site opens its quotation, loan, material, and settlement)
///
/// Security: Admin has full access; Sub-Vendor has View-Only access to own records.
class SubVendorCompleteFinancialDashboardScreen extends StatefulWidget {
  final SubVendor vendor;
  final bool isAdmin;

  const SubVendorCompleteFinancialDashboardScreen({
    super.key,
    required this.vendor,
    this.isAdmin = true,
  });

  @override
  State<SubVendorCompleteFinancialDashboardScreen> createState() =>
      _SubVendorCompleteFinancialDashboardScreenState();
}

class _SubVendorCompleteFinancialDashboardScreenState
    extends State<SubVendorCompleteFinancialDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  bool _isLoading = true;
  String? _errorMessage;

  VendorFinancialSummary? _summary;
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _materials = [];
  List<VendorPayout> _payouts = [];
  List<VendorCustomerPayment> _customerPayments = [];
  List<VendorGstRecovery> _gstRecoveries = [];
  List<SubVendorMaterialOutward> _materialOutwards = [];
  List<SubVendorAccountLedgerEntry> _accountLedgerEntries = [];

  // Search & filter
  String _siteSearch = '';
  String? _selectedLedgerSiteId;
  DateTime? _ledgerFromDate;
  DateTime? _ledgerToDate;
  String _ledgerSearch = '';
  bool _isBankPassbookView = true; // Default to true: Bank-Style Master Passbook Ledger

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 8, vsync: this);
    _loadAllVendorData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAllVendorData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final vendorId = widget.vendor.id;

      final results = await Future.wait([
        SubVendorService.getVendorFinancialSummary(vendorId),
        SubVendorService.fetchAssignments(vendorId: vendorId),
        SubVendorService.fetchVendorMaterials(vendorId),
        SubVendorService.fetchVendorPayouts(vendorId),
        SubVendorService.fetchCustomerPayments(vendorId: vendorId),
        SubVendorService.fetchVendorGstRecoveries(vendorId),
        SubVendorMaterialOutwardService.fetchOutwards(),
        SubVendorAccountLedgerService.fetchLedgerEntries(vendorId: vendorId, statusFilter: 'Active'),
      ]);

      if (mounted) {
        final allOutwards = results[6] as List<SubVendorMaterialOutward>;
        setState(() {
          _summary = results[0] as VendorFinancialSummary;
          _assignments = results[1] as List<VendorSiteAssignment>;
          _materials = results[2] as List<VendorMaterialTransaction>;
          _payouts = results[3] as List<VendorPayout>;
          _customerPayments = results[4] as List<VendorCustomerPayment>;
          _gstRecoveries = results[5] as List<VendorGstRecovery>;
          _materialOutwards = allOutwards.where((o) => o.vendorId == vendorId).toList();
          _accountLedgerEntries = results[7] as List<SubVendorAccountLedgerEntry>;
          _isLoading = false;
        });
      }
    } catch (e, stack) {
      debugPrint('Error loading complete vendor dashboard: $e\n$stack');
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  // ============================================================================
  // CSV EXPORT HELPERS
  // ============================================================================

  Future<void> _exportCsv({
    required String fileName,
    required List<List<dynamic>> rows,
  }) async {
    try {
      final csvString = const ListToCsvConverter().convert(rows);
      final bytes = utf8.encode(csvString);
      await saveFileUniversal(
        dialogTitle: 'Export $fileName',
        fileName: '$fileName.csv',
        bytes: Uint8List.fromList(bytes),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Exported $fileName.csv successfully!'),
            backgroundColor: const Color(0xFF047857),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to export CSV: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _exportSiteQuotationCsv() {
    final rows = <List<dynamic>>[
      [
        'Consumer No',
        'Customer Name',
        'Sub-Vendor Name',
        'Ref Quotation No',
        'Capacity (kW)',
        '70% Goods Taxable (₹)',
        '5% Goods GST (₹)',
        '30% Services Taxable (₹)',
        '18% Services GST (₹)',
        'Total Taxable Amount (₹)',
        'Total Output GST (₹)',
        'Total Quotation Gross (₹)',
        'Quotation Date',
      ],
      for (final a in SubVendorFinancialEngine.filterActiveAssignments(
        _assignments,
        vendorId: widget.vendor.id,
      )) ...[
        () {
          final gst = SolarQuotationGstBreakdown.calculate(a.effectiveSiteAmount);
          return [
            a.consumerNo ?? 'N/A',
            a.customerName ?? 'Site',
            widget.vendor.name,
            a.refQuotationNo ?? 'QUOT-${a.consumerNo ?? "GEN"}',
            a.siteCapacityKw,
            gst.taxable70,
            gst.gst5,
            gst.taxable30,
            gst.gst18,
            gst.totalTaxableValue,
            gst.totalGstIncluded,
            gst.grandTotal,
            a.quotationDate != null ? _dateFormat.format(a.quotationDate!) : _dateFormat.format(a.assignedDate),
          ];
        }(),
      ],
    ];
    _exportCsv(
      fileName: 'site_quotation_report_${widget.vendor.vendorCode}_${DateTime.now().millisecondsSinceEpoch}',
      rows: rows,
    );
  }

  void _exportLoanCollectionCsv() {
    final rows = <List<dynamic>>[
      [
        'Consumer No',
        'Customer Name',
        'Capacity kW',
        'Payment Type',
        'Total Quotation (₹)',
        'Expected 90% Loan (₹)',
        'Sanction Amount (₹)',
        'Actual Bank Credited (₹)',
        'Loan Shortfall (₹)',
        'Remaining 10% Margin (₹)',
        'Customer Margin Received (₹)',
        'Pending Margin (₹)',
        'Disbursing Bank',
        'Loan App ID',
        'Loan Status',
      ],
      for (final a in SubVendorFinancialEngine.filterActiveAssignments(
        _assignments,
        vendorId: widget.vendor.id,
      ))
        [
          a.consumerNo ?? 'N/A',
          a.customerName ?? 'N/A',
          a.siteCapacityKw,
          a.paymentType,
          a.effectiveSiteAmount,
          a.expectedLoan,
          a.loanSanctionedAmount,
          a.totalLoanCredited,
          a.loanShortfallCalc,
          a.remaining10,
          a.totalCashReceived,
          a.customerMarginPending,
          a.loanBankName ?? 'N/A',
          a.loanApplicationId ?? 'N/A',
          a.loanStatus,
        ],
    ];
    _exportCsv(
      fileName: 'loan_collection_report_${widget.vendor.vendorCode}_${DateTime.now().millisecondsSinceEpoch}',
      rows: rows,
    );
  }

  void _exportMaterialPurchaseGstCsv() {
    final customerNameByAssign = {
      for (final a in _assignments) a.id: a.customerName ?? 'Site',
    };
    final unified = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: _materials,
      materialOutwards: _materialOutwards,
      accountLedgerEntries: _accountLedgerEntries,
      vendorNameById: {widget.vendor.id: widget.vendor.name},
      customerNameByAssignmentId: customerNameByAssign,
      vendorIdFilter: widget.vendor.id,
    );

    final rows = <List<dynamic>>[
      [
        'Date',
        'Item Name',
        'Source / Category',
        'Remarks / Serial',
        'Site / Customer',
        'Supplier Name',
        'Invoice / Outward / Challan No',
        'Tx Type',
        'Quantity',
        'Unit',
        'Purchase Rate (₹)',
        'GST Rate %',
        'Taxable Value (₹)',
        'Input GST (₹)',
        'ITC Eligible?',
        'Total Material Cost (₹)',
      ],
      for (final e in unified.entries)
        [
          _dateFormat.format(e.transactionDate),
          e.itemName,
          e.isOutward ? e.sourceLabel : e.itemCategory,
          e.remarks ?? '',
          e.customerName ?? (e.isOutward ? 'Warehouse Outward' : 'Site'),
          e.originalSiteMaterial?.supplierName ?? 'SIYA Warehouse',
          e.referenceNo ?? '',
          e.isReturn ? 'RETURN' : (e.isOutward ? 'OUTWARD' : 'ISSUE'),
          e.isReturn ? -e.quantity : e.quantity,
          e.unit,
          e.unitRate,
          e.gstRate,
          e.signedTaxable,
          e.signedGst,
          e.originalSiteMaterial != null ? (e.originalSiteMaterial!.isItcEligible ? 'YES' : 'NO') : 'YES',
          e.signedTotal,
        ],
    ];
    _exportCsv(
      fileName: 'material_purchase_gst_report_${widget.vendor.vendorCode}_${DateTime.now().millisecondsSinceEpoch}',
      rows: rows,
    );
  }

  void _exportOutputVsInputGstCsv() {
    final rows = <List<dynamic>>[
      [
        'Consumer No',
        'Customer Name',
        'Capacity (kW)',
        'Gross Quotation (₹)',
        '70:30 Goods 5% GST (₹)',
        '70:30 Services 18% GST (₹)',
        'Total Output GST (₹)',
        'Material Input GST (₹)',
        'Eligible Input ITC (₹)',
        'Ineligible Input GST (₹)',
        'Estimated GST Difference (₹)',
        'Excess ITC Credit Balance (₹)',
        'Approved Contractual Recovery (₹)',
      ],
      for (final a in SubVendorFinancialEngine.filterActiveAssignments(
        _assignments,
        vendorId: widget.vendor.id,
      )) ...[
        () {
          final gst = SolarQuotationGstBreakdown.calculate(a.effectiveSiteAmount);
          final siteMats = [
            ..._materials.where((m) => m.assignmentId == a.id),
            ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
              _materialOutwards,
              assignmentIdFilter: a.id,
            ),
          ];
          final matBreakdown = SubVendorFinancialEngine.classifySiteMaterialsGst(siteMats);
          final double inputGst = matBreakdown.totalInvoiceGst;
          final double eligibleItc = matBreakdown.totalEligibleInputGst;
          final double ineligibleGst = matBreakdown.totalIneligibleInputGst;

          final estDiff = SubVendorFinancialEngine.round2(gst.totalGstIncluded - eligibleItc);
          final excessItc = estDiff < 0 ? estDiff.abs() : 0.0;
          final diffPayable = estDiff > 0 ? estDiff : 0.0;

          final siteRecoveries = _gstRecoveries
              .where((r) => r.assignmentId == a.id && (r.isApproved || r.isCollected))
              .fold<double>(0.0, (sum, r) => SubVendorFinancialEngine.round2(sum + r.totalRecovery));

          return [
            a.consumerNo ?? 'N/A',
            a.customerName ?? 'N/A',
            a.siteCapacityKw,
            a.effectiveSiteAmount,
            gst.gst5,
            gst.gst18,
            gst.totalGstIncluded,
            inputGst,
            eligibleItc,
            ineligibleGst,
            diffPayable,
            excessItc,
            siteRecoveries,
          ];
        }(),
      ],
    ];
    _exportCsv(
      fileName: 'output_vs_input_gst_report_${widget.vendor.vendorCode}_${DateTime.now().millisecondsSinceEpoch}',
      rows: rows,
    );
  }

  void _exportSubVendorGstRecoveryCsv() {
    final rows = <List<dynamic>>[
      [
        'Recovery Date',
        'Customer / Site',
        'Consumer No',
        'Sub-Vendor Name',
        'Taxable Value (₹)',
        'GST Rate %',
        'GST Amount (₹)',
        'Total Contractual Recovery (₹)',
        'Invoice / Debit Note No',
        'Recovery Status',
        'Payment Date',
        'Remarks / Contract Terms',
      ],
      for (final r in _gstRecoveries)
        [
          _dateFormat.format(r.recoveryDate),
          r.customerName ?? 'Site',
          r.consumerNo ?? 'N/A',
          widget.vendor.name,
          r.taxableValue,
          r.gstRate,
          r.gstAmount,
          r.totalRecovery,
          r.invoiceNumber ?? 'N/A',
          r.recoveryStatus,
          r.paymentDate != null ? _dateFormat.format(r.paymentDate!) : 'Pending',
          r.remarks ?? '',
        ],
    ];
    _exportCsv(
      fileName: 'vendor_gst_recovery_report_${widget.vendor.vendorCode}_${DateTime.now().millisecondsSinceEpoch}',
      rows: rows,
    );
  }

  ({
    double effectiveCollection,
    double siteMaterialCost,
    double outwardMaterialCost,
    double combinedMaterialCost,
    double directVendorPayments,
    double directAdvancesGiven,
    double directAdvanceRefunds,
    double vendorCharges,
    double otherExpenses,
    double totalCustomerOutputGst,
    double totalEligibleItc,
    double netGstLiability,
    double approvedGstRecovery,
    double previousPayouts,
    double totalAdvancesPaid,
    double netEntitlement,
    double finalBalance,
  }) _computeCentralSettlement() {
    final s = _summary ??
        VendorFinancialSummary.compute(
          vendorId: widget.vendor.id,
          vendorCode: widget.vendor.vendorCode,
          vendorName: widget.vendor.name,
          assignments: _assignments,
          allMaterials: _materials,
          allPayouts: _payouts,
          customerPayments: _customerPayments,
          gstRecoveries: _gstRecoveries,
          materialOutwards: _materialOutwards,
          accountLedgerEntries: _accountLedgerEntries,
        );

    final double totalCustomerOutputGst = SubVendorFinancialEngine.sumPaise(
      _assignments.where((a) => a.status.trim().toLowerCase() != 'cancelled'),
      (a) => a.gstBreakdown.totalGstIncluded,
    );

    return (
      effectiveCollection: s.effectiveTotalCollection,
      siteMaterialCost: s.totalMaterialCost,
      outwardMaterialCost: s.totalMaterialOutwardCost,
      combinedMaterialCost: s.combinedMaterialCost,
      directVendorPayments: s.totalDirectVendorPayments,
      directAdvancesGiven: s.totalDirectAdvancesGiven,
      directAdvanceRefunds: s.totalDirectAdvanceRefunds,
      vendorCharges: s.totalVendorCharges,
      otherExpenses: s.totalOtherExpenses,
      totalCustomerOutputGst: totalCustomerOutputGst,
      totalEligibleItc: s.totalEligibleInputGst,
      netGstLiability: s.totalNetGstLiability,
      approvedGstRecovery: s.totalApprovedGstRecovery,
      previousPayouts: s.totalPaidAmount,
      totalAdvancesPaid: s.combinedPaidAndAdvances,
      netEntitlement: s.netVendorEntitlement,
      finalBalance: s.netSettlementPayable,
    );
  }

  void _exportFinalSettlementCsv() {
    final calc = _computeCentralSettlement();
    final totalCollection = calc.effectiveCollection;
    final vendorCharges = calc.vendorCharges;
    final otherExpenses = calc.otherExpenses;
    final netGstLiability = calc.netGstLiability;
    final approvedGstRecovery = calc.approvedGstRecovery;
    final previousPayments = calc.totalAdvancesPaid;
    final netSubVendorEntitlement = calc.netEntitlement;
    final finalBalance = calc.finalBalance;

    final rows = <List<dynamic>>[
      ['SIYA INFOTECH & SOLAR ENERGY - SUB-VENDOR FINAL SETTLEMENT REPORT'],
      ['Vendor Name', widget.vendor.name],
      ['Vendor Code', widget.vendor.vendorCode],
      ['Mobile Number', widget.vendor.mobile],
      ['Generated On', _dateFormat.format(DateTime.now())],
      [],
      ['SETTLEMENT SUMMARY COMPONENT', 'AMOUNT (₹)'],
      ['Total Actual Realized Collections (Loan Credited + Cash Received)', totalCollection],
      ['Less: Site-wise Materials Issued (Net of Returns)', -calc.siteMaterialCost],
      if (calc.outwardMaterialCost > 0)
        ['Less: Unallocated Material Outwards (Inventory)', -calc.outwardMaterialCost],
      if (calc.directVendorPayments > 0)
        ['Add: Direct Material Payments Paid to SIYA', calc.directVendorPayments],
      if (calc.directAdvanceRefunds > 0)
        ['Add: Direct Advance Refunds Received from Vendor', calc.directAdvanceRefunds],
      ['Less: SIYA Vendor Platform Fee (₹1,000/kW)', -vendorCharges],
      ['Less: Statutory Net GST Liability (70:30 Rule - Eligible ITC)', -netGstLiability],
      ['Less: Other Approved Site Expenses', -otherExpenses],
      ['Less: Approved Contractual GST Recovery', -approvedGstRecovery],
      ['Net Sub-Vendor Contract Entitlement', netSubVendorEntitlement],
      ['Less: Previous Advances & Bank Payouts Already Paid', -previousPayments],
      [
        finalBalance >= 0 ? 'FINAL AMOUNT PAYABLE TO SUB-VENDOR' : 'AMOUNT RECOVERABLE FROM SUB-VENDOR',
        finalBalance.abs(),
      ],
      [],
      ['SITE-BY-SITE SETTLEMENT DRILLDOWN'],
      [
        'Consumer No',
        'Customer Name',
        'Capacity kW',
        'Realized Collection (₹)',
        'Material Cost (₹)',
        'Vendor Charges (₹)',
        'Other Expenses (₹)',
        'Statutory Net GST (₹)',
        'Approved GST Recovery (₹)',
        'Site Payouts Paid (₹)',
        'Net Site Balance (₹)',
      ],
      for (final a in _assignments.where((x) => x.status.trim().toLowerCase() != 'cancelled')) ...[
        () {
          final match = _summary?.siteDetails.where((d) => d.assignment.id == a.id);
          final detail = (match != null && match.isNotEmpty)
              ? match.first
              : SiteFinancialDetail.compute(
                  assignment: a,
                  materials: [
                    ..._materials.where((m) => m.assignmentId == a.id),
                    ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
                      _materialOutwards,
                      assignmentIdFilter: a.id,
                    ),
                  ],
                  payouts: _payouts.where((p) => p.assignmentId == a.id && SubVendorFinancialEngine.isDisbursedPayout(p)).toList(),
                  customerPayments: _customerPayments.where((c) => c.assignmentId == a.id).toList(),
                  gstRecoveries: _gstRecoveries.where((g) => g.assignmentId == a.id).toList(),
                  includeUnlinkedPayouts: _assignments.where((x) => x.status.trim().toLowerCase() != 'cancelled').length == 1,
                );
          return [
            a.consumerNo ?? 'N/A',
            a.customerName ?? 'Site',
            a.siteCapacityKw,
            detail.effectiveCollection,
            detail.totalMaterialCost,
            detail.vendorCharges,
            detail.otherExpenses,
            detail.netGstLiability,
            detail.approvedGstRecovery,
            detail.totalPaidToVendor,
            detail.netSubVendorBalance,
          ];
        }(),
      ],
    ];
    _exportCsv(
      fileName: 'final_settlement_report_${widget.vendor.vendorCode}_${DateTime.now().millisecondsSinceEpoch}',
      rows: rows,
    );
  }

  // ============================================================================
  // UI BUILD
  // ============================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2B6F),
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: const Color(0xFFE0F2FE),
              child: Text(
                widget.vendor.name.isNotEmpty ? widget.vendor.name[0].toUpperCase() : 'V',
                style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F), fontSize: 16),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.vendor.name,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E3A8A),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFF60A5FA)),
                        ),
                        child: Text(
                          widget.vendor.vendorCode,
                          style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: widget.vendor.isBlocked ? Colors.red.shade900 : Colors.green.shade800,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          widget.vendor.status,
                          style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'Mobile: ${widget.vendor.mobile}  •  SIYA Platform Rate: ${_currency.format(widget.vendor.defaultRatePerKw)}/kW  •  Bank: ${widget.vendor.bankName ?? "N/A"}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFFBAE6FD)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh All',
            onPressed: _loadAllVendorData,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.download, color: Colors.white),
            tooltip: 'Export Reports (PDF / CSV)',
            onSelected: (val) async {
              switch (val) {
                case 'pdf_bank_passbook':
                  final ledger = _buildCurrentLedgerSummary();
                  await SubVendorPdfService.printOrShareBankMasterPassbook(summary: ledger, vendor: widget.vendor);
                  break;
                case 'pdf_ledger':
                  final ledger = _buildCurrentLedgerSummary();
                  await SubVendorPdfService.printOrShareSubVendorFullLedger(summary: ledger, vendor: widget.vendor);
                  break;
                case 'pdf_master_statement':
                  if (_summary != null) {
                    await SubVendorPdfService.printOrShareVendorOverallStatement(_summary!, vendor: widget.vendor);
                  }
                  break;
                case 'csv_ledger':
                  await _exportChronologicalLedgerCsv();
                  break;
                case 'csv_quotation':
                  _exportSiteQuotationCsv();
                  break;
                case 'csv_loan':
                  _exportLoanCollectionCsv();
                  break;
                case 'csv_material':
                  _exportMaterialPurchaseGstCsv();
                  break;
                case 'csv_gst':
                  _exportOutputVsInputGstCsv();
                  break;
                case 'csv_recovery':
                  _exportSubVendorGstRecoveryCsv();
                  break;
                case 'csv_settlement':
                  _exportFinalSettlementCsv();
                  break;
                case 'clear_trial_data':
                  _showClearTrialDataDialog();
                  break;
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'pdf_bank_passbook',
                child: Row(
                  children: [
                    Icon(Icons.account_balance, color: Color(0xFF0D2B6F), size: 18),
                    SizedBox(width: 8),
                    Text('Bank Master Passbook (PDF)', style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'pdf_ledger',
                child: Row(
                  children: [
                    Icon(Icons.menu_book, color: Colors.green, size: 18),
                    SizedBox(width: 8),
                    Text('Full Chronological Ledger (PDF)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'pdf_master_statement',
                child: Row(
                  children: [
                    Icon(Icons.picture_as_pdf, color: Colors.red, size: 18),
                    SizedBox(width: 8),
                    Text('Vendor Master Statement (PDF)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'csv_ledger',
                child: Row(
                  children: [
                    Icon(Icons.table_chart, color: Colors.teal, size: 18),
                    SizedBox(width: 8),
                    Text('Account Ledger with Debits/Credits (CSV)'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'csv_quotation',
                child: Row(
                  children: [
                    Icon(Icons.table_chart, color: Colors.indigo, size: 18),
                    SizedBox(width: 8),
                    Text('1. Site Quotation Report (CSV)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'csv_loan',
                child: Row(
                  children: [
                    Icon(Icons.account_balance, color: Colors.blue, size: 18),
                    SizedBox(width: 8),
                    Text('2. Loan Collection Report (CSV)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'csv_material',
                child: Row(
                  children: [
                    Icon(Icons.inventory_2, color: Colors.amber, size: 18),
                    SizedBox(width: 8),
                    Text('3. Material Purchase GST Report (CSV)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'csv_gst',
                child: Row(
                  children: [
                    Icon(Icons.receipt_long, color: Colors.purple, size: 18),
                    SizedBox(width: 8),
                    Text('4. Output vs Input GST Report (CSV)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'csv_recovery',
                child: Row(
                  children: [
                    Icon(Icons.gavel, color: Colors.deepPurple, size: 18),
                    SizedBox(width: 8),
                    Text('5. Vendor GST Recovery Report (CSV)'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'csv_settlement',
                child: Row(
                  children: [
                    Icon(Icons.payments, color: Colors.green, size: 18),
                    SizedBox(width: 8),
                    Text('6. Final Settlement Report (CSV)'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'clear_trial_data',
                child: Row(
                  children: [
                    Icon(Icons.delete_forever, color: Colors.red, size: 18),
                    SizedBox(width: 8),
                    Text('Clear Trial Records (चाचणी डेटा पुसा)', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          if (_summary != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
              child: ElevatedButton.icon(
                icon: const Icon(Icons.picture_as_pdf, size: 16),
                label: const Text('Export Ledger PDF'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                onPressed: () async {
                  await SubVendorPdfService.printOrShareVendorOverallStatement(
                    _summary!,
                    vendor: widget.vendor,
                  );
                },
              ),
            ),
          if (widget.isAdmin)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
              child: ElevatedButton.icon(
                icon: const Icon(Icons.calculate, size: 16),
                label: const Text('Settlement Calculator'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                onPressed: _openSettlementCalculator,
              ),
            ),
          const SizedBox(width: 8),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: const Color(0xFFF59E0B),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: const Color(0xFF93C5FD),
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_outlined, size: 18), text: 'Overview'),
            Tab(icon: Icon(Icons.account_balance_outlined, size: 18), text: 'Loan Account'),
            Tab(icon: Icon(Icons.inventory_2_outlined, size: 18), text: 'Material Account'),
            Tab(icon: Icon(Icons.receipt_long_outlined, size: 18), text: 'GST Account'),
            Tab(icon: Icon(Icons.bolt_outlined, size: 18), text: 'SIYA Charges'),
            Tab(icon: Icon(Icons.payments_outlined, size: 18), text: 'Payment & Settlement'),
            Tab(icon: Icon(Icons.layers_outlined, size: 18), text: 'Site Drill Down'),
            Tab(icon: Icon(Icons.menu_book_outlined, size: 18), text: 'Account Ledger'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? _buildErrorView()
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildOverviewTab(),
                    _buildLoanAccountTab(),
                    _buildMaterialAccountTab(),
                    _buildGstAccountTab(),
                    _buildVendorChargesTab(),
                    _buildPaymentSettlementTab(),
                    _buildSiteDrillDownTab(),
                    _buildAccountLedgerTab(),
                  ],
                ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Failed to Load Financial Dashboard',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 8),
            Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
              onPressed: _loadAllVendorData,
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================================
  // TAB 1: COMPLETE VENDOR OVERVIEW
  // ============================================================================

  Widget _buildOverviewTab() {
    final s = _summary;
    if (s == null) return const Center(child: Text('No data'));

    final activeAssigns = SubVendorFinancialEngine.filterActiveAssignments(
      _assignments,
      vendorId: widget.vendor.id,
    );

    // Section A: Site Summary (strictly active sites matching VendorFinancialSummary)
    final totalSites = s.totalAssignedSites;
    final totalInstalledKw = s.totalCapacityKw;
    final totalQuotation = s.totalSiteAmount;
    final loanSitesCount = activeAssigns.where((a) => a.isBankLoan).length;
    final cashSitesCount = activeAssigns.where((a) => !a.isBankLoan).length;

    // Section B: Loan Summary
    final expectedLoan90 = SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.expectedLoan);
    final totalLoanCredited = s.totalLoanCredited;
    final totalRemaining10 = SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.remaining10);
    final totalCashReceived = s.totalCashReceived;
    final totalLoanShortfall = SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.loanShortfallCalc);
    final totalPendingMargin = SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.customerMarginPending);

    // Section C: GST Summary (Authoritative 70:30 Output vs Site + Outward ITC from VendorFinancialSummary)
    final totalCustomerOutputGst = s.totalOutputGst;
    final goodsGst5 = s.totalOutputGst5On70;
    final servicesGst18 = s.totalOutputGst18On30;

    final calc = _computeCentralSettlement();
    final unifiedForGst = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: _materials,
      materialOutwards: _materialOutwards,
      accountLedgerEntries: _accountLedgerEntries,
      vendorNameById: {widget.vendor.id: widget.vendor.name},
      vendorIdFilter: widget.vendor.id,
    );
    final totalMaterialGst = unifiedForGst.totalInputGst;
    final totalEligibleItc = calc.totalEligibleItc;
    final totalOutwardItc = s.totalOutwardInputGst;
    final activeMats = SubVendorFinancialEngine.filterActiveSiteMaterials(_materials, vendorId: widget.vendor.id);
    final activeSiteMatBreakdown = SubVendorFinancialEngine.classifySiteMaterialsGst(activeMats);
    final totalIneligibleGst = activeSiteMatBreakdown.totalIneligibleInputGst;
    final estimatedGstDiff = calc.netGstLiability;

    final approvedGstRecovery = s.totalApprovedGstRecovery;
    final actualGstRecoveryCollected = SubVendorFinancialEngine.sumPaise(
      _gstRecoveries.where((r) => r.isCollected),
      (r) => r.totalRecovery,
    );

    // Section D: Material Summary (from centralized engine without cancelled/ack bloat)
    final totalMaterialCost = calc.combinedMaterialCost;
    final materialIssuedValue = SubVendorFinancialEngine.round2(
      SubVendorFinancialEngine.sumPaise(activeMats.where((m) => m.isIssue), (m) => m.totalAmount) +
          calc.outwardMaterialCost +
          SubVendorFinancialEngine.sumPaise(
            _materialOutwards.where((o) => o.isActive && o.isSiteAllocated),
            (o) => o.totalValue,
          ),
    );
    final materialReturnedValue = SubVendorFinancialEngine.sumPaise(
      activeMats.where((m) => m.isReturn),
      (m) => m.totalAmount,
    );
    final cumulativeMaterialCounts = SubVendorFinancialEngine.computeCumulativeMaterialQuantities(
      siteMaterials: _materials,
      materialOutwards: _materialOutwards,
      vendorId: widget.vendor.id,
    );

    // Section E: Settlement Summary
    final vendorCharges = calc.vendorCharges;
    final otherExpenses = calc.otherExpenses;
    final previousPayments = calc.totalAdvancesPaid;

    // Option A Final Net Balance (Unified with Material Outwards & Direct Ledger Payments):
    final effectiveCollection = calc.effectiveCollection;
    final finalBalance = calc.finalBalance;

    final isPayable = finalBalance >= 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // HERO BANNER: FINAL SETTLEMENT AMOUNT
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isPayable
                    ? [const Color(0xFF065F46), const Color(0xFF047857)]
                    : [const Color(0xFF991B1B), const Color(0xFFDC2626)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: (isPayable ? const Color(0xFF047857) : Colors.red).withOpacity(0.3),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isPayable ? Icons.verified : Icons.warning_amber_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          isPayable
                              ? 'FINAL AMOUNT PAYABLE TO SUB-VENDOR'
                              : 'AMOUNT RECOVERABLE FROM SUB-VENDOR',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'OPTION A NET CONTRACT SETTLEMENT',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _currency.format(finalBalance.abs()),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isPayable
                    ? 'Net balance payable by SIYA to ${widget.vendor.name} based on actual collected funds minus materials issued, SIYA platform fee (₹1,000/kW), approved contractual GST recovery, and previous advances.'
                    : 'Disbursals, material costs, and deductions exceed realized collections. Recoverable from ${widget.vendor.name}.',
                  style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 13),
                ),
                const Divider(color: Colors.white24, height: 24),
                // Compact formula audit
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _buildBannerFormulaChip('Realized Collection', _currency.format(effectiveCollection), Colors.white),
                    _buildBannerFormulaChip('Site Materials', '- ${_currency.format(calc.siteMaterialCost)}', const Color(0xFFFECACA)),
                    if (calc.outwardMaterialCost > 0)
                      _buildBannerFormulaChip('Material Outward', '- ${_currency.format(calc.outwardMaterialCost)}', const Color(0xFFFECACA)),
                    if (calc.directVendorPayments > 0)
                      _buildBannerFormulaChip('Direct Paid to SIYA', '+ ${_currency.format(calc.directVendorPayments)}', const Color(0xFFA7F3D0)),
                    _buildBannerFormulaChip('SIYA Fee (₹1,000/kW)', '- ${_currency.format(vendorCharges)}', const Color(0xFFFED7AA)),
                    _buildBannerFormulaChip('Output GST Total', _currency.format(calc.totalCustomerOutputGst), const Color(0xFFE9D5FF)),
                    _buildBannerFormulaChip('Input GST Total', _currency.format(s.totalCombinedInputGst), const Color(0xFFA7F3D0)),
                    _buildBannerFormulaChip('Less: Net GST Payable', _currency.format(calc.netGstLiability), const Color(0xFFFDE68A)),
                    if (approvedGstRecovery > 0)
                      _buildBannerFormulaChip('Approved GST Recovery', '- ${_currency.format(approvedGstRecovery)}', const Color(0xFFFDE68A)),
                    if (otherExpenses > 0)
                      _buildBannerFormulaChip('Approved Expenses', '- ${_currency.format(otherExpenses)}', const Color(0xFFE9D5FF)),
                    _buildBannerFormulaChip('Advances Paid', '- ${_currency.format(previousPayments)}', const Color(0xFFBFDBFE)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // SECTION A: SITE SUMMARY
          _buildSectionHeader('A. SITE SUMMARY', Icons.layers_outlined, const Color(0xFF1E3A8A)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildMetricCard('Total Assigned Sites', '$totalSites Sites', Icons.home_work_outlined, const Color(0xFF1E3A8A)),
              _buildMetricCard('Total Installed kW', '${totalInstalledKw.toStringAsFixed(1)} kW', Icons.bolt, const Color(0xFF0284C7)),
              _buildMetricCard('Total Quotation Amount', _currency.format(totalQuotation), Icons.receipt, const Color(0xFF0F172A)),
              _buildMetricCard('Bank Loan Sites', '$loanSitesCount Sites', Icons.account_balance, const Color(0xFF2563EB)),
              _buildMetricCard('Cash Customer Sites', '$cashSitesCount Sites', Icons.payments, const Color(0xFF0D9488)),
            ],
          ),
          const SizedBox(height: 20),

          // SECTION B: LOAN SUMMARY
          _buildSectionHeader('B. LOAN SUMMARY', Icons.account_balance_outlined, const Color(0xFF2563EB)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildMetricCard('Expected Loan (90%)', _currency.format(expectedLoan90), Icons.pie_chart, const Color(0xFF2563EB)),
              _buildMetricCard('Actual Loan Credited', _currency.format(totalLoanCredited), Icons.account_balance_wallet, const Color(0xFF047857)),
              _buildMetricCard('Remaining 10% Margin', _currency.format(totalRemaining10), Icons.pie_chart_outline, const Color(0xFF0284C7)),
              _buildMetricCard('Customer Margin Received', _currency.format(totalCashReceived), Icons.payments_outlined, const Color(0xFF0D9488)),
              _buildMetricCard('Loan Shortfall (Expected - Received)', _currency.format(totalLoanShortfall), Icons.warning_amber, const Color(0xFFDC2626)),
              _buildMetricCard('Pending Margin Collection', _currency.format(totalPendingMargin), Icons.hourglass_top, const Color(0xFFD97706)),
            ],
          ),
          const SizedBox(height: 20),

          // SECTION C: GST SUMMARY (STATUTORY 70:30 COMPOSITE RULE)
          _buildSectionHeader('C. GST SUMMARY (STATUTORY 70:30 COMPOSITE RULE)', Icons.receipt_long_outlined, const Color(0xFF7C3AED)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF5F3FF),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDDD6FE)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Color(0xFF7C3AED), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Statutory composite allocation: 70% Goods @ 5% GST (${_currency.format(goodsGst5)}) + 30% Services/BOS @ 18% GST (${_currency.format(servicesGst18)}) = Total Output GST ${_currency.format(totalCustomerOutputGst)}. Note: Statutory GST difference is an informational reconciliation, not an automatic commercial charge.',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF5B21B6)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildMetricCard('Output GST Total', _currency.format(totalCustomerOutputGst), Icons.receipt_long, const Color(0xFF7C3AED)),
              _buildMetricCard('Input GST Total', _currency.format(s.totalCombinedInputGst), Icons.input, const Color(0xFF0284C7), subtitle: 'Site: ${_currency.format(totalEligibleItc)} | Outward: ${_currency.format(totalOutwardItc)}'),
              _buildMetricCard('Site Allocated ITC', _currency.format(totalEligibleItc), Icons.assignment_turned_in, const Color(0xFF047857)),
              if (totalOutwardItc > 0)
                _buildMetricCard('Unallocated Outward ITC', _currency.format(totalOutwardItc), Icons.local_shipping_outlined, const Color(0xFF059669)),
              _buildMetricCard('Ineligible Input GST', _currency.format(totalIneligibleGst), Icons.block, const Color(0xFF64748B)),
              _buildMetricCard('Net GST Payable (Output - All ITC)', _currency.format(estimatedGstDiff), Icons.compare_arrows, const Color(0xFFB45309)),
              _buildMetricCard('Approved Sub-Vendor Recovery', _currency.format(approvedGstRecovery), Icons.gavel, const Color(0xFF4C1D95)),
              _buildMetricCard('Actual GST Recovery Received', _currency.format(actualGstRecoveryCollected), Icons.check_circle, const Color(0xFF059669)),
            ],
          ),
          const SizedBox(height: 20),

          // SECTION D: MATERIAL SUMMARY
          _buildSectionHeader('D. MATERIAL SUMMARY', Icons.inventory_2_outlined, const Color(0xFFDC2626)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildMetricCard('Combined Material Cost', _currency.format(totalMaterialCost), Icons.inventory_2, const Color(0xFFDC2626)),
              _buildMetricCard('5% Modules & Inverters', _currency.format(unifiedForGst.material5Total), Icons.solar_power, const Color(0xFF0284C7), subtitle: 'Site + Outward (GST: ${_currency.format(unifiedForGst.material5Gst)})'),
              _buildMetricCard('18% BOS & Structures', _currency.format(unifiedForGst.material18Total), Icons.construction, const Color(0xFF7C3AED), subtitle: 'Site + Outward (GST: ${_currency.format(unifiedForGst.material18Gst)})'),
              if (unifiedForGst.otherAndZeroGstTotal.abs() > 0.01)
                _buildMetricCard('0% / Other GST Items', _currency.format(unifiedForGst.otherAndZeroGstTotal), Icons.category_outlined, const Color(0xFF9333EA)),
              _buildMetricCard('Site Materials (Net)', _currency.format(calc.siteMaterialCost), Icons.home_repair_service, const Color(0xFFB91C1C)),
              if (calc.outwardMaterialCost > 0)
                _buildMetricCard('Material Outward (OUT)', _currency.format(calc.outwardMaterialCost), Icons.local_shipping_outlined, const Color(0xFF9333EA)),
              _buildMetricCard('Purchase Invoice GST', _currency.format(totalMaterialGst), Icons.receipt, const Color(0xFFEA580C), subtitle: 'Site: ${_currency.format(unifiedForGst.siteGstTotal)} | Outward: ${_currency.format(unifiedForGst.outwardGstTotal)}'),
              _buildMetricCard('Issued Material Value', _currency.format(materialIssuedValue), Icons.upload_outlined, const Color(0xFF0F172A)),
              _buildMetricCard('Material Return Value', _currency.format(materialReturnedValue), Icons.assignment_return, const Color(0xFF059669)),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: Colors.grey.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Total Material Quantities Issued (Till Today • Individual + Bulk Net of Returns)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _buildMetricCard('Solar Panels', SubVendorCumulativeMaterialCounts.formatQty(cumulativeMaterialCounts.solarPanels), Icons.solar_power_rounded, const Color(0xFF0284C7)),
                      _buildMetricCard('Inverters', SubVendorCumulativeMaterialCounts.formatQty(cumulativeMaterialCounts.inverters), Icons.electric_bolt_rounded, const Color(0xFF7C3AED)),
                      _buildMetricCard('ACDB / DCDB', SubVendorCumulativeMaterialCounts.formatQty(cumulativeMaterialCounts.acdbDcdb), Icons.electrical_services_rounded, const Color(0xFFD97706)),
                      _buildMetricCard('Cables', SubVendorCumulativeMaterialCounts.formatQty(cumulativeMaterialCounts.cables), Icons.cable_rounded, const Color(0xFF0D9488)),
                      _buildMetricCard('GI Structure', SubVendorCumulativeMaterialCounts.formatQty(cumulativeMaterialCounts.giStructure), Icons.foundation_rounded, const Color(0xFF475569)),
                      _buildMetricCard('Other Materials', SubVendorCumulativeMaterialCounts.formatQty(cumulativeMaterialCounts.otherMaterials), Icons.category_outlined, const Color(0xFF0D2B6F)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // SECTION E: SETTLEMENT SUMMARY
          _buildSectionHeader('E. SETTLEMENT SUMMARY (OPTION A)', Icons.payments_outlined, const Color(0xFF047857)),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildSettlementRow('Total Actual Realized Collections', _currency.format(effectiveCollection), isPositive: true),
                  _buildSettlementRow('Less: Site Material Cost (Net of Returns)', '- ${_currency.format(calc.siteMaterialCost)}', isPositive: false),
                  if (calc.outwardMaterialCost > 0)
                    _buildSettlementRow('Less: Unallocated Material Outwards (Inventory)', '- ${_currency.format(calc.outwardMaterialCost)}', isPositive: false),
                  if (calc.directVendorPayments > 0)
                    _buildSettlementRow('Add: Direct Material Payments Paid to SIYA', '+ ${_currency.format(calc.directVendorPayments)}', isPositive: true),
                  if (calc.directAdvanceRefunds > 0)
                    _buildSettlementRow('Add: Direct Advance Refunds Received', '+ ${_currency.format(calc.directAdvanceRefunds)}', isPositive: true),
                  _buildSettlementRow('Less: SIYA Platform Charges (₹1,000/kW)', '- ${_currency.format(vendorCharges)}', isPositive: false),
                  _buildSettlementRow('Less: Statutory Net GST Liability (70:30 - Combined ITC)', '- ${_currency.format(calc.netGstLiability)}', isPositive: false),
                  _buildSettlementRow('Less: Other Approved Site Expenses', '- ${_currency.format(otherExpenses)}', isPositive: false),
                  _buildSettlementRow('Less: Approved Contractual GST Recovery', '- ${_currency.format(approvedGstRecovery)}', isPositive: false),
                  _buildSettlementRow('Less: Previous Advances & Bank Payouts', '- ${_currency.format(previousPayments)}', isPositive: false),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isPayable ? 'FINAL SUB-VENDOR PAYABLE' : 'AMOUNT RECOVERABLE FROM SUB-VENDOR',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isPayable ? const Color(0xFF047857) : Colors.red.shade800,
                        ),
                      ),
                      Text(
                        _currency.format(finalBalance.abs()),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: isPayable ? const Color(0xFF047857) : Colors.red.shade800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // QUICK ACTION BUTTONS
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ElevatedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf, size: 16),
                    label: const Text('Download Ledger PDF'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D2B6F),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                    onPressed: () => SubVendorPdfService.printOrShareVendorOverallStatement(s, vendor: widget.vendor),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.calculate, size: 16),
                    label: const Text('Settlement Calculator'),
                    onPressed: _openSettlementCalculator,
                  ),
                  if (widget.isAdmin) ...[
                    ElevatedButton.icon(
                      icon: const Icon(Icons.payment, size: 16),
                      label: const Text('Record Payout'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onPressed: _openRecordPayoutDialog,
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.gavel, size: 16),
                      label: const Text('Record Contractual GST Recovery'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onPressed: () async {
                        final rec = await showDialog<bool>(
                          context: context,
                          builder: (_) => RecordVendorGstRecoveryDialog(
                            vendor: widget.vendor,
                            assignments: _assignments,
                          ),
                        );
                        if (rec == true) _loadAllVendorData();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, Color color) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color, letterSpacing: 0.5),
        ),
      ],
    );
  }

  Widget _buildBannerFormulaChip(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.white70)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: valueColor)),
        ],
      ),
    );
  }

  Widget _buildMetricCard(String title, String value, IconData icon, Color color, {String? subtitle}) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.shade100,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: color.withOpacity(0.12),
                child: Icon(icon, size: 14, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 2: LOAN ACCOUNT
  // ============================================================================

  Widget _buildLoanAccountTab() {
    final s = _summary;
    final activeLoanAssigns = SubVendorFinancialEngine.filterActiveAssignments(
      _assignments,
      vendorId: widget.vendor.id,
    );
    final totalSanc = s?.totalLoanSanctioned ?? 0.0;
    final totalCred = s?.totalLoanCredited ?? 0.0;
    final totalPend = s?.totalLoanPendingCredit ?? 0.0;
    final expected90 = SubVendorFinancialEngine.sumPaise(activeLoanAssigns, (a) => a.expectedLoan);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // KPI SUMMARY
          Row(
            children: [
              Expanded(child: _buildMetricCard('Expected 90% Loan', _currency.format(expected90), Icons.pie_chart, const Color(0xFF2563EB))),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard('Loan Sanctioned', _currency.format(totalSanc), Icons.check_circle_outline, const Color(0xFF059669))),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard('Actual Bank Credited', _currency.format(totalCred), Icons.account_balance_wallet, const Color(0xFF047857))),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard('Pending Loan Credit', _currency.format(totalPend), Icons.hourglass_top, const Color(0xFFD97706))),
            ],
          ),
          const SizedBox(height: 16),

          // ACTIONS BAR
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'SITE-WISE BANK LOAN & CREDIT LEDGER',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
              ),
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.download, size: 16),
                    label: const Text('Export Loan CSV'),
                    onPressed: _exportLoanCollectionCsv,
                  ),
                  if (widget.isAdmin) ...[
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add_circle, size: 16),
                      label: const Text('Record Bank Credit'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _openRecordPaymentDialog,
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // DATA TABLE
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                dataRowMinHeight: 48,
                dataRowMaxHeight: 56,
                columns: const [
                  DataColumn(label: Text('Customer / Site', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Payment Type', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Bank & App ID', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Sanction (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Expected 90% (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Credited (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Pending (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('10% Diff Status', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Loan Status', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                ],
                rows: activeLoanAssigns.map((a) {
                  final expected = a.expectedLoan;
                  final diff10 = a.remaining10;
                  final diffRecv = a.totalCashReceived >= diff10;

                  return DataRow(
                    cells: [
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(a.customerName ?? 'Site', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text('CA: ${a.consumerNo ?? "N/A"}  •  ${a.siteCapacityKw} kW', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: a.isBankLoan ? Colors.indigo.shade50 : Colors.teal.shade50,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            a.paymentType,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: a.isBankLoan ? Colors.indigo.shade800 : Colors.teal.shade800,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(a.loanBankName ?? 'State Bank of India', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            Text(a.loanApplicationId ?? 'Not Assigned', style: const TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                      ),
                      DataCell(Text(_currency.format(a.loanSanctionedAmount), style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_currency.format(expected), style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB), fontWeight: FontWeight.w600))),
                      DataCell(Text(_currency.format(a.totalLoanCredited), style: const TextStyle(fontSize: 12, color: Color(0xFF047857), fontWeight: FontWeight.bold))),
                      DataCell(
                        Text(
                          _currency.format(a.loanPendingCredit),
                          style: TextStyle(
                            fontSize: 12,
                            color: a.loanPendingCredit > 0 ? const Color(0xFFD97706) : Colors.grey,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: diffRecv ? Colors.green.shade50 : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            diffRecv ? '10% Paid' : '10% Pending (${_currency.format(diff10 - a.totalCashReceived)})',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: diffRecv ? Colors.green.shade800 : Colors.amber.shade900),
                          ),
                        ),
                      ),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: a.loanStatus == 'Fully Credited' ? Colors.green.shade50 : Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            a.loanStatus,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: a.loanStatus == 'Fully Credited' ? Colors.green.shade800 : Colors.blue.shade800,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_red_eye, size: 18, color: Color(0xFF0D2B6F)),
                              tooltip: 'Site Loan Drill-Down',
                              onPressed: () => _openSiteDrillDownDialog(a),
                            ),
                            if (widget.isAdmin)
                              IconButton(
                                icon: const Icon(Icons.add_card, size: 18, color: Color(0xFF047857)),
                                tooltip: 'Add Bank Credit Installment',
                                onPressed: () async {
                                  final recorded = await showDialog<bool>(
                                    context: context,
                                    builder: (_) => RecordCustomerPaymentDialog(
                                      assignment: a,
                                      initialCategory: 'BANK_LOAN',
                                    ),
                                  );
                                  if (recorded == true) _loadAllVendorData();
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 3: MATERIAL ACCOUNT
  // ============================================================================

  Widget _buildMaterialAccountTab() {
    final calc = _computeCentralSettlement();

    final customerNameByAssign = {
      for (final a in _assignments) a.id: a.customerName ?? 'Site',
    };
    final unifiedMaterials = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: _materials,
      materialOutwards: _materialOutwards,
      accountLedgerEntries: _accountLedgerEntries,
      vendorNameById: {widget.vendor.id: widget.vendor.name},
      customerNameByAssignmentId: customerNameByAssign,
      vendorIdFilter: widget.vendor.id,
    );

    final m5Total = unifiedMaterials.material5Total;
    final m18Total = unifiedMaterials.material18Total;
    final otherGstTotal = unifiedMaterials.otherAndZeroGstTotal;
    final totalInputGst = unifiedMaterials.totalInputGst;
    final totalMaterialCost = calc.combinedMaterialCost;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // SUMMARY CARDS (Includes BOTH Site Materials + Material Outward Dispatches by GST %)
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  '5% Solar Modules & Inverters',
                  _currency.format(m5Total),
                  Icons.solar_power,
                  const Color(0xFF0284C7),
                  subtitle: '5% GST: ${_currency.format(unifiedMaterials.material5Gst)}',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  '18% Solar BOS & Structures',
                  _currency.format(m18Total),
                  Icons.construction,
                  const Color(0xFF7C3AED),
                  subtitle: '18% GST: ${_currency.format(unifiedMaterials.material18Gst)}',
                ),
              ),
              const SizedBox(width: 12),
              if (otherGstTotal.abs() > 0.01) ...[
                Expanded(
                  child: _buildMetricCard(
                    '0% / Other GST Items',
                    _currency.format(otherGstTotal),
                    Icons.category_outlined,
                    const Color(0xFF9333EA),
                    subtitle: 'Non-5%/18% & Unitemized',
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: _buildMetricCard(
                  'Total Material Input GST',
                  _currency.format(totalInputGst),
                  Icons.receipt_long,
                  const Color(0xFF059669),
                  subtitle: 'Site: ${_currency.format(unifiedMaterials.siteGstTotal)} | Outward: ${_currency.format(unifiedMaterials.outwardGstTotal)}',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  'Combined Material Deducted',
                  _currency.format(totalMaterialCost),
                  Icons.inventory_2,
                  const Color(0xFFDC2626),
                  subtitle: 'Site: ${_currency.format(calc.siteMaterialCost)} | Outward: ${_currency.format(calc.outwardMaterialCost)}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'ITEMIZED MATERIAL DISPATCH & RETURN REGISTER',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
              ),
              Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.download, size: 16),
                    label: const Text('Export Material CSV'),
                    onPressed: _exportMaterialPurchaseGstCsv,
                  ),
                  if (widget.isAdmin) ...[
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Issue Material'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D2B6F),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        if (_assignments.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Please assign a site first before issuing material.')),
                          );
                          return;
                        }
                        final recorded = await showDialog<bool>(
                          context: context,
                          builder: (_) => IssueReturnMaterialDialog(
                            assignment: _assignments.first,
                            transactionType: 'ISSUE',
                          ),
                        );
                        if (recorded == true) _loadAllVendorData();
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (unifiedMaterials.entries.isEmpty)
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Column(
                    children: const [
                      Icon(Icons.inventory_2_outlined, size: 48, color: Colors.grey),
                      SizedBox(height: 8),
                      const Text('No Material Transactions Recorded Yet', style: TextStyle(fontWeight: FontWeight.bold)),
                      const Text('Materials issued from warehouse or outwards will appear here item-by-item.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            )
          else
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                  dataRowMinHeight: 46,
                  dataRowMaxHeight: 52,
                  columns: const [
                    DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Item Name', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Source / Category', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Ref / Remarks', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Site / Customer', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Type', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Qty', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Rate (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('GST %', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Taxable (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('GST (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Net Total (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  ],
                  rows: unifiedMaterials.entries.map((e) {
                    final sign = e.isReturn ? -1.0 : 1.0;
                    final badgeColor = e.isReturn
                        ? Colors.orange
                        : (e.isOutward ? Colors.amber : Colors.blue);

                    return DataRow(
                      cells: [
                        DataCell(Text(_dateFormat.format(e.transactionDate), style: const TextStyle(fontSize: 12))),
                        DataCell(Text(e.itemName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                        DataCell(Text(e.isOutward ? e.sourceLabel : e.itemCategory, style: const TextStyle(fontSize: 11, color: Colors.grey))),
                        DataCell(Text(e.referenceNo ?? e.remarks ?? '-', style: const TextStyle(fontSize: 11))),
                        DataCell(
                          widget.isAdmin &&
                                  (e.originalOutward != null ||
                                      e.originalSiteMaterial != null ||
                                      e.originalLedgerEntry != null)
                              ? InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => _linkDashboardMaterialToSite(e),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: (e.customerName != null && e.customerName!.isNotEmpty)
                                          ? const Color(0xFFECFDF5)
                                          : const Color(0xFFE0F2FE),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: (e.customerName != null && e.customerName!.isNotEmpty)
                                            ? const Color(0xFFA7F3D0)
                                            : const Color(0xFF7DD3FC),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          (e.customerName != null && e.customerName!.isNotEmpty)
                                              ? Icons.edit_location_alt_outlined
                                              : Icons.add_location_alt_outlined,
                                          size: 13,
                                          color: (e.customerName != null && e.customerName!.isNotEmpty)
                                              ? const Color(0xFF047857)
                                              : const Color(0xFF0284C7),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          (e.customerName != null && e.customerName!.isNotEmpty)
                                              ? e.customerName!
                                              : 'Link Site',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: (e.customerName != null && e.customerName!.isNotEmpty)
                                                ? const Color(0xFF047857)
                                                : const Color(0xFF0284C7),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : Text(e.customerName ?? (e.isOutward ? 'Outward Dispatch' : 'Site'), style: const TextStyle(fontSize: 12)),
                        ),
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: badgeColor.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              e.isReturn ? 'RETURN' : (e.isOutward ? 'OUTWARD' : 'ISSUE'),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: badgeColor.shade800,
                              ),
                            ),
                          ),
                        ),
                        DataCell(Text('${e.isReturn ? "-" : ""}${e.quantity} ${e.unit}', style: const TextStyle(fontSize: 12))),
                        DataCell(Text(_currency.format(e.unitRate), style: const TextStyle(fontSize: 12))),
                        DataCell(Text('${e.gstRate.toStringAsFixed(0)}%', style: const TextStyle(fontSize: 12))),
                        DataCell(Text(_currency.format(sign * e.taxableAmount), style: const TextStyle(fontSize: 12))),
                        DataCell(Text(_currency.format(sign * e.gstAmount), style: const TextStyle(fontSize: 12, color: Color(0xFF047857)))),
                        DataCell(
                          Text(
                            _currency.format(sign * e.totalAmount),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: e.isReturn ? Colors.orange.shade800 : Colors.red.shade800,
                            ),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 4: GST ACCOUNT
  // ============================================================================

  Future<void> _linkDashboardMaterialToSite(UnifiedSubVendorMaterialEntry entry) async {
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
      subtitle: '${entry.itemName} | ${widget.vendor.name}',
      vendorId: widget.vendor.id,
      vendors: [widget.vendor],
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
              : 'Moved ${outward.outwardNumber} back to Warehouse';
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
              : 'Unlinked ledger outward back to Warehouse';
        }
      },
    );

    if (saved && mounted) {
      await _loadAllVendorData();
      if (mounted && feedback != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(feedback!), backgroundColor: const Color(0xFF047857)),
        );
      }
    }
  }

  Widget _buildGstAccountTab() {
    final s = _summary;
    final activeAssigns = SubVendorFinancialEngine.filterActiveAssignments(
      _assignments,
      vendorId: widget.vendor.id,
    );
    // Statutory 70:30 Composite Output GST Breakdown from VendorFinancialSummary
    final totalCustomerOutputGst = s?.totalOutputGst ??
        SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.gstBreakdown.totalGstIncluded);
    final totalGoodsGst5 = s?.totalOutputGst5On70 ??
        SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.gstBreakdown.gst5);
    final totalGoodTaxable70 =
        SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.gstBreakdown.taxable70);
    final totalServicesGst18 = s?.totalOutputGst18On30 ??
        SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.gstBreakdown.gst18);
    final totalServicesTaxable30 =
        SubVendorFinancialEngine.sumPaise(activeAssigns, (a) => a.gstBreakdown.taxable30);

    // Material Input GST & ITC (Site Allocated + Material Outwards via central summary)
    final unifiedForGst = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: _materials,
      materialOutwards: _materialOutwards,
      accountLedgerEntries: _accountLedgerEntries,
      vendorNameById: {widget.vendor.id: widget.vendor.name},
      vendorIdFilter: widget.vendor.id,
    );
    final activeSiteMats = SubVendorFinancialEngine.filterActiveSiteMaterials(
      _materials,
      vendorId: widget.vendor.id,
    );
    final totalMaterialGst = unifiedForGst.totalInputGst;
    final totalEligibleItc = s?.totalEligibleInputGst ??
        SubVendorFinancialEngine.classifySiteMaterialsGst(activeSiteMats).totalEligibleInputGst;
    final totalOutwardItc = s?.totalOutwardInputGst ?? 0.0;
    final totalIneligibleGst =
        SubVendorFinancialEngine.classifySiteMaterialsGst(activeSiteMats).totalIneligibleInputGst;
    final estimatedGstDiff = s?.totalNetGstLiability ??
        SubVendorFinancialEngine.round2(
          (totalCustomerOutputGst - totalEligibleItc - totalOutwardItc) > 0
              ? (totalCustomerOutputGst - totalEligibleItc - totalOutwardItc)
              : 0.0,
        );

    // Contractual Recoveries
    final approvedGstRecovery = s?.totalApprovedGstRecovery ??
        SubVendorFinancialEngine.sumPaise(
          _gstRecoveries.where((r) => r.isApproved || r.isCollected),
          (r) => r.totalRecovery,
        );
    final actualGstRecoveryCollected = SubVendorFinancialEngine.sumPaise(
      _gstRecoveries.where((r) => r.isCollected),
      (r) => r.totalRecovery,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // STATUTORY 70:30 RULE BANNER
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Color(0xFF1D4ED8)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Statutory 70:30 Composite Rule: 70% of quotation value is classified under 5% GST (Goods: ${_currency.format(totalGoodTaxable70)} taxable, ${_currency.format(totalGoodsGst5)} GST); 30% is classified under 18% GST (Services/BOS: ${_currency.format(totalServicesTaxable30)} taxable, ${_currency.format(totalServicesGst18)} GST). Total Customer Output GST: ${_currency.format(totalCustomerOutputGst)}.',
                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E3A8A)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // SUMMARY CARDS
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildMetricCard('Customer Output GST (70:30)', _currency.format(totalCustomerOutputGst), Icons.receipt_long, const Color(0xFF7C3AED)),
              _buildMetricCard('Material Input GST', _currency.format(totalMaterialGst), Icons.input, const Color(0xFF0284C7), subtitle: 'Site: ${_currency.format(unifiedForGst.siteGstTotal)} | Outward: ${_currency.format(unifiedForGst.outwardGstTotal)}'),
              _buildMetricCard('Site Allocated ITC', _currency.format(totalEligibleItc), Icons.assignment_turned_in, const Color(0xFF047857)),
              if (totalOutwardItc > 0)
                _buildMetricCard('Unallocated Outward ITC', _currency.format(totalOutwardItc), Icons.local_shipping_outlined, const Color(0xFF059669)),
              _buildMetricCard('Ineligible Input GST', _currency.format(totalIneligibleGst), Icons.block, const Color(0xFF64748B)),
              _buildMetricCard('Net GST Payable (Output - All ITC)', _currency.format(estimatedGstDiff), Icons.compare_arrows, const Color(0xFFB45309)),
              _buildMetricCard('Approved Contractual Recovery', _currency.format(approvedGstRecovery), Icons.gavel, const Color(0xFF4C1D95)),
              _buildMetricCard('Actual Recovery Collected', _currency.format(actualGstRecoveryCollected), Icons.check_circle, const Color(0xFF059669)),
            ],
          ),
          const SizedBox(height: 16),

          // STATUTORY DIFFERENCE DISCLAIMER NOTICE
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Important Compliance Rule: The Estimated GST Difference (${_currency.format(estimatedGstDiff)}) is an informational statutory tax reconciliation figure. It is NOT automatically charged or debited to the Sub-Vendor. Any commercial Sub-Vendor GST recovery must be approved by Admin under contractual terms with proper documentation.',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // CONTRACTUAL GST RECOVERIES TABLE (ADMIN CONTROLLED)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: const [
                  Icon(Icons.gavel, size: 18, color: Color(0xFF7C3AED)),
                  SizedBox(width: 8),
                  Text(
                    'CONTRACTUAL SUB-VENDOR GST RECOVERIES (ADMIN CONTROLLED)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                  ),
                ],
              ),
              if (widget.isAdmin)
                ElevatedButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Record Contractual Recovery'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final rec = await showDialog<bool>(
                      context: context,
                      builder: (_) => RecordVendorGstRecoveryDialog(
                        vendor: widget.vendor,
                        assignments: _assignments,
                      ),
                    );
                    if (rec == true) _loadAllVendorData();
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),

          if (_gstRecoveries.isEmpty)
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    'No contractual GST recovery entries recorded yet. (Commercial recoveries require Admin approval).',
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ),
              ),
            )
          else
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                  dataRowMinHeight: 44,
                  dataRowMaxHeight: 50,
                  columns: const [
                    DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Customer / Site', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Taxable (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('GST Rate', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('GST Amount (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Total Recovery (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Invoice No', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                    DataColumn(label: Text('Remarks', style: TextStyle(fontWeight: FontWeight.bold))),
                  ],
                  rows: _gstRecoveries.map((r) {
                    return DataRow(
                      cells: [
                        DataCell(Text(_dateFormat.format(r.recoveryDate), style: const TextStyle(fontSize: 12))),
                        DataCell(Text(r.customerName ?? 'Site', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                        DataCell(Text(_currency.format(r.taxableValue), style: const TextStyle(fontSize: 12))),
                        DataCell(Text('${r.gstRate}%', style: const TextStyle(fontSize: 12))),
                        DataCell(Text(_currency.format(r.gstAmount), style: const TextStyle(fontSize: 12, color: Color(0xFF7C3AED)))),
                        DataCell(Text(_currency.format(r.totalRecovery), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)))),
                        DataCell(Text(r.invoiceNumber ?? '-', style: const TextStyle(fontSize: 11))),
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: r.isApproved ? Colors.green.shade50 : (r.isCollected ? Colors.blue.shade50 : Colors.amber.shade50),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              r.recoveryStatus,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: r.isApproved ? Colors.green.shade800 : (r.isCollected ? Colors.blue.shade800 : Colors.amber.shade900),
                              ),
                            ),
                          ),
                        ),
                        DataCell(Text(r.remarks ?? '-', style: const TextStyle(fontSize: 11))),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          const SizedBox(height: 24),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'SITE-WISE 70:30 GST BREAKDOWN & AUDIT TABLE',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.download, size: 16),
                label: const Text('Export Output vs Input GST CSV'),
                onPressed: _exportOutputVsInputGstCsv,
              ),
            ],
          ),
          const SizedBox(height: 12),

          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                dataRowMinHeight: 46,
                dataRowMaxHeight: 52,
                columns: const [
                  DataColumn(label: Text('Customer / Site', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Capacity (kW)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Gross Billing (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('70% Goods (5%)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('30% Services (18%)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Total Output GST (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Material Input GST (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Eligible ITC (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Estimated GST Diff (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                ],
                rows: activeAssigns.map((a) {
                  final gross = a.effectiveSiteAmount;
                  final gst = a.gstBreakdown;

                  final siteMats = [
                    ..._materials.where((m) => m.assignmentId == a.id),
                    ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
                      _materialOutwards,
                      assignmentIdFilter: a.id,
                    ),
                  ];
                  final matBreak = SubVendorFinancialEngine.classifySiteMaterialsGst(siteMats);
                  final double inGst = matBreak.totalInvoiceGst;
                  final double eligibleItc = matBreak.totalEligibleInputGst;
                  final estDiff = SubVendorFinancialEngine.round2(gst.totalGstIncluded - eligibleItc);

                  return DataRow(
                    cells: [
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(a.customerName ?? 'Site', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text('CA: ${a.consumerNo ?? "N/A"}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                      DataCell(Text('${a.siteCapacityKw} kW', style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_currency.format(gross), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                      DataCell(Text('${_currency.format(gst.taxable70)} (${_currency.format(gst.gst5)})', style: const TextStyle(fontSize: 11))),
                      DataCell(Text('${_currency.format(gst.taxable30)} (${_currency.format(gst.gst18)})', style: const TextStyle(fontSize: 11))),
                      DataCell(Text(_currency.format(gst.totalGstIncluded), style: const TextStyle(fontSize: 12, color: Color(0xFF7C3AED), fontWeight: FontWeight.bold))),
                      DataCell(Text(_currency.format(inGst), style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_currency.format(eligibleItc), style: const TextStyle(fontSize: 12, color: Color(0xFF047857), fontWeight: FontWeight.w600))),
                      DataCell(
                        Text(
                          _currency.format(estDiff),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: estDiff >= 0 ? const Color(0xFFB45309) : const Color(0xFF047857),
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 5: SIYA VENDOR CHARGES
  // ============================================================================

  Widget _buildVendorChargesTab() {
    final s = _summary;
    final totalKw = s?.totalCapacityKw ?? 0.0;
    final totalCharges = s?.totalVendorCharges ?? 0.0;
    final totalExpenses = s?.totalOtherExpenses ?? 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: const [
                Icon(Icons.bolt, color: Color(0xFFD97706)),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'SIYA Platform Management Fee: Standard ₹1,000 per installed kW. Calculated directly from approved site capacity.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(child: _buildMetricCard('Total Assigned kW', '${totalKw.toStringAsFixed(1)} kW', Icons.speed, const Color(0xFF1E3A8A))),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard('Platform Rate', '${_currency.format(widget.vendor.defaultRatePerKw)}/kW', Icons.currency_rupee, const Color(0xFFD97706))),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard('SIYA Vendor Charges', _currency.format(totalCharges), Icons.bolt, const Color(0xFFEA580C))),
              const SizedBox(width: 12),
              Expanded(child: _buildMetricCard('Other Approved Expenses', _currency.format(totalExpenses), Icons.receipt, const Color(0xFF475569))),
            ],
          ),
          const SizedBox(height: 16),

          const Text(
            'SITE-BY-SITE CHARGES AUDIT REGISTER',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
          ),
          const SizedBox(height: 12),

          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                dataRowMinHeight: 46,
                dataRowMaxHeight: 52,
                columns: const [
                  DataColumn(label: Text('Customer / Site', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Installed kW', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Rate / kW (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('SIYA Fee (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Other Expenses (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Total Deductible (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                  DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                ],
                rows: SubVendorFinancialEngine.filterActiveAssignments(
                  _assignments,
                  vendorId: widget.vendor.id,
                ).map((a) {
                  final charges = SubVendorFinancialEngine.round2(a.siteCapacityKw * a.ratePerKw);
                  final expenses = SubVendorFinancialEngine.round2(a.otherExpenses);
                  final totalDeduct = SubVendorFinancialEngine.round2(charges + expenses);

                  return DataRow(
                    cells: [
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(a.customerName ?? 'Site', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text('CA: ${a.consumerNo ?? "N/A"}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                      DataCell(Text('${a.siteCapacityKw} kW', style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_currency.format(a.ratePerKw), style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_currency.format(charges), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFEA580C)))),
                      DataCell(Text(_currency.format(expenses), style: const TextStyle(fontSize: 12))),
                      DataCell(Text(_currency.format(totalDeduct), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: a.financialApproved ? Colors.green.shade50 : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            a.financialApproved ? 'Approved' : 'Pending Approval',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: a.financialApproved ? Colors.green.shade800 : Colors.amber.shade900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 6: PAYMENT & FINAL SETTLEMENT
  // ============================================================================

  Widget _buildPaymentSettlementTab() {
    final s = _summary;
    if (s == null) return const Center(child: Text('No data'));

    final calc = _computeCentralSettlement();
    final effectiveCollection = calc.effectiveCollection;
    final vendorCharges = calc.vendorCharges;
    final otherExpenses = calc.otherExpenses;

    // Statutory Net GST Liability (70:30 Output GST on quotation - Combined Material & Outward ITC)
    final activeForGst = SubVendorFinancialEngine.filterActiveAssignments(
      _assignments,
      vendorId: widget.vendor.id,
    );
    final totalCustomerOutputGst = calc.totalCustomerOutputGst;
    final totalGoodTaxable70 = activeForGst.fold<double>(0.0, (acc, a) => acc + a.gstBreakdown.taxable70);
    final totalGoodsGst5 = activeForGst.fold<double>(0.0, (acc, a) => acc + a.gstBreakdown.gst5);
    final totalServicesTaxable30 = activeForGst.fold<double>(0.0, (acc, a) => acc + a.gstBreakdown.taxable30);
    final totalServicesGst18 = activeForGst.fold<double>(0.0, (acc, a) => acc + a.gstBreakdown.gst18);
    final totalEligibleItc = calc.totalEligibleItc;
    final totalOutwardItc = s.totalOutwardInputGst;
    final netGstLiability = calc.netGstLiability;

    final approvedGstRecovery = calc.approvedGstRecovery;
    final previousPayments = calc.totalAdvancesPaid;

    final netEntitlement = calc.netEntitlement;
    final finalAmount = calc.finalBalance;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // STATUTORY 70:30 GST CALCULATION (ON QUOTATION)
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'STATUTORY 70:30 GST CALCULATION (ON QUOTATION)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF93C5FD)),
                        ),
                        child: const Text('Notification No. 24/2018 Statutory Rule', style: TextStyle(fontSize: 10, color: Color(0xFF1D4ED8), fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildSettlementRow('Total Site Quotation (Statutory Output GST Basis)', _currency.format(s.totalSiteAmount), isPositive: true),
                  _buildSettlementRow('  • 70% Goods Taxable (${_currency.format(totalGoodTaxable70)}) @ 5% GST', _currency.format(totalGoodsGst5)),
                  _buildSettlementRow('  • 30% Services Taxable (${_currency.format(totalServicesTaxable30)}) @ 18% GST', _currency.format(totalServicesGst18)),
                  _buildSettlementRow('Total Customer Statutory Output GST (70:30)', _currency.format(totalCustomerOutputGst), isBold: true),
                  _buildSettlementRow('Less: Site-Allocated Input GST Credit (ITC)', '- ${_currency.format(totalEligibleItc)}', isPositive: false),
                  if (totalOutwardItc > 0)
                    _buildSettlementRow('Less: Unallocated Material Outward ITC', '- ${_currency.format(totalOutwardItc)}', isPositive: false),
                  const Divider(height: 16),
                  _buildSettlementRow('Statutory Net GST Payable to Govt (Deducted from Settlement Below)', _currency.format(netGstLiability), isBold: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // CONTRACTUAL DEDUCTIONS AUDIT CARD
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'OPTION A: FINAL CONTRACTUAL SETTLEMENT BREAKDOWN',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFF86EFAC)),
                        ),
                        child: const Text('Contract Standard Formula', style: TextStyle(fontSize: 11, color: Color(0xFF166534), fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _buildSettlementRow('Total Realized Collections (Loan Credited + Cash Received)', _currency.format(effectiveCollection), isPositive: true),
                  _buildSettlementRow('Less: Site Materials Issued (Net of Returns)', '- ${_currency.format(calc.siteMaterialCost)}', isPositive: false),
                  if (calc.outwardMaterialCost > 0)
                    _buildSettlementRow('Less: Unallocated Material Outwards (Inventory)', '- ${_currency.format(calc.outwardMaterialCost)}', isPositive: false),
                  if (calc.directVendorPayments > 0)
                    _buildSettlementRow('Add: Direct Material Payments Paid to SIYA', '+ ${_currency.format(calc.directVendorPayments)}', isPositive: true),
                  if (calc.directAdvanceRefunds > 0)
                    _buildSettlementRow('Add: Direct Advance Refunds Received', '+ ${_currency.format(calc.directAdvanceRefunds)}', isPositive: true),
                  _buildSettlementRow('Less: SIYA Vendor Charges (₹1,000/kW)', '- ${_currency.format(vendorCharges)}', isPositive: false),
                  _buildSettlementRow('Less: Statutory Net GST Liability (70:30 Rule - Combined ITC)', '- ${_currency.format(netGstLiability)}', isPositive: false),
                  if (approvedGstRecovery > 0)
                    _buildSettlementRow('Less: Approved Contractual GST Recovery', '- ${_currency.format(approvedGstRecovery)}', isPositive: false),
                  if (otherExpenses > 0)
                    _buildSettlementRow('Less: Other Approved Site Expenses', '- ${_currency.format(otherExpenses)}', isPositive: false),
                  const Divider(height: 20),
                  _buildSettlementRow('Sub-Vendor Net Entitlement', _currency.format(netEntitlement), isBold: true),
                  _buildSettlementRow('Less: Previous Advances & Disbursals Paid', '- ${_currency.format(previousPayments)}', isPositive: false),
                  const Divider(height: 24, thickness: 1.5),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        finalAmount >= 0 ? 'FINAL AMOUNT PAYABLE TO SUB-VENDOR' : 'AMOUNT RECOVERABLE FROM SUB-VENDOR',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: finalAmount >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                        ),
                      ),
                      Text(
                        _currency.format(finalAmount.abs()),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: finalAmount >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // PREVIOUS PAYOUTS / ADVANCES TABLE
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'DISBURSED ADVANCES & SETTLEMENT PAYOUTS',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
              ),
              if (widget.isAdmin)
                ElevatedButton.icon(
                  icon: const Icon(Icons.payment, size: 16),
                  label: const Text('Record Payout'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF047857),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _openRecordPayoutDialog,
                ),
            ],
          ),
          const SizedBox(height: 12),

          if (_payouts.isEmpty)
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Column(
                    children: const [
                      Icon(Icons.payments_outlined, size: 36, color: Colors.grey),
                      SizedBox(height: 6),
                      Text('No payouts recorded yet.', style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
            )
          else
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                  columns: [
                    const DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                    const DataColumn(label: Text('Site / Assignment', style: TextStyle(fontWeight: FontWeight.bold))),
                    const DataColumn(label: Text('Amount (₹)', style: TextStyle(fontWeight: FontWeight.bold))),
                    const DataColumn(label: Text('Payment Mode', style: TextStyle(fontWeight: FontWeight.bold))),
                    const DataColumn(label: Text('Reference / UTR', style: TextStyle(fontWeight: FontWeight.bold))),
                    const DataColumn(label: Text('Notes', style: TextStyle(fontWeight: FontWeight.bold))),
                    const DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                    if (widget.isAdmin)
                      const DataColumn(label: Text('Action', style: TextStyle(fontWeight: FontWeight.bold))),
                  ],
                  rows: _payouts.map((p) {
                    return DataRow(
                      cells: [
                        DataCell(Text(_dateFormat.format(p.payoutDate))),
                        DataCell(Text(p.customerName ?? 'General Vendor Advance')),
                        DataCell(Text(_currency.format(p.amount), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF047857)))),
                        DataCell(Text(p.paymentMode)),
                        DataCell(Text(p.referenceNumber ?? '-')),
                        DataCell(Text(p.remarks ?? '-')),
                        DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.green.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(p.status, style: TextStyle(color: Colors.green.shade800, fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        if (widget.isAdmin)
                          DataCell(
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              tooltip: 'Delete this payout / advance',
                              onPressed: () => _deletePayoutConfirm(p),
                            ),
                          ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSettlementRow(String label, String value, {bool isPositive = true, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 13, fontWeight: isBold ? FontWeight.bold : FontWeight.normal, color: const Color(0xFF334155))),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: isPositive ? const Color(0xFF047857) : Colors.red.shade700,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 7: SITE-WISE DRILL DOWN
  // ============================================================================

  Widget _buildSiteDrillDownTab() {
    final filtered = _assignments.where((a) {
      final q = _siteSearch.toLowerCase();
      return q.isEmpty ||
          (a.customerName?.toLowerCase().contains(q) ?? false) ||
          (a.consumerNo?.toLowerCase().contains(q) ?? false);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // SEARCH BAR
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
                  hintText: 'Search site by Customer Name or Consumer No...',
                  prefixIcon: Icon(Icons.search),
                  border: InputBorder.none,
                ),
                onChanged: (val) => setState(() => _siteSearch = val),
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (filtered.isEmpty)
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Column(
                    children: const [
                      Icon(Icons.layers_clear, size: 48, color: Colors.grey),
                      SizedBox(height: 8),
                      Text('No assigned sites match your search.', style: TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final a = filtered[index];
                final detail = _summary?.siteDetails.firstWhere(
                  (d) => d.assignment.id == a.id,
                  orElse: () => SiteFinancialDetail.compute(
                    assignment: a,
                    materials: [
                      ..._materials.where((m) => m.assignmentId == a.id),
                      ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
                        _materialOutwards,
                        assignmentIdFilter: a.id,
                      ),
                    ],
                    payouts: _payouts
                        .where((p) =>
                            (p.assignmentId == a.id ||
                                ((_summary?.totalAssignedSites ?? 0) == 1 && p.assignmentId == null)) &&
                            SubVendorFinancialEngine.isDisbursedPayout(p))
                        .toList(),
                    customerPayments: _customerPayments.where((cp) => cp.assignmentId == a.id).toList(),
                    gstRecoveries: _gstRecoveries.where((r) => r.assignmentId == a.id).toList(),
                    includeUnlinkedPayouts: (_summary?.totalAssignedSites ?? 0) == 1,
                  ),
                );

                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: Colors.grey.shade300),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openSiteDrillDownDialog(a),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFFE0F2FE),
                                child: Icon(Icons.solar_power, color: Color(0xFF0D2B6F), size: 18),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      a.customerName ?? 'Customer Site',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                    Text(
                                      'Consumer No: ${a.consumerNo ?? "N/A"}  •  ${a.siteCapacityKw} kW System  •  Status: ${a.status}',
                                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ),
                              if (widget.isAdmin) ...[
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.edit_document, size: 13),
                                  label: const Text('Edit Quotation', style: TextStyle(fontSize: 11)),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF0D2B6F),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () async {
                                    final ok = await showEditSiteQuotationDialog(context, a);
                                    if (ok) _loadAllVendorData();
                                  },
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.edit, size: 13),
                                  label: const Text('Edit Capacity', style: TextStyle(fontSize: 11)),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: const Color(0xFF0284C7),
                                    side: const BorderSide(color: Color(0xFF7DD3FC)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  ),
                                  onPressed: () async {
                                    final ok = await showEditSiteCapacityDialog(context, a);
                                    if (ok) _loadAllVendorData();
                                  },
                                ),
                                const SizedBox(width: 8),
                              ],
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: a.loanStatus == 'Fully Credited' ? Colors.green.shade50 : Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  a.paymentType,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: a.loanStatus == 'Fully Credited' ? Colors.green.shade800 : Colors.blue.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          Wrap(
                            spacing: 20,
                            runSpacing: 8,
                            children: [
                              _buildMiniStat('Quotation', _currency.format(a.effectiveSiteAmount)),
                              _buildMiniStat('Loan Credited', _currency.format(a.totalLoanCredited), color: const Color(0xFF047857)),
                              _buildMiniStat('Cash Received', _currency.format(a.totalCashReceived), color: const Color(0xFF0D9488)),
                              _buildMiniStat('Material Deducted', _currency.format(detail?.totalMaterialCost ?? 0.0), color: Colors.red),
                              _buildMiniStat('SIYA Platform Fee', _currency.format(detail?.vendorCharges ?? 0.0), color: const Color(0xFFEA580C)),
                              _buildMiniStat('Net Sub-Vendor Due', _currency.format(detail?.netSubVendorBalance ?? 0.0), color: const Color(0xFF1E3A8A), isBold: true),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton.icon(
                                icon: const Icon(Icons.picture_as_pdf, size: 16),
                                label: const Text('Site Statement PDF'),
                                onPressed: () {
                                  if (detail != null) {
                                    SubVendorPdfService.printOrShareSiteStatement(detail, vendor: widget.vendor);
                                  }
                                },
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                icon: const Icon(Icons.open_in_new, size: 16),
                                label: const Text('Open Complete Audit & Drill-Down'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D2B6F),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                ),
                                onPressed: () => _openSiteDrillDownDialog(a),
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
        ],
      ),
    );
  }

  Widget _buildMiniStat(String label, String value, {Color color = const Color(0xFF0F172A), bool isBold = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  // ============================================================================
  // TAB 8: FULL CHRONOLOGICAL ACCOUNT LEDGER (WITH DATES, DEBIT & CREDIT)
  // ============================================================================

  SubVendorLedgerSummary _buildCurrentLedgerSummary() {
    return SubVendorLedgerBuilder.buildLedger(
      vendorId: widget.vendor.id,
      vendorName: widget.vendor.name,
      vendorCode: widget.vendor.vendorCode,
      assignments: _assignments,
      materials: _materials,
      payouts: _payouts,
      customerPayments: _customerPayments,
      gstRecoveries: _gstRecoveries,
      materialOutwards: _materialOutwards,
      accountLedgerEntries: _accountLedgerEntries,
      filterAssignmentId: _selectedLedgerSiteId,
      fromDate: _ledgerFromDate,
      toDate: _ledgerToDate,
    );
  }

  List<SubVendorLedgerEntry> _filterLedgerEntries(List<SubVendorLedgerEntry> entries) {
    if (_ledgerSearch.trim().isEmpty) return entries;
    final q = _ledgerSearch.trim().toLowerCase();
    return entries.where((e) {
      return e.particulars.toLowerCase().contains(q) ||
          e.voucherType.toLowerCase().contains(q) ||
          (e.referenceNo?.toLowerCase().contains(q) ?? false) ||
          (e.consumerNo?.toLowerCase().contains(q) ?? false) ||
          (e.siteName?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  Color _getVoucherColor(String voucherType) {
    switch (voucherType) {
      case 'Bank Loan Credit':
      case 'Customer Cash Credit':
      case 'Customer Collection':
      case 'Material Return':
      case 'Sub-Vendor Payment Credit':
      case 'Input GST Credit (ITC)':
        return const Color(0xFF047857);
      case 'Material Outward':
      case 'Material Issue':
        return const Color(0xFFDC2626);
      case 'SIYA Platform Fee':
        return const Color(0xFF0D2B6F);
      case 'Statutory Net GST':
        return const Color(0xFFD97706);
      case 'Vendor Payout / Advance':
        return const Color(0xFF7C3AED);
      case 'Contractual GST Recovery':
        return const Color(0xFF4C1D95);
      default:
        return const Color(0xFF475569);
    }
  }

  Future<void> _exportChronologicalLedgerCsv() async {
    final ledger = _buildCurrentLedgerSummary();
    final rows = <List<dynamic>>[
      ['SIYA INFOTECH & SOLAR ENERGY - SUB-VENDOR ACCOUNT LEDGER'],
      ['Vendor Name', widget.vendor.name, 'Vendor Code', widget.vendor.vendorCode],
      ['Statement Generated On', _dateFormat.format(DateTime.now())],
      ['Opening Balance Brought Forward', ledger.openingBalance, ledger.openingBalance >= 0 ? 'Cr' : 'Dr'],
      ['Total Credits (Collections + Returns)', ledger.totalCredit],
      ['Total Debits (Materials + Fee + GST + Advances)', ledger.totalDebit],
      ['Closing Net Balance', ledger.closingBalance, ledger.isPayable ? 'Payable' : 'Recoverable'],
      [],
      ['#', 'Date', 'Voucher Type', 'Particulars', 'Site / CA No', 'Ref / UTR', 'Payment Mode', 'Debit (INR)', 'Credit (INR)', 'Running Balance (INR)'],
      if (ledger.openingBalance != 0)
        [0, '-', 'Opening Balance', 'Opening Balance Brought Forward', '-', 'OP-BAL', '-', 0.0, 0.0, ledger.openingBalance],
      for (int i = 0; i < ledger.entries.length; i++)
        [
          i + 1,
          _dateFormat.format(ledger.entries[i].date),
          ledger.entries[i].voucherType,
          ledger.entries[i].particulars,
          ledger.entries[i].consumerNo ?? ledger.entries[i].siteName ?? '-',
          ledger.entries[i].referenceNo ?? '-',
          ledger.entries[i].paymentMode ?? '-',
          ledger.entries[i].debit > 0 ? ledger.entries[i].debit : 0.0,
          ledger.entries[i].credit > 0 ? ledger.entries[i].credit : 0.0,
          ledger.entries[i].runningBalance,
        ],
    ];
    await _exportCsv(
      fileName: 'Sub_Vendor_Ledger_${widget.vendor.vendorCode}_${DateFormat("yyyyMMdd").format(DateTime.now())}',
      rows: rows,
    );
  }

  void _shareLedgerViaWhatsApp(SubVendorLedgerSummary ledger) async {
    final cleanMob = (widget.vendor.mobile ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final openInd = ledger.openingBalance >= 0 ? 'Cr' : 'Dr';
    final msg = '''🏛️ *SIYA ONE — VENDOR MASTER BANK PASSBOOK*
━━━━━━━━━━━━━━━━━━━━━━
👤 *Account Holder:* ${widget.vendor.name} (${widget.vendor.vendorCode})
🏦 *Account Type:* Sub-Vendor Operating & Escrow Ledger
📱 *Mobile:* ${widget.vendor.mobile ?? "-"}
📅 *Statement Date:* ${_dateFormat.format(DateTime.now())}
━━━━━━━━━━━━━━━━━━━━━━
💰 *BANK PASSBOOK ACCOUNT SUMMARY:*
• Opening Balance: ${_currency.format(ledger.openingBalance.abs())} $openInd
🟢 Total Deposits (जमा): ${_currency.format(ledger.totalCredit)} Cr
🔴 Total Withdrawals (नावे): - ${_currency.format(ledger.totalDebit)} Dr
━━━━━━━━━━━━━━━━━━━━━━
⭐ *NET AVAILABLE CLOSING BALANCE:*
👉 *${_currency.format(ledger.closingBalance.abs())} ${ledger.closingBalanceIndicator}*
${ledger.isPayable ? "(Final Payment Payable to Sub-Vendor)" : "(Amount Recoverable)"}
━━━━━━━━━━━━━━━━━━━━━━
✅ _Statutory Solar 70:30 Net GST (${_currency.format(_summary?.totalNetGstLiability ?? 0.0)}) & Bank Margin Exemption reconciled._
📄 _Official Bank Statement generated by SIYA ONE._''';

    final uri = Uri.parse(cleanMob.isNotEmpty
        ? 'https://wa.me/$cleanMob?text=${Uri.encodeComponent(msg)}'
        : 'https://wa.me/?text=${Uri.encodeComponent(msg)}');

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await Clipboard.setData(ClipboardData(text: msg));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bank passbook summary copied to clipboard!')),
          );
        }
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: msg));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bank passbook summary copied to clipboard!')),
        );
      }
    }
  }

  Widget _buildAccountLedgerTab() {
    final ledger = _buildCurrentLedgerSummary();
    final entries = _filterLedgerEntries(ledger.entries);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. BANK PASSBOOK CUSTOMER ACCOUNT SLIP (पासबुक मुख्य पृष्ठ)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0D2B6F), Color(0xFF1E3A8A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0D2B6F).withOpacity(0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.account_balance, color: Colors.white, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'SIYA ONE — VENDOR MASTER BANK PASSBOOK',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.5),
                            ),
                            Text(
                              'खातेदार मास्टर लेजर (Master Operating & Settlement Account)',
                              style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 11),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF34D399)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.verified, color: Color(0xFF6EE7B7), size: 14),
                          SizedBox(width: 4),
                          Text(
                            'ACTIVE ACCOUNT • KYC VERIFIED',
                            style: TextStyle(color: Color(0xFFD1FAE5), fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(color: Colors.white24, height: 1),
                const SizedBox(height: 12),
                // Bank Account Info 4-Column Grid
                Wrap(
                  spacing: 24,
                  runSpacing: 10,
                  children: [
                    _buildBankInfoCol('ACCOUNT HOLDER', widget.vendor.name),
                    _buildBankInfoCol('CUSTOMER ID / VENDOR CODE', widget.vendor.vendorCode),
                    _buildBankInfoCol('ACCOUNT TYPE', 'Sub-Vendor Operating & Escrow'),
                    _buildBankInfoCol('LINKED BANK A/C', '${widget.vendor.bankName ?? "-"} (${widget.vendor.accountNumber ?? "-"})'),
                    _buildBankInfoCol('IFSC / BRANCH', 'SIYA Central Solar Billing / ${widget.vendor.ifscCode ?? "SIYA000VND1"}'),
                    _buildBankInfoCol('REGISTERED MOBILE', widget.vendor.mobile ?? '-'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. BANK BALANCE RIBBON (बँक स्टेटमेंट बॅलन्स सारांश पट्टी)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Wrap(
              spacing: 20,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildPassbookBalTile(
                  'OPENING BALANCE',
                  '${_currency.format(ledger.openingBalance.abs())} ${ledger.openingBalance >= 0 ? "Cr" : "Dr"}',
                  ledger.openingBalance >= 0 ? Colors.grey.shade700 : Colors.red.shade700,
                ),
                _buildPassbookBalTile('TOTAL DEPOSITS (CR - जमा)', _currency.format(ledger.totalCredit), const Color(0xFF047857)),
                _buildPassbookBalTile('TOTAL WITHDRAWALS (DR - नावे)', '- ${_currency.format(ledger.totalDebit)}', const Color(0xFFDC2626)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: ledger.isPayable ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: ledger.isPayable ? const Color(0xFF86EFAC) : const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ledger.isPayable ? 'AVAILABLE CLOSING BALANCE (PAYABLE)' : 'RECOVERABLE BALANCE (DR)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: ledger.isPayable ? const Color(0xFF065F46) : const Color(0xFF991B1B),
                            ),
                          ),
                          Text(
                            '${_currency.format(ledger.closingBalance.abs())} ${ledger.closingBalanceIndicator}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: ledger.isPayable ? const Color(0xFF047857) : Colors.red.shade800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 3. PASSBOOK CONTROLS & FILTER BAR
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  // Mode Switcher: Bank Passbook vs Standard View
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => setState(() => _isBankPassbookView = true),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: _isBankPassbookView ? const Color(0xFF0D2B6F) : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.account_balance, size: 14, color: _isBankPassbookView ? Colors.white : Colors.grey.shade700),
                                const SizedBox(width: 6),
                                Text(
                                  'Bank Master Passbook (बँक पासबुक)',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: _isBankPassbookView ? FontWeight.bold : FontWeight.normal,
                                    color: _isBankPassbookView ? Colors.white : Colors.grey.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() => _isBankPassbookView = false),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: !_isBankPassbookView ? const Color(0xFF0D2B6F) : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.table_chart, size: 14, color: !_isBankPassbookView ? Colors.white : Colors.grey.shade700),
                                const SizedBox(width: 6),
                                Text(
                                  'Standard Table View',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: !_isBankPassbookView ? FontWeight.bold : FontWeight.normal,
                                    color: !_isBankPassbookView ? Colors.white : Colors.grey.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Site Selector Dropdown
                  Container(
                    width: 260,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value: _selectedLedgerSiteId,
                        isExpanded: true,
                        hint: const Text('All Assigned Sites (सर्व साइट्स)', style: TextStyle(fontSize: 12)),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All Assigned Sites (Consolidated)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                          ..._assignments.map((a) {
                            return DropdownMenuItem<String?>(
                              value: a.id,
                              child: Text(
                                '${a.customerName ?? "Site"} (${a.consumerNo ?? "CA"}) - ${a.siteCapacityKw} kW',
                                style: const TextStyle(fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }),
                        ],
                        onChanged: (val) {
                          setState(() => _selectedLedgerSiteId = val);
                        },
                      ),
                    ),
                  ),

                  // Search box
                  Container(
                    width: 180,
                    height: 36,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search narration...',
                        hintStyle: TextStyle(fontSize: 11),
                        prefixIcon: Icon(Icons.search, size: 16),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 9),
                      ),
                      style: const TextStyle(fontSize: 12),
                      onChanged: (val) => setState(() => _ledgerSearch = val),
                    ),
                  ),

                  // Action Buttons (Bank Passbook PDF, WhatsApp Share, Export CSV)
                  Wrap(
                    spacing: 8,
                    children: [
                      ElevatedButton.icon(
                        icon: const Icon(Icons.account_balance, size: 15),
                        label: const Text('Bank Passbook (PDF)'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D2B6F),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                        ),
                        onPressed: () => SubVendorPdfService.printOrShareBankMasterPassbook(
                          summary: ledger,
                          vendor: widget.vendor,
                        ),
                      ),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.chat, size: 15),
                        label: const Text('Share WhatsApp'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                        ),
                        onPressed: () => _shareLedgerViaWhatsApp(ledger),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.table_chart_outlined, size: 15),
                        label: const Text('Excel/CSV'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          textStyle: const TextStyle(fontSize: 11.5),
                        ),
                        onPressed: _exportChronologicalLedgerCsv,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 4. CHRONOLOGICAL LEDGER / BANK PASSBOOK TABLE
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _isBankPassbookView ? Icons.account_balance : Icons.menu_book,
                            size: 18,
                            color: const Color(0xFF0D2B6F),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _isBankPassbookView
                                ? 'BANK MASTER PASSBOOK STATEMENT (बँक मास्टर पासबुक)'
                                : 'SUB-VENDOR TRANSACTION & PAYMENT LEDGER (खातावही)',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                      Text(
                        'Showing ${entries.length} Cleared Entries | Standard Indian Banking Format',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (entries.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      alignment: Alignment.center,
                      child: const Text('No passbook ledger entries match current filter.', style: TextStyle(color: Colors.grey)),
                    )
                  else if (_isBankPassbookView)
                    // BANK PASSBOOK FORMAT TABLE
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: MaterialStateProperty.all(const Color(0xFF0D2B6F).withOpacity(0.08)),
                        dataRowMinHeight: 38,
                        dataRowMaxHeight: 52,
                        horizontalMargin: 12,
                        columnSpacing: 14,
                        columns: const [
                          DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Txn Date', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Value Date', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Ref / UTR', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Transaction Narration & Particulars', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Withdrawal (Dr. ₹)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFFDC2626)))),
                          DataColumn(label: Text('Deposit (Cr. ₹)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF047857)))),
                          DataColumn(label: Text('Balance (₹)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF0D2B6F)))),
                          DataColumn(label: Text('Cr/Dr', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF0D2B6F)))),
                        ],
                        rows: [
                          for (int i = 0; i < entries.length; i++)
                            DataRow(
                              color: MaterialStateProperty.all(i % 2 == 1 ? const Color(0xFFF8FAFC) : Colors.white),
                              cells: [
                                DataCell(Text('${i + 1}', style: const TextStyle(fontSize: 11))),
                                DataCell(Text(_dateFormat.format(entries[i].date), style: const TextStyle(fontSize: 11))),
                                DataCell(Text(_dateFormat.format(entries[i].valueDate), style: const TextStyle(fontSize: 11, color: Colors.grey))),
                                DataCell(Text(entries[i].referenceNo ?? '-', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                DataCell(
                                  SizedBox(
                                    width: 320,
                                    child: Text(
                                      entries[i].bankNarration,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: entries[i].isCredit ? FontWeight.bold : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    entries[i].debit > 0 ? _currency.format(entries[i].debit) : '-',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFFDC2626), fontWeight: FontWeight.bold),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    entries[i].credit > 0 ? _currency.format(entries[i].credit) : '-',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF047857), fontWeight: FontWeight.bold),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    _currency.format(entries[i].runningBalance.abs()),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      color: entries[i].runningBalance >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                                    ),
                                  ),
                                ),
                                DataCell(
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: entries[i].balanceIndicator == 'Cr'
                                          ? const Color(0xFFECFDF5)
                                          : const Color(0xFFFEF2F2),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      entries[i].balanceIndicator,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: entries[i].balanceIndicator == 'Cr'
                                            ? const Color(0xFF047857)
                                            : const Color(0xFFDC2626),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          // Totals Row
                          DataRow(
                            color: MaterialStateProperty.all(const Color(0xFFEFF6FF)),
                            cells: [
                              const DataCell(Text('')),
                              const DataCell(Text('')),
                              const DataCell(Text('')),
                              const DataCell(Text('')),
                              const DataCell(Text('TOTALS & CLOSING PASSBOOK BALANCE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0D2B6F)))),
                              DataCell(Text(_currency.format(ledger.totalDebit), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFFDC2626)))),
                              DataCell(Text(_currency.format(ledger.totalCredit), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF047857)))),
                              DataCell(
                                Text(
                                  _currency.format(ledger.closingBalance.abs()),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                    color: ledger.closingBalance >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  ledger.closingBalanceIndicator,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: ledger.closingBalance >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else
                    // STANDARD TABLE FORMAT
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: MaterialStateProperty.all(const Color(0xFFF1F5F9)),
                        dataRowMinHeight: 38,
                        dataRowMaxHeight: 52,
                        horizontalMargin: 12,
                        columnSpacing: 16,
                        columns: const [
                          DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Voucher Type', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Particulars / Description', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Ref / UTR', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5))),
                          DataColumn(label: Text('Debit (नावे)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFFDC2626)))),
                          DataColumn(label: Text('Credit (जमा)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF047857)))),
                          DataColumn(label: Text('Running Balance (शिल्लक)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF0D2B6F)))),
                        ],
                        rows: [
                          for (int i = 0; i < entries.length; i++)
                            DataRow(
                              color: MaterialStateProperty.all(i % 2 == 1 ? const Color(0xFFF8FAFC) : Colors.white),
                              cells: [
                                DataCell(Text('${i + 1}', style: const TextStyle(fontSize: 11))),
                                DataCell(Text(_dateFormat.format(entries[i].date), style: const TextStyle(fontSize: 11))),
                                DataCell(
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _getVoucherColor(entries[i].voucherType).withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      entries[i].voucherType,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: _getVoucherColor(entries[i].voucherType),
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(
                                  SizedBox(
                                    width: 320,
                                    child: Text(
                                      entries[i].particulars,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: entries[i].isCredit ? FontWeight.bold : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(Text(entries[i].referenceNo ?? '-', style: const TextStyle(fontSize: 11))),
                                DataCell(
                                  Text(
                                    entries[i].debit > 0 ? _currency.format(entries[i].debit) : '-',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFFDC2626), fontWeight: FontWeight.bold),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    entries[i].credit > 0 ? _currency.format(entries[i].credit) : '-',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF047857), fontWeight: FontWeight.bold),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    _currency.format(entries[i].runningBalance),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      color: entries[i].runningBalance >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          // Totals Row
                          DataRow(
                            color: MaterialStateProperty.all(const Color(0xFFEFF6FF)),
                            cells: [
                              const DataCell(Text('')),
                              const DataCell(Text('')),
                              const DataCell(Text('')),
                              const DataCell(Text('TOTALS & FINAL NET BALANCE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0D2B6F)))),
                              const DataCell(Text('')),
                              DataCell(Text(_currency.format(ledger.totalDebit), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFFDC2626)))),
                              DataCell(Text(_currency.format(ledger.totalCredit), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF047857)))),
                              DataCell(
                                Text(
                                  _currency.format(ledger.closingBalance),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                    color: ledger.closingBalance >= 0 ? const Color(0xFF047857) : Colors.red.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  // Bank Digital Stamp Footer
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.verified_user_outlined, size: 16, color: Color(0xFF0D2B6F)),
                            SizedBox(width: 8),
                            Text(
                              'SIYA CENTRAL SOLAR BILLING & ESCROW OPERATIONS — DIGITALLY VERIFIED BANK MASTER PASSBOOK',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0D2B6F)),
                            ),
                          ],
                        ),
                        Text(
                          'Computer-Generated Bank Passbook Ledger',
                          style: TextStyle(fontSize: 10.5, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBankInfoCol(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 9.5, color: Colors.white.withOpacity(0.7), letterSpacing: 0.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ],
    );
  }

  Widget _buildPassbookBalTile(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }

  void _deletePayoutConfirm(VendorPayout payout) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_outline, color: Colors.red),
            SizedBox(width: 8),
            Text('Delete Payout Record'),
          ],
        ),
        content: Text('Are you sure you want to delete this payout of ${_currency.format(payout.amount)} (Date: ${_dateFormat.format(payout.payoutDate)})?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await SubVendorService.deleteVendorPayout(payout.id);
                await _loadAllVendorData();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Payout deleted successfully!'), backgroundColor: Colors.red),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to delete payout: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showClearTrialDataDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red, size: 24),
            SizedBox(width: 8),
            Text('चाचणी डेटा पुसून टाका (Clear Trial Data)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'तुम्ही चाचणीसाठी (Trial) भरलेला डेटा सिस्टीममधून पुसून टाकू शकता:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('खालील चाचणी नोंदी कायमस्वरूपी नष्ट होतील:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF991B1B))),
                    SizedBox(height: 6),
                    Text('• या व्हेंडरचे सर्व मटेरियल इश्यू/रिटर्न ट्रान्झॅक्शन्स\n• सर्व ग्राहक कर्जाची व रोख जमा नोंदी\n• सर्व व्हेंडर ॲडव्हान्स/पेआउट नोंदी\n• अंतिम सेव्ह/ॲप्रूव्ह केलेले सेटलमेंट्स\n• सर्व साईट असाइनमेंट्स', style: TextStyle(fontSize: 11.5, color: Color(0xFF7F1D1D))),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text('टीप: हा डेटा पुसल्यावर व्हेंडरचे लेजर बॅलन्स पुन्हा ₹०.०० होईल.', style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.grey)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('रद्द करा (Cancel)'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.delete_forever, size: 16),
            label: const Text('होय, चाचणी डेटा पुसा (Wipe Trial Records)'),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await SubVendorService.clearVendorTrialData(widget.vendor.id);
                await _loadAllVendorData();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('या Sub-Vendor चा संपूर्ण चाचणी डेटा यशस्वीरीत्या साफ केला गेला! शिल्लक ₹०.०० झाली आहे.'),
                      backgroundColor: Color(0xFF047857),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('डेटा पुसण्यात त्रुटी आली: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // DIALOG LAUNCHERS
  // ============================================================================

  void _openSettlementCalculator() {
    if (_assignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No site assignments found to calculate settlement.')),
      );
      return;
    }
    if (_assignments.length == 1) {
      showDialog(
        context: context,
        builder: (_) => SubVendorFinalSettlementCalculatorDialog(
          assignment: _assignments.first,
          vendor: widget.vendor,
        ),
      ).then((_) => _loadAllVendorData());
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
          width: 480,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _assignments.length,
            itemBuilder: (context, index) {
              final a = _assignments[index];
              return ListTile(
                leading: const Icon(Icons.solar_power, color: Color(0xFF0D2B6F)),
                title: Text(a.customerName ?? 'Customer Site', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('CA: ${a.consumerNo ?? "N/A"} • ${a.siteCapacityKw} kW • ${_currency.format(a.effectiveSiteAmount)}'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showDialog(
                    context: context,
                    builder: (_) => SubVendorFinalSettlementCalculatorDialog(
                      assignment: a,
                      vendor: widget.vendor,
                    ),
                  ).then((_) => _loadAllVendorData());
                },
              );
            },
          ),
        ),
      ),
    );
  }

  void _openRecordPayoutDialog() async {
    final recorded = await showDialog<bool>(
      context: context,
      builder: (_) => RecordVendorPayoutDialog(
        vendor: widget.vendor,
        assignments: _assignments,
      ),
    );
    if (recorded == true) _loadAllVendorData();
  }

  void _openRecordPaymentDialog() async {
    if (_assignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please assign a site first before recording customer payment / loan credit.')),
      );
      return;
    }
    final recorded = await showDialog<bool>(
      context: context,
      builder: (_) => RecordCustomerPaymentDialog(
        assignment: _assignments.first,
        initialCategory: 'BANK_LOAN',
      ),
    );
    if (recorded == true) _loadAllVendorData();
  }

  void _openSiteDrillDownDialog(VendorSiteAssignment assignment) {
    final siteMaterials = [
      ..._materials.where((m) => m.assignmentId == assignment.id),
      ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
        _materialOutwards,
        assignmentIdFilter: assignment.id,
      ),
    ];
    showDialog(
      context: context,
      builder: (_) => _SiteComprehensiveDrillDownModal(
        assignment: assignment,
        vendor: widget.vendor,
        materials: siteMaterials,
        customerPayments: _customerPayments
            .where((cp) => cp.assignmentId == assignment.id && cp.isApproved)
            .toList(),
        payouts: _payouts
            .where((p) =>
                (p.assignmentId == assignment.id ||
                    ((_summary?.totalAssignedSites ?? 0) == 1 && p.assignmentId == null)) &&
                SubVendorFinancialEngine.isDisbursedPayout(p))
            .toList(),
        gstRecoveries: _gstRecoveries.where((r) => r.assignmentId == assignment.id).toList(),
        includeUnlinkedPayouts: (_summary?.totalAssignedSites ?? 0) == 1,
        isAdmin: widget.isAdmin,
        onRefreshNeeded: _loadAllVendorData,
      ),
    );
  }
}

// ============================================================================
// SITE COMPREHENSIVE DRILL-DOWN MODAL
// ============================================================================

class _SiteComprehensiveDrillDownModal extends StatelessWidget {
  final VendorSiteAssignment assignment;
  final SubVendor vendor;
  final List<VendorMaterialTransaction> materials;
  final List<VendorCustomerPayment> customerPayments;
  final List<VendorPayout> payouts;
  final List<VendorGstRecovery> gstRecoveries;
  final bool includeUnlinkedPayouts;
  final bool isAdmin;
  final VoidCallback onRefreshNeeded;

  const _SiteComprehensiveDrillDownModal({
    required this.assignment,
    required this.vendor,
    required this.materials,
    required this.customerPayments,
    required this.payouts,
    this.gstRecoveries = const [],
    this.includeUnlinkedPayouts = false,
    required this.isAdmin,
    required this.onRefreshNeeded,
  });

  @override
  Widget build(BuildContext context) {
    final a = assignment;
    final detail = SiteFinancialDetail.compute(
      assignment: a,
      materials: materials,
      payouts: payouts,
      customerPayments: customerPayments,
      gstRecoveries: gstRecoveries,
      includeUnlinkedPayouts: includeUnlinkedPayouts,
    );

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850, maxHeight: 850),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // HEADER
              Row(
                children: [
                  const CircleAvatar(
                    radius: 20,
                    backgroundColor: Color(0xFF0D2B6F),
                    child: Icon(Icons.solar_power, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.customerName ?? 'Customer Site Audit',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'CA: ${a.consumerNo ?? "N/A"}  •  ${a.siteCapacityKw} kW  •  Sub-Vendor: ${vendor.name} (${vendor.vendorCode})',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  if (isAdmin) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_document, size: 16),
                      label: const Text('Edit Quotation'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0D2B6F),
                      ),
                      onPressed: () async {
                        final ok = await showEditSiteQuotationDialog(context, a);
                        if (ok && context.mounted) {
                          Navigator.of(context).pop();
                          onRefreshNeeded();
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  ElevatedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf, size: 16),
                    label: const Text('Download PDF'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D2B6F),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => SubVendorPdfService.printOrShareSiteStatement(detail, vendor: vendor),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(height: 24),

              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. COMMERCIAL & PAYMENT PROFILE
                      const Text('1. COMMERCIAL & PAYMENT PROFILE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: _buildModalField('Quotation (100%)', _currency.format(a.effectiveSiteAmount))),
                            Expanded(child: _buildModalField('Payment Type', a.paymentType)),
                            Expanded(child: _buildModalField('Disbursing Bank', a.loanBankName ?? 'N/A')),
                            Expanded(child: _buildModalField('Loan App ID', a.loanApplicationId ?? 'N/A')),
                            Expanded(child: _buildModalField('Loan Sanctioned', _currency.format(a.loanSanctionedAmount))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2. REALIZED COLLECTIONS (CASH & LOAN CREDITS)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('2. REALIZED CUSTOMER & LOAN COLLECTIONS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          if (isAdmin)
                            TextButton.icon(
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('Record Installment'),
                              onPressed: () async {
                                final recorded = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => RecordCustomerPaymentDialog(
                                    assignment: a,
                                    initialCategory: a.isBankLoan ? 'BANK_LOAN' : 'CASH',
                                  ),
                                );
                                if (recorded == true) {
                                  Navigator.of(context).pop();
                                  onRefreshNeeded();
                                }
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (customerPayments.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(6)),
                          child: const Text('No cash or loan credits recorded yet.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        )
                      else
                        Table(
                          border: TableBorder.all(color: Colors.grey.shade300),
                          children: [
                            TableRow(
                              decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
                              children: const [
                                Padding(padding: EdgeInsets.all(6), child: Text('Date', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Type', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Amount', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Mode', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('UTR / Reference', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Bank', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                              ],
                            ),
                            for (final cp in customerPayments)
                              TableRow(
                                children: [
                                  Padding(padding: const EdgeInsets.all(6), child: Text(_dateFormat.format(cp.paymentDate), style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(cp.paymentType, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(_currency.format(cp.amount), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF047857)))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(cp.paymentMode, style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(cp.referenceNumber ?? '-', style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(cp.bankName ?? '-', style: const TextStyle(fontSize: 11))),
                                ],
                              ),
                          ],
                        ),
                      const SizedBox(height: 16),

                      // 3. MATERIALS ISSUED TO THIS SITE
                      const Text('3. MATERIALS ISSUED TO THIS SITE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      if (materials.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(6)),
                          child: const Text('No materials issued for this site.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        )
                      else
                        Table(
                          border: TableBorder.all(color: Colors.grey.shade300),
                          children: [
                            TableRow(
                              decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
                              children: const [
                                Padding(padding: EdgeInsets.all(6), child: Text('Item', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Category', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Qty', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Rate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('GST %', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                                Padding(padding: EdgeInsets.all(6), child: Text('Total Cost', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                              ],
                            ),
                            for (final m in materials)
                              TableRow(
                                children: [
                                  Padding(padding: const EdgeInsets.all(6), child: Text(m.itemName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(m.itemCategory, style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text('${m.isReturn ? "-" : ""}${m.quantity} ${m.unit}', style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(_currency.format(m.unitRate), style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text('${m.gstRate}%', style: const TextStyle(fontSize: 11))),
                                  Padding(padding: const EdgeInsets.all(6), child: Text(_currency.format((m.isReturn ? -1 : 1) * m.totalAmount), style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: m.isReturn ? Colors.orange : Colors.red))),
                                ],
                              ),
                          ],
                        ),
                      const SizedBox(height: 16),

                      // 4. SITE FINAL SETTLEMENT SUMMARY
                      const Text('4. SITE CONTRACTUAL SETTLEMENT & STATUTORY GST LEDGER', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Column(
                          children: [
                            _buildMiniSummaryRow('Total Site Quotation (Statutory Base)', _currency.format(detail.assignment.effectiveSiteAmount), isPositive: true),
                            _buildMiniSummaryRow('  • Statutory 70:30 Output GST', _currency.format(detail.assignment.gstBreakdown.totalGstIncluded)),
                            _buildMiniSummaryRow('  • Less: Material Input GST Credit (ITC)', '- ${_currency.format(detail.totalEligibleInputGst)}', isPositive: false),
                            _buildMiniSummaryRow('  • Net GST Liability (Govt Payable)', _currency.format(detail.netGstLiability)),
                            const Divider(height: 14),
                            _buildMiniSummaryRow('Effective Realized Collection (Credited)', _currency.format(detail.effectiveCollection), isPositive: true),
                            _buildMiniSummaryRow('Less: Material Cost Deducted', '- ${_currency.format(detail.totalMaterialCost)}', isPositive: false),
                            _buildMiniSummaryRow('Less: SIYA Vendor Charges (₹1,000/kW)', '- ${_currency.format(detail.vendorCharges)}', isPositive: false),
                            _buildMiniSummaryRow('Less: Statutory Net GST Liability', '- ${_currency.format(detail.netGstLiability)}', isPositive: false),
                            if (detail.otherExpenses > 0)
                              _buildMiniSummaryRow('Less: Other Site Expenses', '- ${_currency.format(detail.otherExpenses)}', isPositive: false),
                            if (detail.approvedGstRecovery > 0)
                              _buildMiniSummaryRow('Less: Approved Contractual GST Recovery', '- ${_currency.format(detail.approvedGstRecovery)}', isPositive: false),
                            _buildMiniSummaryRow(
                              'Sub-Vendor Gross Entitlement',
                              _currency.format(SubVendorFinancialEngine.round2(
                                detail.effectiveCollection -
                                    detail.totalMaterialCost -
                                    detail.vendorCharges -
                                    detail.netGstLiability -
                                    detail.otherExpenses -
                                    detail.approvedGstRecovery,
                              )),
                              isPositive: true,
                            ),
                            _buildMiniSummaryRow('Less: Disbursed Advances Paid to Date', '- ${_currency.format(detail.totalPaidToVendor)}', isPositive: false),
                            const Divider(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Net Site Balance Payable / Due:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF065F46))),
                                Text(
                                  _currency.format(detail.netSubVendorBalance),
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF047857)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModalField(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildMiniSummaryRow(String label, String value, {bool isPositive = true}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF334155))),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isPositive ? const Color(0xFF047857) : Colors.red.shade700,
            ),
          ),
        ],
      ),
    );
  }
}
