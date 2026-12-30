import 'dart:math' as math;
import '../services/sub_vendor_financial_engine.dart';
import '../utils/consumer_no_utils.dart';
import 'customer_margin_receipt.dart';
import 'solar_quotation.dart';
import 'vendor_customer_payment.dart';
import 'vendor_site_assignment.dart';

/// Separate Customer Receivable account categories for Sub-Vendor & Admin views.
enum CustomerReceivableCategory {
  marginReceipt,
  customerCash,
  loanAccount,
  otherReceivable,
  unclassified,
}

/// Extension helpers for display labels & codes.
extension CustomerReceivableCategoryExt on CustomerReceivableCategory {
  String get label {
    switch (this) {
      case CustomerReceivableCategory.marginReceipt:
        return 'Margin Receipt';
      case CustomerReceivableCategory.customerCash:
        return 'Customer Cash';
      case CustomerReceivableCategory.loanAccount:
        return 'Loan Account';
      case CustomerReceivableCategory.otherReceivable:
        return 'Other Receivables';
      case CustomerReceivableCategory.unclassified:
        return 'Admin Review Needed';
    }
  }

  String get code {
    switch (this) {
      case CustomerReceivableCategory.marginReceipt:
        return 'MARGIN_RECEIPT';
      case CustomerReceivableCategory.customerCash:
        return 'CUSTOMER_CASH';
      case CustomerReceivableCategory.loanAccount:
        return 'LOAN_ACCOUNT';
      case CustomerReceivableCategory.otherReceivable:
        return 'OTHER_RECEIVABLE';
      case CustomerReceivableCategory.unclassified:
        return 'UNCLASSIFIED';
    }
  }
}

/// Classification result for an individual customer transaction.
class ClassifiedCustomerPayment {
  final CustomerReceivableCategory category;
  final String? reviewReason;

  const ClassifiedCustomerPayment({
    required this.category,
    this.reviewReason,
  });

  bool get needsAdminReview => category == CustomerReceivableCategory.unclassified;
}

/// Totals for a single Customer Receivable category (paise-safe).
class CustomerReceivableCategoryTotal {
  final CustomerReceivableCategory category;
  final double totalAmount;
  final double receivedAmount;
  final double pendingAmount;
  final double overdueAmount;
  final int siteCount;
  final int transactionCount;

  const CustomerReceivableCategoryTotal({
    required this.category,
    this.totalAmount = 0.0,
    this.receivedAmount = 0.0,
    this.pendingAmount = 0.0,
    this.overdueAmount = 0.0,
    this.siteCount = 0,
    this.transactionCount = 0,
  });

  factory CustomerReceivableCategoryTotal.empty(CustomerReceivableCategory category) {
    return CustomerReceivableCategoryTotal(category: category);
  }
}

/// Transaction row surfaced inside Customer-wise / Category drill-down lists.
class CustomerReceivableTransactionItem {
  final String id;
  final CustomerReceivableCategory category;
  final String sourceTable;
  final String vendorId;
  final String vendorName;
  final String assignmentId; // Site ID
  final String customerId;
  final String customerName;
  final String consumerNo;
  final double totalAmount; // Category total for this customer site
  final double receivedAmount; // Category received so far for this customer site
  final double pendingAmount; // Category pending for this customer site
  final double transactionAmount; // This specific payment/receipt amount
  final String receiptOrTransactionId;
  final DateTime paymentDate;
  final String paymentMode;
  final String referenceNumber;
  final String paymentStatus;
  final bool isApproved;
  final bool isPending;
  final bool isCancelled;
  final bool isOverdue;
  final bool needsAdminReview;
  final String? reviewReason;
  final String? remarks;
  final String? attachmentUrl;

  const CustomerReceivableTransactionItem({
    required this.id,
    required this.category,
    required this.sourceTable,
    required this.vendorId,
    required this.vendorName,
    required this.assignmentId,
    required this.customerId,
    required this.customerName,
    required this.consumerNo,
    required this.totalAmount,
    required this.receivedAmount,
    required this.pendingAmount,
    required this.transactionAmount,
    required this.receiptOrTransactionId,
    required this.paymentDate,
    required this.paymentMode,
    required this.referenceNumber,
    required this.paymentStatus,
    this.isApproved = false,
    this.isPending = false,
    this.isCancelled = false,
    this.isOverdue = false,
    this.needsAdminReview = false,
    this.reviewReason,
    this.remarks,
    this.attachmentUrl,
  });

  CustomerReceivableTransactionItem copyWith({
    double? totalAmount,
    double? receivedAmount,
    double? pendingAmount,
    bool? isOverdue,
  }) {
    return CustomerReceivableTransactionItem(
      id: id,
      category: category,
      sourceTable: sourceTable,
      vendorId: vendorId,
      vendorName: vendorName,
      assignmentId: assignmentId,
      customerId: customerId,
      customerName: customerName,
      consumerNo: consumerNo,
      totalAmount: totalAmount ?? this.totalAmount,
      receivedAmount: receivedAmount ?? this.receivedAmount,
      pendingAmount: pendingAmount ?? this.pendingAmount,
      transactionAmount: transactionAmount,
      receiptOrTransactionId: receiptOrTransactionId,
      paymentDate: paymentDate,
      paymentMode: paymentMode,
      referenceNumber: referenceNumber,
      paymentStatus: paymentStatus,
      isApproved: isApproved,
      isPending: isPending,
      isCancelled: isCancelled,
      isOverdue: isOverdue ?? this.isOverdue,
      needsAdminReview: needsAdminReview,
      reviewReason: reviewReason,
      remarks: remarks,
      attachmentUrl: attachmentUrl,
    );
  }
}

/// Customer-site breakdown across all 4 separated receivable accounts + Overdue.
class CustomerSiteReceivableBreakdown {
  final VendorSiteAssignment assignment;
  final CustomerReceivableCategoryTotal margin;
  final CustomerReceivableCategoryTotal cash;
  final CustomerReceivableCategoryTotal loan;
  final CustomerReceivableCategoryTotal other;
  final double totalAmount;
  final double receivedAmount;
  final double pendingAmount;
  final double overdueAmount;
  final bool isOverdue;
  final int unclassifiedCount;
  final double unclassifiedAmount;

  const CustomerSiteReceivableBreakdown({
    required this.assignment,
    required this.margin,
    required this.cash,
    required this.loan,
    required this.other,
    required this.totalAmount,
    required this.receivedAmount,
    required this.pendingAmount,
    required this.overdueAmount,
    required this.isOverdue,
    this.unclassifiedCount = 0,
    this.unclassifiedAmount = 0.0,
  });

  CustomerReceivableCategoryTotal forCategory(CustomerReceivableCategory cat) {
    switch (cat) {
      case CustomerReceivableCategory.marginReceipt:
        return margin;
      case CustomerReceivableCategory.customerCash:
        return cash;
      case CustomerReceivableCategory.loanAccount:
        return loan;
      case CustomerReceivableCategory.otherReceivable:
        return other;
      case CustomerReceivableCategory.unclassified:
        return CustomerReceivableCategoryTotal(
          category: CustomerReceivableCategory.unclassified,
          totalAmount: unclassifiedAmount,
          receivedAmount: 0.0,
          pendingAmount: 0.0,
          transactionCount: unclassifiedCount,
        );
    }
  }
}

/// Centralized calculation result for Customer Receivables Separate Accounts.
/// Strictly keeps Margin Receipt, Customer Cash, Loan Account, Other Receivables,
/// and Pending vs Overdue separate across Mobile App, Web Panel, and Reports.
class SubVendorCustomerReceivablesSummary {
  final double totalReceivablesContractValue;
  final double totalAmountReceived;
  final double totalPendingAmount;
  final double totalOverdueAmount;
  final int overdueSitesCount;
  final int activeSitesCount;
  final CustomerReceivableCategoryTotal marginReceipt;
  final CustomerReceivableCategoryTotal customerCash;
  final CustomerReceivableCategoryTotal loanAccount;
  final CustomerReceivableCategoryTotal otherReceivables;
  final List<CustomerSiteReceivableBreakdown> siteBreakdowns;
  final List<CustomerReceivableTransactionItem> transactions;
  final List<CustomerReceivableTransactionItem> flaggedForAdminReview;

