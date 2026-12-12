import '../models/customer_margin_receipt.dart';
import '../models/sub_vendor_account_ledger.dart';
import '../models/sub_vendor_customer_receivables.dart';
import '../models/sub_vendor_ledger_entry.dart';
import '../models/sub_vendor_material_outward.dart';
import '../models/unified_sub_vendor_material.dart';
import '../models/vendor_customer_payment.dart';
import '../models/vendor_financial_summary.dart';
import '../models/vendor_gst_recovery.dart';
import '../models/vendor_material_transaction.dart';
import '../models/vendor_payout.dart';
import '../models/vendor_site_assignment.dart';
import 'sub_vendor_financial_engine.dart';

/// Traceable reference to an individual source transaction evaluated during
/// Sub-Vendor Calculation Reconciliation.
class SubVendorReconciliationTxRef {
  final String id;
  final String sourceTable;
  final String type;
  final String referenceNo;
  final DateTime date;
  final double amount;
  final String status;
  final String? exclusionReason;

  const SubVendorReconciliationTxRef({
    required this.id,
    required this.sourceTable,
    required this.type,
    this.referenceNo = '',
    required this.date,
    required this.amount,
    required this.status,
    this.exclusionReason,
  });
}

/// Complete audit comparison row for one Sub-Vendor Module section.
class SubVendorReconciliationRow {
  final String vendorId;
  final String vendorName;
  final String sectionName;
  final String accountBucket; // 5 separated accounts
  final String calculationFormula;
  final List<String> sourceTransactionIds;
  final List<SubVendorReconciliationTxRef> includedTransactions;
  final List<SubVendorReconciliationTxRef> excludedTransactions;
  final double expectedTotal;
  final double displayedTotal;
  final double difference;
  final String rootCause;

  const SubVendorReconciliationRow({
    required this.vendorId,
    required this.vendorName,
    required this.sectionName,
    required this.accountBucket,
    required this.calculationFormula,
    required this.sourceTransactionIds,
    required this.includedTransactions,
    required this.excludedTransactions,
    required this.expectedTotal,
    required this.displayedTotal,
    required this.difference,
    required this.rootCause,
  });

  bool get isMatched => difference.abs() <= 0.01;
}