  const SubVendorCustomerReceivablesSummary({
    required this.totalReceivablesContractValue,
    required this.totalAmountReceived,
    required this.totalPendingAmount,
    required this.totalOverdueAmount,
    required this.overdueSitesCount,
    required this.activeSitesCount,
    required this.marginReceipt,
    required this.customerCash,
    required this.loanAccount,
    required this.otherReceivables,
    required this.siteBreakdowns,
    required this.transactions,
    required this.flaggedForAdminReview,
  });

  /// Rule 5: Total Receivables = Margin Pending + Customer Cash Pending + Loan Pending + Other Pending.
  double get totalCustomerReceivables => totalPendingAmount;

  int get flaggedForAdminReviewCount => flaggedForAdminReview.length;

  CustomerReceivableCategoryTotal categoryTotal(CustomerReceivableCategory cat) {
    switch (cat) {
      case CustomerReceivableCategory.marginReceipt:
        return marginReceipt;
      case CustomerReceivableCategory.customerCash:
        return customerCash;
      case CustomerReceivableCategory.loanAccount:
        return loanAccount;
      case CustomerReceivableCategory.otherReceivable:
        return otherReceivables;
      case CustomerReceivableCategory.unclassified:
        return CustomerReceivableCategoryTotal(
          category: CustomerReceivableCategory.unclassified,
          totalAmount: SubVendorFinancialEngine.sumPaise(
            flaggedForAdminReview,
            (t) => t.transactionAmount,
          ),
          transactionCount: flaggedForAdminReview.length,
        );
    }
  }

  List<CustomerReceivableTransactionItem> transactionsForCategory(
    CustomerReceivableCategory? category,
  ) {
    if (category == null) return transactions;
    return transactions.where((t) => t.category == category).toList();
  }

  /// Classifies an existing transaction without guessing ambiguous records.
  static ClassifiedCustomerPayment classifyPayment(
    VendorCustomerPayment p, {
    VendorSiteAssignment? site,
  }) {
    final pType = p.paymentType.trim().toUpperCase();
    final rawType = (p.rawPaymentType ?? p.paymentType).trim().toUpperCase();
    final stage = p.paymentStage.trim().toUpperCase();
    final addCat = (p.additionalCategory ?? '').trim().toUpperCase();
    final remarks = (p.remarks ?? '').trim().toLowerCase();
    final ref = (p.referenceNumber ?? '').trim().toLowerCase();
    final recNo = (p.receiptNumber ?? '').trim().toLowerCase();
    final combinedText = '$remarks $ref $recNo';

    // 1. Explicit Other / Additional category
    if (addCat.isNotEmpty ||
        rawType == 'ADDITIONAL' ||
        rawType == 'ADDITIONAL PAYMENT' ||
        rawType == 'ADDITIONAL_PAYMENT' ||
        rawType == 'OTHER' ||
        rawType == 'OTHER_RECEIVABLE' ||
        pType == 'ADDITIONAL' ||
        pType == 'OTHER' ||
        stage == 'ADDITIONAL' ||
        stage == 'OTHER' ||
        remarks.contains('extra material') ||
        remarks.contains('extra work') ||
        remarks.contains('meter shift') ||
        remarks.contains('structure height') ||
        remarks.contains('liaisoning') ||
        remarks.contains('service charge')) {
      return const ClassifiedCustomerPayment(
        category: CustomerReceivableCategory.otherReceivable,
      );
    }

    // 2. Bank Loan Disbursement (check explicit loan attributes before keyword heuristics)
    final isCrmLoanType =
        rawType == '2ND PAYMENT' || rawType == '2ND INSTALLMENT';
    if (pType == 'BANK_LOAN' ||
        rawType == 'BANK_LOAN' ||
        stage == 'LOAN_CREDIT' ||
        stage == 'LOAN_DISBURSEMENT' ||
        rawType.contains('LOAN') ||
        (p.loanApplicationId != null &&
            p.loanApplicationId!.trim().isNotEmpty) ||
        (isCrmLoanType && (site?.isBankLoan ?? true))) {
      return const ClassifiedCustomerPayment(
        category: CustomerReceivableCategory.loanAccount,
      );
    }

    // 3. Explicit Margin Receipt markers
    if (stage == 'MARGIN' ||
        stage == 'MARGIN_RECEIPT' ||
        rawType == 'MARGIN' ||
        rawType == 'MARGIN_RECEIPT' ||
        pType == 'MARGIN' ||
        combinedText.contains('margin')) {
      return const ClassifiedCustomerPayment(
        category: CustomerReceivableCategory.marginReceipt,
      );
    }

    // 4. CRM ambiguous generic 'Payment'/'Online'/'Offline' on a Bank Loan site
    final isGenericCrmPayment =
        p.id.startsWith('cpt_') &&
        (rawType.isEmpty ||
            rawType == 'PAYMENT' ||
            rawType == 'CONTRACT' ||
            rawType == 'ONLINE' ||
            rawType == 'OFFLINE');
    if (isGenericCrmPayment && (site?.isBankLoan ?? false)) {
      if (remarks.contains('cash')) {
        return const ClassifiedCustomerPayment(
          category: CustomerReceivableCategory.customerCash,
        );
      }
      return const ClassifiedCustomerPayment(
        category: CustomerReceivableCategory.unclassified,
        reviewReason:
            'CRM payment on Loan site lacks Margin/Cash/Loan category tag.',
      );
    }

    // 5. Explicit Margin via 1st Installment / Advance on Bank Loan site
    final isBankLoanSite = site?.isBankLoan ?? false;
    if (isBankLoanSite &&
        (stage == 'ADVANCE' ||
            rawType == '1ST PAYMENT' ||
            rawType == '1ST INSTALLMENT')) {
      return const ClassifiedCustomerPayment(
        category: CustomerReceivableCategory.marginReceipt,
      );
    }

    // 6. Customer Cash (explicit CASH type or Cash Customer site)
    if (pType == 'CASH' ||
        rawType == 'CASH' ||
        rawType == 'CUSTOMER_CASH' ||
        rawType == '1ST PAYMENT' ||
        rawType == '1ST INSTALLMENT' ||
        (!isBankLoanSite &&
            (isCrmLoanType ||
                rawType == 'PAYMENT' ||
                rawType == 'CONTRACT' ||
                rawType == 'ONLINE' ||
                rawType == 'OFFLINE')) ||
        stage == 'PARTIAL' ||
        stage == 'FINAL' ||
        stage == 'ADVANCE') {
      if (rawType.isEmpty && stage.isEmpty) {
        return const ClassifiedCustomerPayment(
          category: CustomerReceivableCategory.unclassified,
          reviewReason: 'Missing payment_type and payment_stage in source record.',
        );
      }
      return const ClassifiedCustomerPayment(
        category: CustomerReceivableCategory.customerCash,
      );
    }

    // 7. Unknown / unidentifiable category -> Flag for Admin review
    return ClassifiedCustomerPayment(
      category: CustomerReceivableCategory.unclassified,
      reviewReason:
          'Unrecognized payment category (${rawType.isEmpty ? "blank" : rawType} / ${stage.isEmpty ? "blank" : stage}).',
    );
  }