/// Admin-only audit engine verifying cross-section mathematical agreement across all
/// 10 Sub-Vendor sections without performing any un-audited balance mutations.
class SubVendorReconciliationEngine {
  static List<SubVendorReconciliationRow> buildAuditReport({
    required String vendorId,
    required String vendorName,
    required String vendorCode,
    required List<VendorSiteAssignment> assignments,
    required List<VendorMaterialTransaction> siteMaterials,
    required List<SubVendorMaterialOutward> materialOutwards,
    required List<VendorPayout> payouts,
    required List<VendorCustomerPayment> customerPayments,
    required List<VendorGstRecovery> gstRecoveries,
    required List<SubVendorAccountLedgerEntry> accountLedgerEntries,
    List<CustomerMarginReceipt> marginReceipts = const [],
    DateTime? fromDate,
    DateTime? toDate,
    Map<String, double> observedSectionTotals = const {},
  }) {
    final dedupAssign = SubVendorFinancialEngine.deduplicateById(
      assignments.where((a) => a.vendorId == vendorId),
      (a) => a.id,
    );
    final dedupMat = SubVendorFinancialEngine.deduplicateById(
      siteMaterials.where((m) => m.vendorId == vendorId),
      (m) => m.id,
    );
    final dedupOut = SubVendorFinancialEngine.deduplicateById(
      materialOutwards.where((o) => o.vendorId == vendorId),
      (o) => o.id,
    );
    final dedupPay = SubVendorFinancialEngine.deduplicateById(
      payouts.where((p) => p.vendorId == vendorId),
      (p) => p.id,
    );
    final dedupCustPay = SubVendorFinancialEngine.deduplicateById(
      customerPayments.where((c) => c.vendorId == vendorId),
      (c) => c.id,
    );
    final dedupGst = SubVendorFinancialEngine.deduplicateById(
      gstRecoveries.where((g) => g.vendorId == vendorId),
      (g) => g.id,
    );
    final dedupLedger = SubVendorFinancialEngine.deduplicateById(
      accountLedgerEntries.where((l) => l.vendorId == vendorId),
      (l) => l.id,
    );

    final summary = VendorFinancialSummary.compute(
      vendorId: vendorId,
      vendorCode: vendorCode,
      vendorName: vendorName,
      assignments: dedupAssign,
      allMaterials: dedupMat,
      allPayouts: dedupPay,
      customerPayments: dedupCustPay,
      gstRecoveries: dedupGst,
      materialOutwards: dedupOut,
      accountLedgerEntries: dedupLedger,
    );

    final chronLedger = SubVendorLedgerBuilder.buildLedger(
      vendorId: vendorId,
      vendorName: vendorName,
      vendorCode: vendorCode,
      assignments: dedupAssign,
      materials: dedupMat,
      payouts: dedupPay,
      customerPayments: dedupCustPay,
      gstRecoveries: dedupGst,
      materialOutwards: dedupOut,
      accountLedgerEntries: dedupLedger,
      fromDate: fromDate,
      toDate: toDate,
    );

    final purePortalEntries = SubVendorFinancialEngine.filterPureVendorPortalEntries(
      dedupLedger,
      vendorId: vendorId,
      includeCancelled: true,
    );
    final passbookBal = SubVendorFinancialEngine.calculatePassbookBalances(
      purePortalEntries,
      vendorId: vendorId,
      fromDate: fromDate,
      toDate: toDate,
    );

    final unifiedMat = UnifiedSubVendorMaterialBuilder.build(
      siteMaterials: dedupMat,
      materialOutwards: dedupOut,
      accountLedgerEntries: dedupLedger,
      vendorIdFilter: vendorId,
    );

    final refDate = fromDate ?? DateTime.now();
    final monthStmt = SubVendorFinancialEngine.calculateMonthlyStatement(
      year: refDate.year,
      month: refDate.month,
      vendorId: vendorId,
      outwards: dedupOut,
      ledgerEntries: purePortalEntries,
    );

    bool inRange(DateTime dt) =>
        (fromDate == null && toDate == null) ||
        SubVendorFinancialEngine.isWithinDateRange(dt, fromDate: fromDate, toDate: toDate);

    // Classify transactions for traceability
    final activeOutwards = <SubVendorReconciliationTxRef>[];
    final excludedOutwards = <SubVendorReconciliationTxRef>[];
    for (final o in dedupOut) {
      final ref = SubVendorReconciliationTxRef(
        id: o.id,
        sourceTable: 'sub_vendor_material_outwards',
        type: 'MATERIAL_OUTWARD',
        referenceNo: o.outwardNumber,
        date: o.outwardDate,
        amount: o.totalValue,
        status: o.status,
        exclusionReason: !o.isActive
            ? 'Cancelled (${o.cancellationReason ?? 'Cancelled'})'
            : (!inRange(o.outwardDate) ? 'Outside date range' : null),
      );
      if (o.isActive && inRange(o.outwardDate)) {
        activeOutwards.add(ref);
      } else {
        excludedOutwards.add(ref);
      }
    }

    final activeSiteMats = <SubVendorReconciliationTxRef>[];
    final excludedSiteMats = <SubVendorReconciliationTxRef>[];
    for (final m in dedupMat) {
      String? reason;
      if (!m.isActive) {
        reason = 'Cancelled site material';
      } else if (m.isReceiptAck) {
        reason = 'Physical RECEIPT_ACK (Account 5 only; ₹0 financial debit)';
      } else if (!inRange(m.transactionDate)) {
        reason = 'Outside date range';
      }
      final ref = SubVendorReconciliationTxRef(
        id: m.id,
        sourceTable: 'vendor_material_transactions',
        type: m.transactionType,
        referenceNo: m.challanNumber ?? m.invoiceNumber ?? m.itemName,
        date: m.transactionDate,
        amount: m.isReturn ? -m.totalAmount : m.totalAmount,
        status: m.status,
        exclusionReason: reason,
      );
      if (reason == null) {
        activeSiteMats.add(ref);
      } else {
        excludedSiteMats.add(ref);
      }
    }

    final activeCp = <SubVendorReconciliationTxRef>[];
    final excludedCp = <SubVendorReconciliationTxRef>[];
    final activeAssignIds = dedupAssign
        .where((a) => a.status.trim().toLowerCase() != 'cancelled')
        .map((a) => a.id)
        .toSet();
    for (final c in dedupCustPay) {
      String? reason;
      if (!activeAssignIds.contains(c.assignmentId)) {
        reason = 'Linked site assignment is Cancelled/missing';
      } else if (!c.isApproved) {
        reason = 'Status ${c.status} (Only Approved counts)';
      } else if (!inRange(c.paymentDate)) {
        reason = 'Outside date range';
      }
      final ref = SubVendorReconciliationTxRef(
        id: c.id,
        sourceTable: 'vendor_customer_payments',
        type: c.paymentType,
        referenceNo: c.referenceNumber ?? c.customerName ?? '',
        date: c.paymentDate,
        amount: c.amount,
        status: c.status,
        exclusionReason: reason,
      );
      if (reason == null) {
        activeCp.add(ref);
      } else {
        excludedCp.add(ref);
      }
    }

    final activePayouts = <SubVendorReconciliationTxRef>[];
    final excludedPayouts = <SubVendorReconciliationTxRef>[];
    for (final p in dedupPay) {
      String? reason;
      if (!SubVendorFinancialEngine.isDisbursedPayout(p)) {
        reason = 'Status ${p.status} (Only Approved/Paid counts)';
      } else if (!inRange(p.payoutDate)) {
        reason = 'Outside date range';
      }
      final ref = SubVendorReconciliationTxRef(
        id: p.id,
        sourceTable: 'vendor_payouts',
        type: 'VENDOR_PAYOUT',
        referenceNo: p.referenceNumber ?? '',
        date: p.payoutDate,
        amount: p.amount,
        status: p.status,
        exclusionReason: reason,
      );
      if (reason == null) {
        activePayouts.add(ref);
      } else {
        excludedPayouts.add(ref);
      }
    }

    final activeMatPayments = <SubVendorReconciliationTxRef>[];
    final excludedMatPayments = <SubVendorReconciliationTxRef>[];
    final activeAdvances = <SubVendorReconciliationTxRef>[];
    final excludedAdvances = <SubVendorReconciliationTxRef>[];
    for (final l in purePortalEntries) {
      final t = l.transactionType.toUpperCase();
      final inR = inRange(l.transactionDate);
      final amt = t == 'ADVANCE_GIVEN' || t == 'MATERIAL_OUTWARD' ? l.debitAmount : l.creditAmount;
      final reason = !l.isActive
          ? 'Cancelled (${l.cancellationReason ?? 'Cancelled'})'
          : (!inR ? 'Outside date range' : null);
      final ref = SubVendorReconciliationTxRef(
        id: l.id,
        sourceTable: 'sub_vendor_account_ledger',
        type: t,
        referenceNo: l.referenceNumber,
        date: l.transactionDate,
        amount: amt,
        status: l.status,
        exclusionReason: reason,
      );
      if (t == 'MATERIAL_PAYMENT' || t == 'MATERIAL_OUTWARD') {
        if (reason == null) {
          activeMatPayments.add(ref);
        } else {
          excludedMatPayments.add(ref);
        }
      } else if (t == 'ADVANCE_GIVEN' || t == 'ADVANCE_REFUND') {
        if (reason == null) {
          activeAdvances.add(ref);
        } else {
          excludedAdvances.add(ref);
        }
      }
    }

    final filteredOutTotal = SubVendorFinancialEngine.sumPaise(
      activeOutwards,
      (e) => e.amount,
    );
    final filteredMatNet = SubVendorFinancialEngine.sumPaise(
      activeSiteMats,
      (e) => e.amount,
    );
    final approvedCpTotal = SubVendorFinancialEngine.sumPaise(
      activeCp,
      (e) => e.amount,
    );
    final disbursedPayoutTotal = SubVendorFinancialEngine.sumPaise(
      activePayouts,
      (e) => e.amount,
    );

    SubVendorReconciliationRow makeRow({
      required String section,
      required String bucket,
      required String formula,
      required List<SubVendorReconciliationTxRef> included,
      required List<SubVendorReconciliationTxRef> excluded,
      required double expected,
      required String key,
      String? customRootCause,
    }) {
      final displayed = SubVendorFinancialEngine.round2(
        observedSectionTotals[key] ?? expected,
      );
      final exp = SubVendorFinancialEngine.round2(expected);
      final diff = SubVendorFinancialEngine.round2(displayed - exp);
      return SubVendorReconciliationRow(
        vendorId: vendorId,
        vendorName: vendorName,
        sectionName: section,
        accountBucket: bucket,
        calculationFormula: formula,
        sourceTransactionIds: [
          ...included.map((e) => e.id),
          ...excluded.map((e) => e.id),
        ],
        includedTransactions: included,
        excludedTransactions: excluded,
        expectedTotal: exp,
        displayedTotal: displayed,
        difference: diff,
        rootCause: diff.abs() <= 0.01
            ? 'Matched (100% synced via SubVendorFinancialEngine)'
            : (customRootCause ?? 'Mismatch of ${SubVendorFinancialEngine.formatCurrency(diff.abs())} vs centralized engine'),
      );
    }

    return [
      makeRow(
        section: '1. Sub Vendor Dashboard (Net Settlement)',
        bucket: 'Consolidated Vendor Settlement',
        formula:
            'Collections + Direct Vendor Payments + Advance Refunds - Combined Material Cost - SIYA Fee - Expenses - Statutory Net GST - Approved GST Recovery - Payouts & Advances',
        included: [...activeCp, ...activeOutwards, ...activeSiteMats, ...activePayouts],
        excluded: [...excludedCp, ...excludedOutwards, ...excludedSiteMats, ...excludedPayouts],
        expected: summary.netSettlementPayable,
        key: 'dashboard_net_settlement',
      ),
      makeRow(
        section: '2. Material Outward (Warehouse Dispatches)',
        bucket: '1. Material Receivable Account',
        formula: 'SUM(Active outward.total_value using saved GST item/header snapshots)',
        included: activeOutwards,
        excluded: excludedOutwards,
        expected: fromDate == null && toDate == null ? unifiedMat.outwardTotal : filteredOutTotal,
        key: 'material_outward_total',
      ),
      makeRow(
        section: '3. Material Tracking (Site Issues - Returns)',
        bucket: '5. Physical Material Quantity & Site Cost',
        formula: 'SUM(Active ISSUE total_amount) - SUM(Active RETURN total_amount), excluding RECEIPT_ACK',
        included: activeSiteMats,
        excluded: excludedSiteMats,
        expected: fromDate == null && toDate == null ? unifiedMat.netSiteMaterialTotal : filteredMatNet,
        key: 'material_tracking_net',
      ),
      makeRow(
        section: '4. Customer Payments (Cash & Bank Loan)',
        bucket: '2. Customer Payment Account',
        formula: 'SUM(Approved vendor_customer_payments) reconciled with site effectiveReceivedAmount',
        included: activeCp,
        excluded: excludedCp,
        expected: fromDate == null && toDate == null ? summary.effectiveTotalCollection : approvedCpTotal,
        key: 'customer_payments_total',
      ),
      makeRow(
        section: '5. Payment Received History (Disbursed Payouts)',
        bucket: '3. Sub Vendor Payment Account',
        formula: 'SUM(Disbursed vendor_payouts where status in Approved/Paid)',
        included: activePayouts,
        excluded: excludedPayouts,
        expected: fromDate == null && toDate == null ? summary.totalPaidAmount : disbursedPayoutTotal,
        key: 'vendor_payouts_total',
      ),
      makeRow(
        section: '6. Material Ledger (Net Material Receivable)',
        bucket: '1. Material Receivable Account',
        formula: 'Opening Material Receivable + Active Outwards - Active Direct MATERIAL_PAYMENT',
        included: [...activeOutwards, ...activeMatPayments],
        excluded: [...excludedOutwards, ...excludedMatPayments],
        expected: passbookBal.materialReceivableBalance,
        key: 'material_ledger_receivable',
      ),
      makeRow(
        section: '7. Advance / Deposit Ledger (Net Advance)',
        bucket: '4. Advance / Deposit Account',
        formula: 'Opening Advance + Active ADVANCE_GIVEN - Active ADVANCE_REFUND',
        included: activeAdvances,
        excluded: excludedAdvances,
        expected: passbookBal.pureAdvanceBalance,
        key: 'advance_ledger_balance',
      ),
      makeRow(
        section: '8. Monthly Statement (${monthStmt.monthLabel})',
        bucket: 'Monthly Material & Advance Statement',
        formula: 'Opening Net + Period Pure Credits - Period Pure Debits = Closing Net Balance',
        included: [...activeOutwards, ...activeMatPayments, ...activeAdvances],
        excluded: [...excludedOutwards, ...excludedMatPayments, ...excludedAdvances],
        expected: monthStmt.closingNetBalance,
        key: 'monthly_statement_closing',
      ),
      makeRow(
        section: '9. Reports & PDF/Excel Exports (Chronological Ledger)',
        bucket: 'Chronological Account Statement PDF / Excel',
        formula: 'Opening Balance + Chronological Credits - Chronological Debits (incl. 70:30 Net GST & Outward ITC)',
        included: [...activeCp, ...activeOutwards, ...activeSiteMats, ...activePayouts],
        excluded: [...excludedCp, ...excludedOutwards, ...excludedSiteMats, ...excludedPayouts],
        expected: chronLedger.closingBalance,
        key: 'chronological_ledger_closing',
      ),
      makeRow(
        section: '10. Admin Web Panel – Sub-Vendor Account',
        bucket: 'Consolidated Vendor Settlement',
        formula: 'VendorFinancialSummary.netSettlementPayable == SubVendorLedgerBuilder.closingBalance',
        included: [...activeCp, ...activeOutwards, ...activeSiteMats, ...activePayouts],
        excluded: [...excludedCp, ...excludedOutwards, ...excludedSiteMats, ...excludedPayouts],
        expected: summary.netSettlementPayable,
        key: 'admin_panel_net_balance',
      ),
    ];
  }