  /// Centralized computation across Dashboard, Category Drill-downs, and Admin Reports.
  static SubVendorCustomerReceivablesSummary compute({
    required List<VendorSiteAssignment> assignments,
    required List<VendorCustomerPayment> customerPayments,
    List<CustomerMarginReceipt> marginReceipts = const [],
    String? vendorId,
    DateTime? asOfDate,
  }) {
    final today = SubVendorFinancialEngine.normalizeDate(asOfDate ?? DateTime.now());
    final activeSites = SubVendorFinancialEngine.filterActiveAssignments(
      assignments,
      vendorId: vendorId,
    );
    final siteById = {for (final s in activeSites) s.id: s};
    final sitesByCustomer = <String, List<VendorSiteAssignment>>{};
    final sitesByConsumerNo = <String, List<VendorSiteAssignment>>{};
    for (final s in activeSites) {
      if (s.customerId.isNotEmpty) {
        sitesByCustomer.putIfAbsent(s.customerId, () => []).add(s);
      }
      final cons = (s.consumerNo ?? '').trim().toUpperCase();
      if (cons.isNotEmpty) {
        sitesByConsumerNo.putIfAbsent(cons, () => []).add(s);
      }
    }

    final dedupedPayments = SubVendorFinancialEngine.deduplicateById(
      customerPayments.where((p) => vendorId == null || vendorId == 'All' || p.vendorId == vendorId),
      (p) => p.id,
    );

    // Group payments cleanly per active assignmentId without double-counting
    final txByAssign = <String, List<_TaggedPayment>>{};
    final looseFlagged = <CustomerReceivableTransactionItem>[];

    for (final p in dedupedPayments) {
      // Check cancelled assignment BEFORE customer fallback so payments for a
      // cancelled site are never re-attributed to another active site of the same customer.
      final isForCancelledSite = p.assignmentId.isNotEmpty &&
          assignments.any(
            (a) =>
                a.id == p.assignmentId &&
                a.status.toLowerCase() == 'cancelled',
          );
      if (isForCancelledSite) continue;

      var site = siteById[p.assignmentId];
      if (site == null && p.customerId.isNotEmpty) {
        final candidates = sitesByCustomer[p.customerId];
        if (candidates != null && candidates.isNotEmpty) {
          site = candidates.first;
        }
      }
      if (site == null) {
        final classified = classifyPayment(p);
        if (classified.needsAdminReview) {
          looseFlagged.add(_toTxItem(
            id: p.id,
            category: classified.category,
            sourceTable: p.id.startsWith('cpt_')
                ? 'customer_payment_transactions'
                : 'vendor_customer_payments',
            p: p,
            site: null,
            reviewReason: classified.reviewReason,
          ));
        }
        continue;
      }

      final classified = classifyPayment(p, site: site);
      txByAssign.putIfAbsent(site.id, () => []).add(
            _TaggedPayment(
              payment: p,
              classified: classified,
              sourceTable: p.id.startsWith('cpt_')
                  ? 'customer_payment_transactions'
                  : 'vendor_customer_payments',
            ),
          );
    }

    // Merge unique CustomerMarginReceipt documents only if not already duplicated
    final marginDocsByAssign = <String, List<CustomerMarginReceipt>>{};
    final seenMarginDocKeys = <String>{};
    for (final mr in marginReceipts) {
      if (mr.marginAmount <= 0) continue;
      if (mr.isPendingConfirmation) continue;
      final refLower = mr.transactionRef.trim().toLowerCase();
      if (refLower == 'pending' || refLower == 'unpaid') continue;

      VendorSiteAssignment? site;
      if (mr.customerId != null && mr.customerId!.isNotEmpty) {
        site = sitesByCustomer[mr.customerId!]?.firstOrNull;
      }
      if (site == null && mr.consumerNo.trim().isNotEmpty) {
        final normCno = ConsumerNoNormalizer.normalize(mr.consumerNo);
        site = sitesByConsumerNo[normCno]?.firstOrNull ??
            sitesByConsumerNo[mr.consumerNo.trim().toUpperCase()]?.firstOrNull;
      }
      if (site == null) continue;

      final uniqueKey =
          '${site.id}_${mr.receiptNo.trim().toUpperCase()}_${mr.marginAmount.toStringAsFixed(2)}';
      if (!seenMarginDocKeys.add(uniqueKey)) continue;

      final existingTxs = txByAssign[site.id] ?? const [];
      final isDup = existingTxs.any((tp) {
        if (tp.classified.category != CustomerReceivableCategory.marginReceipt) {
          return false;
        }
        final existing = tp.payment;
        final eRec = (existing.receiptNumber ?? '').trim().toUpperCase();
        final eRef = (existing.referenceNumber ?? '').trim().toUpperCase();
        final mRec = mr.receiptNo.trim().toUpperCase();
        final mRef = mr.transactionRef.trim().toUpperCase();
        if (mRec.isNotEmpty && (eRec == mRec || eRef == mRec)) return true;
        if (mRef.isNotEmpty && mRef != 'PAID IN CASH' && (eRef == mRef || eRec == mRef)) {
          return true;
        }
        return (existing.amount - mr.marginAmount).abs() < 0.01 &&
            SubVendorFinancialEngine.normalizeDate(existing.paymentDate)
                    .difference(SubVendorFinancialEngine.normalizeDate(mr.paymentDate))
                    .inDays
                    .abs() <=
                1;
      });
      if (!isDup) {
        marginDocsByAssign.putIfAbsent(site.id, () => []).add(mr);
      }
    }

    int totMarginTotalP = 0, totMarginRecvP = 0, totMarginPendP = 0, totMarginOverP = 0;
    int totCashTotalP = 0, totCashRecvP = 0, totCashPendP = 0, totCashOverP = 0;
    int totLoanTotalP = 0, totLoanRecvP = 0, totLoanPendP = 0, totLoanOverP = 0;
    int totOtherTotalP = 0, totOtherRecvP = 0, totOtherPendP = 0, totOtherOverP = 0;
    int totOverdueP = 0;
    int overdueSitesCount = 0;
    int marginSiteCount = 0, cashSiteCount = 0, loanSiteCount = 0, otherSiteCount = 0;
    int marginTxCount = 0, cashTxCount = 0, loanTxCount = 0, otherTxCount = 0;

    final siteBreakdowns = <CustomerSiteReceivableBreakdown>[];
    final allTransactions = <CustomerReceivableTransactionItem>[];
    final flaggedTransactions = <CustomerReceivableTransactionItem>[...looseFlagged];

    for (final site in activeSites) {
      final siteTxs = txByAssign[site.id] ?? const [];
      final siteMarginDocs = marginDocsByAssign[site.id] ?? const [];

      int txMarginRecvP = 0;
      int txCashRecvP = 0;
      int txLoanRecvP = 0;
      int txOtherRecvP = 0;
      int txOtherPendingP = 0;
      int unclassifiedCount = 0;
      int unclassifiedAmtP = 0;

      for (final tp in siteTxs) {
        final amtP = SubVendorFinancialEngine.toPaise(tp.payment.amount);
        final cat = tp.classified.category;
        if (tp.payment.isApproved) {
          switch (cat) {
            case CustomerReceivableCategory.marginReceipt:
              txMarginRecvP += amtP;
              break;
            case CustomerReceivableCategory.customerCash:
              txCashRecvP += amtP;
              break;
            case CustomerReceivableCategory.loanAccount:
              txLoanRecvP += amtP;
              break;
            case CustomerReceivableCategory.otherReceivable:
              txOtherRecvP += amtP;
              break;
            case CustomerReceivableCategory.unclassified:
              unclassifiedCount++;
              unclassifiedAmtP += amtP;
              break;
          }
        } else if (!tp.payment.isCancelled &&
            cat == CustomerReceivableCategory.otherReceivable) {
          txOtherPendingP += amtP;
        } else if (!tp.payment.isCancelled &&
            cat == CustomerReceivableCategory.unclassified) {
          unclassifiedCount++;
          unclassifiedAmtP += amtP;
        }
      }

      int docMarginRecvP = 0;
      for (final mr in siteMarginDocs) {
        docMarginRecvP += SubVendorFinancialEngine.toPaise(mr.marginAmount);
      }

      // Compute site-level Total / Received / Pending for each of the 4 accounts
      int marginTotalP = 0;
      int marginRecvP = txMarginRecvP + docMarginRecvP;
      int loanTotalP = 0;
      // NEVER treat loan_sanctioned_amount as loan disbursement; only actual credits!
      int loanRecvP = math.max(
        SubVendorFinancialEngine.toPaise(site.totalLoanCredited),
        txLoanRecvP,
      );
      int cashTotalP = 0;
      int cashRecvP = txCashRecvP;
      final int siteTotP = SubVendorFinancialEngine.toPaise(site.effectiveSiteAmount);

      if (site.isBankLoan) {
        final expLoanVal = site.expectedLoan > 0
            ? site.expectedLoan
            : (site.loanSanctionedAmount > 0 ? site.loanSanctionedAmount : site.loanAppliedAmount);
        loanTotalP = SubVendorFinancialEngine.toPaise(expLoanVal);

        final rem10Val = site.remaining10;
        marginTotalP = SubVendorFinancialEngine.toPaise(rem10Val);
        if (marginTotalP < marginRecvP) {
          marginTotalP = marginRecvP;
        }
        // Check legacy customer_margin_received column without double counting tx
        final legacyMarginP = SubVendorFinancialEngine.toPaise(
          site.customerMarginReceived ?? 0.0,
        );
        if (legacyMarginP > marginRecvP) {
          marginRecvP = legacyMarginP;
          if (marginTotalP < marginRecvP) marginTotalP = marginRecvP;
        }

        // Contract cash residual beyond Expected Loan + 10% Margin (e.g. Part Cash + Part Loan)
        final cashContractResidualP = math.max(0, siteTotP - marginTotalP - loanTotalP);
        final hasItemizedNonLoanTx = siteTxs.any(
          (t) => t.classified.category != CustomerReceivableCategory.loanAccount,
        ) || siteMarginDocs.isNotEmpty;
        final siteCashP = SubVendorFinancialEngine.toPaise(site.totalCashReceived);
        // If only aggregate site totalCashReceived exists (no itemized cash/margin txs), allocate up to 10% Margin first
        if (!hasItemizedNonLoanTx && siteCashP > 0) {
          final marginFromSiteP = math.min(siteCashP, marginTotalP);
          if (marginFromSiteP > marginRecvP) {
            marginRecvP = marginFromSiteP;
          }
        }
        // Legacy aggregate extra cash stored directly on site beyond Margin when no itemized cash txs exist
        final unlinkedSiteCashP = math.max(0, siteCashP - marginRecvP);
        if (cashRecvP == 0 && unlinkedSiteCashP > 0 && cashContractResidualP > 0) {
          cashRecvP = math.min(unlinkedSiteCashP, cashContractResidualP);
        }
        cashTotalP = math.max(cashContractResidualP, cashRecvP);
        if (loanTotalP < loanRecvP) {
          loanTotalP = loanRecvP;
        }
      } else {
        // Pure Cash Customer site
        marginTotalP = marginRecvP; // 0 unless explicit margin tx/doc recorded
        loanTotalP = loanRecvP; // 0 unless explicit loan credit recorded
        cashTotalP = math.max(0, siteTotP - marginTotalP - loanTotalP);
        final legacyPaidP = SubVendorFinancialEngine.toPaise(
          math.max(site.totalCashReceived, site.effectiveReceivedAmount),
        );
        final nonCashRecvP =
            marginRecvP + loanRecvP + txOtherRecvP + SubVendorFinancialEngine.toPaise(site.customerAdditionalPaidAmount);
        if (cashRecvP == 0 && legacyPaidP > nonCashRecvP) {
          cashRecvP = legacyPaidP - nonCashRecvP;
        }
        if (cashTotalP < cashRecvP) {
          cashTotalP = cashRecvP;
        }
      }

      final otherRecvP = math.max(
        txOtherRecvP,
        SubVendorFinancialEngine.toPaise(site.customerAdditionalPaidAmount),
      );
      final otherPendP = txOtherPendingP;
      final otherTotP = otherRecvP + otherPendP;

      final marginPendP = math.max(0, marginTotalP - marginRecvP);
      final cashPendP = math.max(0, cashTotalP - cashRecvP);
      final loanPendP = math.max(0, loanTotalP - loanRecvP);

      final sitePendTotalP = marginPendP + cashPendP + loanPendP + otherPendP;
      final dueDate = site.customerPaymentDueDate;
      final isOverdue = dueDate != null &&
          SubVendorFinancialEngine.normalizeDate(dueDate).isBefore(today) &&
          sitePendTotalP > 0;
      final siteOverdueP = isOverdue ? sitePendTotalP : 0;

      if (isOverdue) {
        overdueSitesCount++;
        totOverdueP += siteOverdueP;
      }

      if (marginTotalP > 0 || marginRecvP > 0) marginSiteCount++;
      if (cashTotalP > 0 || cashRecvP > 0) cashSiteCount++;
      if (loanTotalP > 0 || loanRecvP > 0) loanSiteCount++;
      if (otherTotP > 0 || otherRecvP > 0) otherSiteCount++;

      totMarginTotalP += marginTotalP;
      totMarginRecvP += marginRecvP;
      totMarginPendP += marginPendP;
      if (isOverdue) totMarginOverP += marginPendP;

      totCashTotalP += cashTotalP;
      totCashRecvP += cashRecvP;
      totCashPendP += cashPendP;
      if (isOverdue) totCashOverP += cashPendP;

      totLoanTotalP += loanTotalP;
      totLoanRecvP += loanRecvP;
      totLoanPendP += loanPendP;
      if (isOverdue) totLoanOverP += loanPendP;

      totOtherTotalP += otherTotP;
      totOtherRecvP += otherRecvP;
      totOtherPendP += otherPendP;
      if (isOverdue) totOtherOverP += otherPendP;

      final marginCat = CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.marginReceipt,
        totalAmount: SubVendorFinancialEngine.fromPaise(marginTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(marginRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(marginPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(isOverdue ? marginPendP : 0),
        siteCount: (marginTotalP > 0 || marginRecvP > 0) ? 1 : 0,
      );
      final cashCat = CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.customerCash,
        totalAmount: SubVendorFinancialEngine.fromPaise(cashTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(cashRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(cashPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(isOverdue ? cashPendP : 0),
        siteCount: (cashTotalP > 0 || cashRecvP > 0) ? 1 : 0,
      );
      final loanCat = CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.loanAccount,
        totalAmount: SubVendorFinancialEngine.fromPaise(loanTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(loanRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(loanPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(isOverdue ? loanPendP : 0),
        siteCount: (loanTotalP > 0 || loanRecvP > 0) ? 1 : 0,
      );
      final otherCat = CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.otherReceivable,
        totalAmount: SubVendorFinancialEngine.fromPaise(otherTotP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(otherRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(otherPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(isOverdue ? otherPendP : 0),
        siteCount: (otherTotP > 0 || otherRecvP > 0) ? 1 : 0,
      );

      final breakdown = CustomerSiteReceivableBreakdown(
        assignment: site,
        margin: marginCat,
        cash: cashCat,
        loan: loanCat,
        other: otherCat,
        totalAmount: SubVendorFinancialEngine.fromPaise(
          marginTotalP + cashTotalP + loanTotalP + otherTotP,
        ),
        receivedAmount: SubVendorFinancialEngine.fromPaise(
          marginRecvP + cashRecvP + loanRecvP + otherRecvP,
        ),
        pendingAmount: SubVendorFinancialEngine.fromPaise(sitePendTotalP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(siteOverdueP),
        isOverdue: isOverdue,
        unclassifiedCount: unclassifiedCount,
        unclassifiedAmount: SubVendorFinancialEngine.fromPaise(unclassifiedAmtP),
      );
      siteBreakdowns.add(breakdown);

      // Build customer-wise detailed transactions bound to their category total/received/pending
      for (final tp in siteTxs) {
        final cat = tp.classified.category;
        final catTot = breakdown.forCategory(cat);
        final item = _toTxItem(
          id: tp.payment.id,
          category: cat,
          sourceTable: tp.sourceTable,
          p: tp.payment,
          site: site,
          catTotal: catTot,
          isOverdue: isOverdue,
          reviewReason: tp.classified.reviewReason,
        );
        allTransactions.add(item);
        if (item.needsAdminReview) {
          flaggedTransactions.add(item);
        } else {
          switch (cat) {
            case CustomerReceivableCategory.marginReceipt:
              marginTxCount++;
              break;
            case CustomerReceivableCategory.customerCash:
              cashTxCount++;
              break;
            case CustomerReceivableCategory.loanAccount:
              loanTxCount++;
              break;
            case CustomerReceivableCategory.otherReceivable:
              otherTxCount++;
              break;
            case CustomerReceivableCategory.unclassified:
              break;
          }
        }
      }

      // Add non-duplicate CustomerMarginReceipt doc rows to transaction list
      for (final mr in siteMarginDocs) {
        marginTxCount++;
        allTransactions.add(
          CustomerReceivableTransactionItem(
            id: 'mr_${mr.receiptNo}',
            category: CustomerReceivableCategory.marginReceipt,
            sourceTable: 'customer_documents',
            vendorId: site.vendorId,
            vendorName: site.vendorName ?? 'Sub-Vendor',
            assignmentId: site.id,
            customerId: site.customerId,
            customerName: mr.customerName.trim().isNotEmpty
                ? mr.customerName
                : (site.customerName ?? 'Customer'),
            consumerNo: mr.consumerNo.trim().isNotEmpty
                ? mr.consumerNo
                : (site.consumerNo ?? '—'),
            totalAmount: marginCat.totalAmount,
            receivedAmount: marginCat.receivedAmount,
            pendingAmount: marginCat.pendingAmount,
            transactionAmount: SubVendorFinancialEngine.round2(mr.marginAmount),
            receiptOrTransactionId: mr.receiptNo,
            paymentDate: mr.paymentDate,
            paymentMode: mr.paymentMode,
            referenceNumber: mr.transactionRef.isNotEmpty ? mr.transactionRef : mr.receiptNo,
            paymentStatus: 'Approved',
            isApproved: true,
            isPending: false,
            isCancelled: false,
            isOverdue: isOverdue,
            remarks: mr.notes,
            attachmentUrl: mr.fileUrl,
          ),
        );
      }
    }

    allTransactions.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));

    return SubVendorCustomerReceivablesSummary(
      totalReceivablesContractValue: SubVendorFinancialEngine.fromPaise(
        totMarginTotalP + totCashTotalP + totLoanTotalP + totOtherTotalP,
      ),
      totalAmountReceived: SubVendorFinancialEngine.fromPaise(
        totMarginRecvP + totCashRecvP + totLoanRecvP + totOtherRecvP,
      ),
      totalPendingAmount: SubVendorFinancialEngine.fromPaise(
        totMarginPendP + totCashPendP + totLoanPendP + totOtherPendP,
      ),
      totalOverdueAmount: SubVendorFinancialEngine.fromPaise(totOverdueP),
      overdueSitesCount: overdueSitesCount,
      activeSitesCount: activeSites.length,
      marginReceipt: CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.marginReceipt,
        totalAmount: SubVendorFinancialEngine.fromPaise(totMarginTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(totMarginRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(totMarginPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(totMarginOverP),
        siteCount: marginSiteCount,
        transactionCount: marginTxCount,
      ),
      customerCash: CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.customerCash,
        totalAmount: SubVendorFinancialEngine.fromPaise(totCashTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(totCashRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(totCashPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(totCashOverP),
        siteCount: cashSiteCount,
        transactionCount: cashTxCount,
      ),
      loanAccount: CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.loanAccount,
        totalAmount: SubVendorFinancialEngine.fromPaise(totLoanTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(totLoanRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(totLoanPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(totLoanOverP),
        siteCount: loanSiteCount,
        transactionCount: loanTxCount,
      ),
      otherReceivables: CustomerReceivableCategoryTotal(
        category: CustomerReceivableCategory.otherReceivable,
        totalAmount: SubVendorFinancialEngine.fromPaise(totOtherTotalP),
        receivedAmount: SubVendorFinancialEngine.fromPaise(totOtherRecvP),
        pendingAmount: SubVendorFinancialEngine.fromPaise(totOtherPendP),
        overdueAmount: SubVendorFinancialEngine.fromPaise(totOtherOverP),
        siteCount: otherSiteCount,
        transactionCount: otherTxCount,
      ),
      siteBreakdowns: siteBreakdowns,
      transactions: allTransactions,
      flaggedForAdminReview: flaggedTransactions,
    );
  }

  static CustomerReceivableTransactionItem _toTxItem({
    required String id,
    required CustomerReceivableCategory category,
    required String sourceTable,
    required VendorCustomerPayment p,
    required VendorSiteAssignment? site,
    CustomerReceivableCategoryTotal? catTotal,
    bool isOverdue = false,
    String? reviewReason,
  }) {
    final cleanId = id.startsWith('cpt_') ? id.substring(4) : id;
    final st = p.status.trim();
    final isPend = st.toLowerCase() == 'pending';
    return CustomerReceivableTransactionItem(
      id: id,
      category: category,
      sourceTable: sourceTable,
      vendorId: p.vendorId.isNotEmpty ? p.vendorId : (site?.vendorId ?? ''),
      vendorName: p.vendorName ?? site?.vendorName ?? 'Sub-Vendor',
      assignmentId: site?.id ?? p.assignmentId,
      customerId: site?.customerId ?? p.customerId,
      customerName: (p.customerName?.trim().isNotEmpty ?? false)
          ? p.customerName!
          : (site?.customerName ?? 'Customer'),
      consumerNo: (p.consumerNo?.trim().isNotEmpty ?? false)
          ? p.consumerNo!
          : (site?.consumerNo ?? '—'),
      totalAmount: catTotal?.totalAmount ?? p.amount,
      receivedAmount: catTotal?.receivedAmount ?? (p.isApproved ? p.amount : 0.0),
      pendingAmount: catTotal?.pendingAmount ?? 0.0,
      transactionAmount: SubVendorFinancialEngine.round2(p.amount),
      receiptOrTransactionId: (p.receiptNumber?.trim().isNotEmpty ?? false)
          ? p.receiptNumber!
          : cleanId,
      paymentDate: p.paymentDate,
      paymentMode: p.paymentMode,
      referenceNumber: (p.referenceNumber?.trim().isNotEmpty ?? false)
          ? p.referenceNumber!
          : '—',
      paymentStatus: st.isNotEmpty ? st : 'Pending',
      isApproved: p.isApproved,
      isPending: isPend,
      isCancelled: p.isCancelled,
      isOverdue: isOverdue,
      needsAdminReview: category == CustomerReceivableCategory.unclassified,
      reviewReason: reviewReason,
      remarks: p.remarks,
      attachmentUrl: p.attachmentUrl,
    );
  }

  /// Safely parses a `customer_documents` row (`Customer Margin Money Receipt`)
  /// without falling back to CustomerMarginReceipt's 16,000 default when missing.
  static CustomerMarginReceipt? parseMarginReceiptDocumentRow(
    Map<String, dynamic> row, {
    String? fallbackCustomerName,
  }) {
    final extracted = row['extracted_data'];
    if (extracted is! Map) return null;
    final exMap = Map<String, dynamic>.from(extracted);
    final rawAmt = (exMap['margin_amount'] as num?)?.toDouble() ?? 0.0;
    if (rawAmt <= 0) return null;

    final merged = <String, dynamic>{
      ...exMap,
      if (row['id'] != null) 'id': row['id'].toString(),
      if (row['customer_id'] != null) 'customer_id': row['customer_id'].toString(),
      if (row['consumer_no'] != null &&
          (exMap['consumer_no']?.toString().trim().isEmpty ?? true))
        'consumer_no': row['consumer_no'].toString(),
      if (fallbackCustomerName != null &&
          (exMap['customer_name']?.toString().trim().isEmpty ?? true))
        'customer_name': fallbackCustomerName,
      if (row['file_url'] != null &&
          (exMap['file_url']?.toString().trim().isEmpty ?? true))
        'file_url': row['file_url'].toString(),
      if (row['document_name'] != null) 'file_name': row['document_name'].toString(),
      if (row['created_at'] != null && exMap['created_at'] == null)
        'created_at': row['created_at'].toString(),
      if (exMap['payment_date'] == null &&
          exMap['receipt_date'] == null &&
          row['created_at'] != null)
        'payment_date': row['created_at'].toString(),
    };
    return CustomerMarginReceipt.fromJson(merged);
  }

  /// Merges non-duplicate CRM `customer_payment_transactions` rows into
  /// [existingPayments] for active assigned sites identically across Mobile & Web.
  static List<VendorCustomerPayment> mergeCrmTransactions({
    required List<VendorCustomerPayment> existingPayments,
    required List<Map<String, dynamic>> crmRows,
    required List<VendorSiteAssignment> activeSites,
  }) {
    final merged = List<VendorCustomerPayment>.from(existingPayments);
    final assignsByCustomer = <String, List<VendorSiteAssignment>>{};
    for (final a in activeSites) {
      if (a.status.toLowerCase() == 'cancelled' || a.customerId.isEmpty) continue;
      assignsByCustomer.putIfAbsent(a.customerId, () => []).add(a);
    }

    for (final row in crmRows) {
      final statusRaw = (row['status'] as String? ?? 'Valid').trim();
      final deleted = row['deleted'] == true;
      final verStatus = (row['verification_status'] as String? ?? 'Pending').trim();
      final amt = (row['amount'] as num?)?.toDouble() ?? 0.0;
      final custId = row['customer_id']?.toString() ?? '';
      final custAssigns = assignsByCustomer[custId];
      if (amt <= 0 || custAssigns == null || custAssigns.isEmpty) continue;
      final a = custAssigns.first;

      final String resolvedStatus;
      if (deleted || statusRaw.toLowerCase() == 'cancelled') {
        resolvedStatus = 'Cancelled';
      } else if (verStatus.toLowerCase() == 'rejected') {
        resolvedStatus = 'Rejected';
      } else if (verStatus.toLowerCase() == 'void' || statusRaw.toLowerCase() == 'void') {
        resolvedStatus = 'Void';
      } else if (verStatus.toLowerCase() == 'verified' ||
          verStatus.toLowerCase() == 'approved') {
        resolvedStatus = 'Approved';
      } else if (statusRaw.toLowerCase() == 'valid') {
        resolvedStatus = verStatus.isNotEmpty ? verStatus : 'Valid';
      } else {
        resolvedStatus = statusRaw;
      }

      final pDate = row['payment_date'] != null
          ? DateTime.tryParse(row['payment_date'].toString()) ?? DateTime.now()
          : DateTime.now();
      final ref = (row['reference_number']?.toString() ?? '').trim();

      final isDuplicate = merged.any((existing) {
        if (existing.assignmentId != a.id) return false;
        final eRef = (existing.referenceNumber ?? '').trim();
        if (ref.isNotEmpty && eRef.isNotEmpty && eRef.toUpperCase() == ref.toUpperCase()) {
          return true;
        }
        return (existing.amount - amt).abs() < 0.01 &&
            SubVendorFinancialEngine.normalizeDate(existing.paymentDate)
                    .difference(SubVendorFinancialEngine.normalizeDate(pDate))
                    .inDays
                    .abs() <=
                1;
      });
      if (isDuplicate) continue;

      final rawTypeStr = row['payment_type']?.toString();
      final addCat = row['additional_category']?.toString();
      final rawPType = (rawTypeStr ?? 'Payment').toLowerCase();
      final isLoan = rawPType.contains('loan') || rawPType.contains('bank');
      merged.add(
        VendorCustomerPayment(
          id: 'cpt_${row['id']}',
          assignmentId: a.id,
          vendorId: a.vendorId,
          customerId: custId,
          paymentType: isLoan ? 'BANK_LOAN' : 'CASH',
          paymentStage: (addCat != null && addCat.trim().isNotEmpty) ||
                  rawPType.contains('additional')
              ? 'ADDITIONAL'
              : (isLoan ? 'LOAN_CREDIT' : 'PARTIAL'),
          amount: amt,
          paymentDate: pDate,
          paymentMode: row['payment_mode']?.toString() ?? 'Bank Transfer',
          referenceNumber: ref.isNotEmpty ? ref : null,
          bankName: isLoan ? a.loanBankName : null,
          loanApplicationId: isLoan ? a.loanApplicationId : null,
          remarks: row['remarks']?.toString(),
          status: resolvedStatus,
          customerName: a.customerName,
          consumerNo: a.consumerNo,
          vendorName: a.vendorName,
          vendorCode: a.vendorCode,
          rawPaymentType: rawTypeStr,
          additionalCategory: addCat,
        ),
      );
    }

    merged.sort((x, y) => y.paymentDate.compareTo(x.paymentDate));
    return SubVendorFinancialEngine.deduplicateById(merged, (e) => e.id);
  }

  /// Builds customer-wise Margin Receipt view records backed by actual payment records
  /// (read-only view; never creates duplicate receipts or modifies accounting totals).
  static List<SubVendorMarginReceiptViewItem> buildMarginReceiptViewItems({
    required List<CustomerMarginReceipt> receipts,
    required SubVendorCustomerReceivablesSummary receivables,
    required List<VendorSiteAssignment> assignments,
  }) {
    final activeSites = SubVendorFinancialEngine.filterActiveAssignments(assignments);
    final byCustomerId = <String, CustomerSiteReceivableBreakdown>{};
    final byConsumerNo = <String, CustomerSiteReceivableBreakdown>{};
    for (final sb in receivables.siteBreakdowns) {
      if (sb.assignment.customerId.isNotEmpty) {
        byCustomerId[sb.assignment.customerId] = sb;
      }
      final cons = ConsumerNoNormalizer.normalize(sb.assignment.consumerNo ?? '');
      if (cons.isNotEmpty) {
        byConsumerNo[cons] = sb;
      }
    }

    final siteByCust = <String, VendorSiteAssignment>{
      for (final a in activeSites)
        if (a.customerId.isNotEmpty) a.customerId: a,
    };
    final siteByCons = <String, VendorSiteAssignment>{
      for (final a in activeSites)
        if (ConsumerNoNormalizer.normalize(a.consumerNo ?? '').isNotEmpty)
          ConsumerNoNormalizer.normalize(a.consumerNo ?? ''): a,
    };

    // Deduplicate receipts by receiptNo + customerId/consumerNo
    final seenKeys = <String>{};
    final deduped = <CustomerMarginReceipt>[];
    for (final r in receipts) {
      final key =
          '${r.receiptNo.trim().toUpperCase()}_${r.customerId ?? ''}_${ConsumerNoNormalizer.normalize(r.consumerNo)}';
      if (seenKeys.add(key)) {
        deduped.add(r);
      }
    }

    final results = <SubVendorMarginReceiptViewItem>[];
    for (final receipt in deduped) {
      final consKey = ConsumerNoNormalizer.normalize(receipt.consumerNo);
      final sb = (receipt.customerId != null && receipt.customerId!.isNotEmpty
              ? byCustomerId[receipt.customerId!]
              : null) ??
          (consKey.isNotEmpty ? byConsumerNo[consKey] : null);
      final site = sb?.assignment ??
          (receipt.customerId != null && receipt.customerId!.isNotEmpty
              ? siteByCust[receipt.customerId!]
              : null) ??
          (consKey.isNotEmpty ? siteByCons[consKey] : null);

      final actualMarginTotal = sb != null && sb.margin.totalAmount > 0.01
          ? sb.margin.totalAmount
          : receipt.marginAmount;
      final actualReceived = sb != null
          ? sb.margin.receivedAmount
          : (receipt.isPendingConfirmation
              ? 0.0
              : (receipt.marginAmount > 0 ? receipt.marginAmount : 0.0));
      final actualPending = sb != null
          ? sb.margin.pendingAmount
          : SubVendorFinancialEngine.round2(
              (actualMarginTotal - actualReceived).clamp(0.0, actualMarginTotal),
            );

      results.add(
        SubVendorMarginReceiptViewItem(
          receipt: receipt,
          assignment: site,
          totalMarginAmount: SubVendorFinancialEngine.round2(actualMarginTotal),
          amountReceived: SubVendorFinancialEngine.round2(actualReceived),
          pendingAmount: SubVendorFinancialEngine.round2(actualPending),
        ),
      );
    }

    results.sort((a, b) => b.receipt.receiptDate.compareTo(a.receipt.receiptDate));
    return results;
  }

  /// Parses a `customer_documents` row (`Bank Loan Quotation` / `Solar Quotation`)
  /// safely into a [SolarQuotation], returning `null` if unusable.
  static SolarQuotation? parseQuotationDocumentRow(
    Map<String, dynamic> row, {
    String? fallbackCustomerName,
    String? fallbackConsumerNo,
    String? fallbackCapacity,
  }) {
    final extracted = row['extracted_data'];
    final Map<String, dynamic> exMap = extracted is Map
        ? Map<String, dynamic>.from(extracted)
        : <String, dynamic>{};

    final quoteNo = exMap['quotation_no']?.toString().trim();
    final custName = (exMap['customer_name']?.toString().trim().isNotEmpty ?? false)
        ? exMap['customer_name'].toString().trim()
        : (fallbackCustomerName ?? '');
    final consNo = (exMap['consumer_no']?.toString().trim().isNotEmpty ?? false)
        ? exMap['consumer_no'].toString().trim()
        : (row['consumer_no']?.toString().trim().isNotEmpty ?? false)
            ? row['consumer_no'].toString().trim()
            : (fallbackConsumerNo ?? '');

    if ((quoteNo == null || quoteNo.isEmpty) &&
        custName.isEmpty &&
        consNo.isEmpty) {
      return null;
    }

    final merged = <String, dynamic>{
      ...exMap,
      if ((exMap['id']?.toString().isEmpty ?? true) && row['id'] != null)
        'id': row['id'].toString(),
      if (row['customer_id'] != null &&
          (exMap['customer_id']?.toString().isEmpty ?? true))
        'customer_id': row['customer_id'].toString(),
      if (consNo.isNotEmpty) 'consumer_no': consNo,
      if (custName.isNotEmpty) 'customer_name': custName,
      if ((exMap['system_capacity']?.toString().trim().isEmpty ?? true) &&
          (fallbackCapacity?.trim().isNotEmpty ?? false))
        'system_capacity': fallbackCapacity!.trim(),
      if (row['file_url'] != null &&
          (exMap['file_url']?.toString().trim().isEmpty ?? true))
        'file_url': row['file_url'].toString(),
      if (row['document_name'] != null &&
          (exMap['pdf_file_name']?.toString().trim().isEmpty ?? true))
        'pdf_file_name': row['document_name'].toString(),
      if (row['created_at'] != null && exMap['created_at'] == null)
        'created_at': row['created_at'].toString(),
      if (row['created_at'] != null && exMap['quotation_date'] == null)
        'quotation_date': row['created_at'].toString(),
    };
    return SolarQuotation.fromJson(merged);
  }

  /// Finds the saved quotation for [site], or builds a deterministic read-only
  /// [SolarQuotation] from [site] when `effectiveSiteAmount > 0`.
  static SolarQuotation? findOrSynthesizeQuotationForSite({
    required VendorSiteAssignment site,
    required List<SolarQuotation> quotations,
  }) {
    final normCons = ConsumerNoNormalizer.normalize(site.consumerNo ?? '');
    for (final q in quotations) {
      if (site.customerId.isNotEmpty && q.customerId == site.customerId) {
        return q;
      }
      if (normCons.isNotEmpty &&
          ConsumerNoNormalizer.normalize(q.consumerNo) == normCons) {
        return q;
      }
    }
    if (site.effectiveSiteAmount <= 0.0) return null;

    final total = site.effectiveSiteAmount;
    final taxable = site.quotationTaxableAmount != null && site.quotationTaxableAmount! > 0
        ? site.quotationTaxableAmount!
        : SubVendorFinancialEngine.round2(total / 1.089);
    final gst = site.quotationGstAmount != null && site.quotationGstAmount! >= 0 && site.quotationTaxableAmount != null && site.quotationTaxableAmount! > 0
        ? site.quotationGstAmount!
        : SubVendorFinancialEngine.round2(total - taxable);
    final isLoan = site.isBankLoan;
    final loanAmt = isLoan
        ? (site.expectedLoan > 0
            ? site.expectedLoan
            : SubVendorFinancialEngine.round2(total * 0.90))
        : 0.0;
    final marginOrCash = isLoan
        ? SubVendorFinancialEngine.round2((total - loanAmt).clamp(0.0, total))
        : total;
    final qDate = site.quotationDate ?? site.assignedDate;
    final capStr = site.siteCapacityKw > 0
        ? '${site.siteCapacityKw.toStringAsFixed(site.siteCapacityKw % 1 == 0 ? 0 : 1)} kW'
        : '3 kW';

    return SolarQuotation.create(
      id: 'site_q_${site.id}',
      customerId: site.customerId.isNotEmpty ? site.customerId : null,
      consumerNo: site.consumerNo?.trim() ?? '',
      customerName: site.customerName?.trim().isNotEmpty == true
          ? site.customerName!.trim()
          : 'Customer Site',
      address: site.customerAddress?.trim() ?? '',
      villageCity: site.customerVillageCity?.trim() ?? '',
      district: 'Dhule',
      mobileNo: site.customerMobile?.trim() ?? '',
      quotationNo: site.refQuotationNo?.trim().isNotEmpty == true
          ? site.refQuotationNo!.trim()
          : null,
      quotationDate: qDate,
      systemCapacity: capStr,
      totalSystemCost: taxable,
      gstAmount: gst,
      grandTotal: total,
      bankLoanAmount: loanAmt,
      customerContribution: marginOrCash,
      bankName: site.loanBankName?.trim().isNotEmpty == true
          ? site.loanBankName!.trim()
          : null,
      paymentMode: isLoan ? 'Bank Loan' : 'Cash',
    );
  }

  /// Finds the saved Margin Receipt (paired with live payment figures) for [site],
  /// or builds a deterministic read-only [SubVendorMarginReceiptViewItem] when
  /// `site.isBankLoan && site.effectiveSiteAmount > 0`.
  static SubVendorMarginReceiptViewItem? findOrSynthesizeMarginReceiptForSite({
    required VendorSiteAssignment site,
    required List<CustomerMarginReceipt> marginReceipts,
    SubVendorCustomerReceivablesSummary? receivables,
  }) {
    final normCons = ConsumerNoNormalizer.normalize(site.consumerNo ?? '');
    CustomerMarginReceipt? matched;
    for (final r in marginReceipts) {
      if (site.customerId.isNotEmpty && r.customerId == site.customerId) {
        matched = r;
        break;
      }
      if (normCons.isNotEmpty &&
          ConsumerNoNormalizer.normalize(r.consumerNo) == normCons) {
        matched = r;
        break;
      }
    }

    final siteBreakdown = receivables?.siteBreakdowns
        .cast<CustomerSiteReceivableBreakdown?>()
        .firstWhere(
          (sb) =>
              sb != null &&
              (sb.assignment.id == site.id ||
                  (site.customerId.isNotEmpty &&
                      sb.assignment.customerId == site.customerId) ||
                  (normCons.isNotEmpty &&
                      ConsumerNoNormalizer.normalize(
                            sb.assignment.consumerNo ?? '',
                          ) ==
                          normCons)),
          orElse: () => null,
        );

    if (matched != null) {
      final totalM = siteBreakdown != null && siteBreakdown.margin.totalAmount > 0.01
          ? siteBreakdown.margin.totalAmount
          : matched.marginAmount;
      final recvM = siteBreakdown != null
          ? siteBreakdown.margin.receivedAmount
          : (matched.isPendingConfirmation ? 0.0 : matched.marginAmount);
      final pendM = siteBreakdown != null
          ? siteBreakdown.margin.pendingAmount
          : SubVendorFinancialEngine.round2((totalM - recvM).clamp(0.0, totalM));
      return SubVendorMarginReceiptViewItem(
        receipt: matched,
        assignment: site,
        totalMarginAmount: SubVendorFinancialEngine.round2(totalM),
        amountReceived: SubVendorFinancialEngine.round2(recvM),
        pendingAmount: SubVendorFinancialEngine.round2(pendM),
      );
    }

    if (!site.isBankLoan || site.effectiveSiteAmount <= 0.0) return null;

    final totalCost = site.effectiveSiteAmount;
    final totalMargin = siteBreakdown != null && siteBreakdown.margin.totalAmount > 0.01
        ? siteBreakdown.margin.totalAmount
        : site.remaining10;
    final recvMargin = siteBreakdown != null
        ? siteBreakdown.margin.receivedAmount
        : site.totalCashReceived;
    final pendMargin = siteBreakdown != null
        ? siteBreakdown.margin.pendingAmount
        : SubVendorFinancialEngine.round2((totalMargin - recvMargin).clamp(0.0, totalMargin));
    final loanAmt = SubVendorFinancialEngine.round2((totalCost - totalMargin).clamp(0.0, totalCost));
    final qDate = site.quotationDate ?? site.assignedDate;
    final capStr = site.siteCapacityKw > 0
        ? '${site.siteCapacityKw.toStringAsFixed(site.siteCapacityKw % 1 == 0 ? 0 : 1)} kW'
        : '3 kW';

    final receipt = CustomerMarginReceipt.create(
      id: 'site_mmr_${site.id}',
      customerId: site.customerId.isNotEmpty ? site.customerId : null,
      consumerNo: site.consumerNo?.trim() ?? '',
      customerName: site.customerName?.trim().isNotEmpty == true
          ? site.customerName!.trim()
          : 'Customer Site',
      address: site.customerAddress?.trim() ?? '',
      villageCity: site.customerVillageCity?.trim() ?? '',
      district: 'Dhule',
      mobileNo: site.customerMobile?.trim() ?? '',
      receiptDate: qDate,
      quotationNo: site.refQuotationNo?.trim().isNotEmpty == true
          ? site.refQuotationNo!.trim()
          : null,
      quotationDate: qDate,
      systemCapacity: capStr,
      totalSystemCost: totalCost,
      bankLoanAmount: loanAmt,
      marginAmount: totalMargin,
      paymentMode: recvMargin > 0.01 ? 'Cash' : 'Pending',
      transactionRef: recvMargin > 0.01 ? 'Paid in Cash' : 'Pending',
      paymentDate: qDate,
      bankName: site.loanBankName?.trim().isNotEmpty == true
          ? site.loanBankName!.trim()
          : null,
      loanApplicationNo: site.loanApplicationId?.trim() ?? '',
    );

    return SubVendorMarginReceiptViewItem(
      receipt: receipt,
      assignment: site,
      totalMarginAmount: SubVendorFinancialEngine.round2(totalMargin),
      amountReceived: SubVendorFinancialEngine.round2(recvMargin),
      pendingAmount: SubVendorFinancialEngine.round2(pendMargin),
    );
  }

  /// Appends read-only fallback [SolarQuotation] entries for active [assignments]
  /// that have `effectiveSiteAmount > 0` and no saved quotation yet.
  static List<SolarQuotation> withMissingSiteQuotations({
    required List<SolarQuotation> existing,
    required List<VendorSiteAssignment> assignments,
  }) {
    final result = List<SolarQuotation>.from(existing);
    for (final site in SubVendorFinancialEngine.filterActiveAssignments(assignments)) {
      if (site.effectiveSiteAmount <= 0.0) continue;
      final normCons = ConsumerNoNormalizer.normalize(site.consumerNo ?? '');
      final alreadyPresent = result.any(
        (q) =>
            (site.customerId.isNotEmpty && q.customerId == site.customerId) ||
            (normCons.isNotEmpty &&
                ConsumerNoNormalizer.normalize(q.consumerNo) == normCons),
      );
      if (!alreadyPresent) {
        final synth = findOrSynthesizeQuotationForSite(
          site: site,
          quotations: result,
        );
        if (synth != null) result.add(synth);
      }
    }
    return result;
  }

  /// Appends read-only fallback [CustomerMarginReceipt] entries for active Loan
  /// [assignments] that have `effectiveSiteAmount > 0` and no saved receipt yet.
  static List<CustomerMarginReceipt> withMissingSiteMarginReceipts({
    required List<CustomerMarginReceipt> existing,
    required List<VendorSiteAssignment> assignments,
  }) {
    final result = List<CustomerMarginReceipt>.from(existing);
    for (final site in SubVendorFinancialEngine.filterActiveAssignments(assignments)) {
      if (!site.isBankLoan || site.effectiveSiteAmount <= 0.0) continue;
      final normCons = ConsumerNoNormalizer.normalize(site.consumerNo ?? '');
      final alreadyPresent = result.any(
        (r) =>
            (site.customerId.isNotEmpty && r.customerId == site.customerId) ||
            (normCons.isNotEmpty &&
                ConsumerNoNormalizer.normalize(r.consumerNo) == normCons),
      );
      if (!alreadyPresent) {
        final fallback = findOrSynthesizeMarginReceiptForSite(
          site: site,
          marginReceipts: result,
        );
        if (fallback != null && fallback.receipt.marginAmount > 0) {
          result.add(fallback.receipt);
        }
      }
    }
    return result;
  }
}

/// Combined customer-wise Margin Receipt view model pairing an official
/// [CustomerMarginReceipt] with real-time payment totals from actual records.
class SubVendorMarginReceiptViewItem {
  final CustomerMarginReceipt receipt;
  final VendorSiteAssignment? assignment;
  final double totalMarginAmount;
  final double amountReceived;
  final double pendingAmount;

  const SubVendorMarginReceiptViewItem({
    required this.receipt,
    this.assignment,
    required this.totalMarginAmount,
    required this.amountReceived,
    required this.pendingAmount,
  });
}

class _TaggedPayment {
  final VendorCustomerPayment payment;
  final ClassifiedCustomerPayment classified;
  final String sourceTable;

  const _TaggedPayment({
    required this.payment,
    required this.classified,
    required this.sourceTable,
  });
}