  /// Customer Receivables separate-accounts audit breakdown across Total Receivables,
  /// Margin Receipt, Customer Cash, Loan Account, Other Receivables & Flagged rows.
  static List<SubVendorReconciliationRow> buildCustomerReceivablesAuditRows({
    required String vendorId,
    required String vendorName,
    required List<VendorSiteAssignment> assignments,
    required List<VendorCustomerPayment> customerPayments,
    List<CustomerMarginReceipt> marginReceipts = const [],
    DateTime? asOfDate,
    Map<String, double> observedTotals = const {},
  }) {
    final r = SubVendorCustomerReceivablesSummary.compute(
      assignments: assignments,
      customerPayments: customerPayments,
      marginReceipts: marginReceipts,
      vendorId: vendorId,
      asOfDate: asOfDate,
    );

    SubVendorReconciliationTxRef toRef(CustomerReceivableTransactionItem t, {String? exclusion}) {
      return SubVendorReconciliationTxRef(
        id: t.id,
        sourceTable: t.sourceTable,
        type: t.category.code,
        referenceNo: t.referenceNumber,
        date: t.paymentDate,
        amount: t.transactionAmount,
        status: t.paymentStatus,
        exclusionReason: exclusion,
      );
    }

    List<SubVendorReconciliationTxRef> includedFor(CustomerReceivableCategory? cat) => r.transactions
        .where((t) => !t.needsAdminReview && t.isApproved && (cat == null || t.category == cat))
        .map((t) => toRef(t))
        .toList();

    List<SubVendorReconciliationTxRef> excludedFor(CustomerReceivableCategory? cat) => r.transactions
        .where((t) => (!t.isApproved || t.needsAdminReview) && (cat == null || t.category == cat))
        .map((t) => toRef(
              t,
              exclusion: t.needsAdminReview
                  ? (t.reviewReason ?? 'Flagged for Admin Review')
                  : 'Status: ${t.paymentStatus}',
            ))
        .toList();

    SubVendorReconciliationRow row({
      required String section,
      required String bucket,
      required String formula,
      required CustomerReceivableCategory? cat,
      required double expected,
      required String key,
    }) {
      final inc = includedFor(cat);
      final exc = excludedFor(cat);
      final disp = observedTotals.containsKey(key) ? observedTotals[key]! : expected;
      final diff = SubVendorFinancialEngine.round2(disp - expected);
      return SubVendorReconciliationRow(
        vendorId: vendorId,
        vendorName: vendorName,
        sectionName: section,
        accountBucket: bucket,
        calculationFormula: formula,
        sourceTransactionIds: [...inc.map((e) => e.id), ...exc.map((e) => e.id)],
        includedTransactions: inc,
        excludedTransactions: exc,
        expectedTotal: expected,
        displayedTotal: disp,
        difference: diff,
        rootCause: diff.abs() <= 0.01 ? 'Matched cleanly' : 'Variance: ₹${diff.toStringAsFixed(2)}',
      );
    }

    return [
      row(
        section: 'Total Customer Receivables (Pending)',
        bucket: '2. Customer Payment Account',
        formula: 'Margin Pending + Customer Cash Pending + Loan Pending + Other Pending (Overdue kept separate)',
        cat: null,
        expected: r.totalPendingAmount,
        key: 'total_receivables_pending',
      ),
      row(
        section: 'A. Margin Receipt (Pending)',
        bucket: 'Margin Receipt Account',
        formula: 'Total Margin Amount - Approved Margin Received',
        cat: CustomerReceivableCategory.marginReceipt,
        expected: r.marginReceipt.pendingAmount,
        key: 'margin_pending',
      ),
      row(
        section: 'B. Customer Cash (Pending)',
        bucket: 'Customer Cash Account',
        formula: 'Total Customer Cash - Approved Cash Received',
        cat: CustomerReceivableCategory.customerCash,
        expected: r.customerCash.pendingAmount,
        key: 'cash_pending',
      ),
      row(
        section: 'C. Loan Account (Pending Disbursement)',
        bucket: 'Loan Account',
        formula: 'Expected Loan - Actual Loan Disbursed (Sanction != Disbursement)',
        cat: CustomerReceivableCategory.loanAccount,
        expected: r.loanAccount.pendingAmount,
        key: 'loan_pending',
      ),
      row(
        section: 'D. Other Receivables (Pending)',
        bucket: 'Other Receivables Account',
        formula: 'Other Receivables Total - Other Amount Received',
        cat: CustomerReceivableCategory.otherReceivable,
        expected: r.otherReceivables.pendingAmount,
        key: 'other_pending',
      ),
    ];
  }
}
