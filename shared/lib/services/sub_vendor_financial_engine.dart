import 'dart:math' as math;
import 'package:intl/intl.dart';
import '../models/customer_margin_receipt.dart';
import '../models/solar_quotation.dart';
import '../models/sub_vendor_account_ledger.dart';
import '../models/sub_vendor_customer_receivables.dart';
import '../models/sub_vendor_material_outward.dart';
import '../models/vendor_customer_payment.dart';
import '../models/vendor_material_transaction.dart';
import '../models/vendor_payout.dart';
import '../models/vendor_site_assignment.dart';

/// Decimal-safe financial calculation result for a single Material Outward row.
class MaterialOutwardRowCalculation {
  final double quantity;
  final double ratePerUnit;
  final double gstPercentage;
  final String gstMode; // 'EXCLUSIVE' | 'INCLUSIVE'
  final String taxSupplyType; // 'INTRA_STATE' | 'INTER_STATE'
  final String taxCategory; // 'TAXABLE' | 'EXEMPT' | 'NIL_RATED'
  final double baseAmount;
  final double gstAmount;
  final double cgstPercentage;
  final double cgstAmount;
  final double sgstPercentage;
  final double sgstAmount;
  final double igstPercentage;
  final double igstAmount;
  final double finalAmount;

  const MaterialOutwardRowCalculation({
    required this.quantity,
    required this.ratePerUnit,
    required this.gstPercentage,
    this.gstMode = 'EXCLUSIVE',
    this.taxSupplyType = 'INTRA_STATE',
    this.taxCategory = 'TAXABLE',
    required this.baseAmount,
    required this.gstAmount,
    this.cgstPercentage = 0.0,
    this.cgstAmount = 0.0,
    this.sgstPercentage = 0.0,
    this.sgstAmount = 0.0,
    this.igstPercentage = 0.0,
    this.igstAmount = 0.0,
    required this.finalAmount,
  });
}

/// Decimal-safe multi-row financial rollup for a Material Outward voucher.
class MaterialOutwardTotalsCalculation {
  final int totalItems;
  final double totalQuantity;
  final double subtotal;
  final double totalCgst;
  final double totalSgst;
  final double totalIgst;
  final double totalGst;
  final double grandTotal;
  final Map<double, double> gstByRate;

  const MaterialOutwardTotalsCalculation({
    required this.totalItems,
    required this.totalQuantity,
    required this.subtotal,
    this.totalCgst = 0.0,
    this.totalSgst = 0.0,
    this.totalIgst = 0.0,
    required this.totalGst,
    required this.grandTotal,
    this.gstByRate = const {},
  });
}

/// GST and ITC classification breakdown for materials.
class MaterialGstBreakdownResult {
  final double material5Taxable;
  final double material5Gst;
  final double material5Total;

  final double material18Taxable;
  final double material18Gst;
  final double material18Total;

  final double otherAndZeroTaxable;
  final double otherAndZeroGst;
  final double otherAndZeroTotal;

  final double totalTaxable;
  final double totalInvoiceGst;
  final double totalEligibleInputGst;
  final double totalIneligibleInputGst;
  final double totalMaterialCost;

  const MaterialGstBreakdownResult({
    required this.material5Taxable,
    required this.material5Gst,
    required this.material5Total,
    required this.material18Taxable,
    required this.material18Gst,
    required this.material18Total,
    this.otherAndZeroTaxable = 0.0,
    this.otherAndZeroGst = 0.0,
    this.otherAndZeroTotal = 0.0,
    required this.totalTaxable,
    required this.totalInvoiceGst,
    required this.totalEligibleInputGst,
    this.totalIneligibleInputGst = 0.0,
    required this.totalMaterialCost,
  });
}

/// Normalized ledger extraction result used consistently by Dashboards,
/// Summaries, PDFs, CSVs, and Settlement calculators without double counting.
class SubVendorCentralLedgerExtras {
  final double activeOutwardCost;
  final double activeOutwardSubtotal;
  final double activeOutwardGst;
  final double manualLedgerOutwardCost;
  final double directVendorPayments;
  final double directAdvancesGiven;
  final double directAdvanceRefunds;

  const SubVendorCentralLedgerExtras({
    this.activeOutwardCost = 0.0,
    this.activeOutwardSubtotal = 0.0,
    this.activeOutwardGst = 0.0,
    this.manualLedgerOutwardCost = 0.0,
    this.directVendorPayments = 0.0,
    this.directAdvancesGiven = 0.0,
    this.directAdvanceRefunds = 0.0,
  });

  double get totalOutwardCost =>
      SubVendorFinancialEngine.round2(activeOutwardCost + manualLedgerOutwardCost);
}

/// Period-grouped financial summary (Daily, Monthly, Financial Year).
class PeriodReconciliationSummary {
  final String periodKey;
  final String periodLabel;
  final int entryCount;
  final double totalQuantity;
  final double subtotal;
  final double totalGst;
  final double grandTotal;
  final double totalCredit;
  final double totalDebit;
  final double netEffect;

  const PeriodReconciliationSummary({
    required this.periodKey,
    required this.periodLabel,
    this.entryCount = 0,
    this.totalQuantity = 0.0,
    this.subtotal = 0.0,
    this.totalGst = 0.0,
    this.grandTotal = 0.0,
    this.totalCredit = 0.0,
    this.totalDebit = 0.0,
    this.netEffect = 0.0,
  });
}

/// Reconciled Passbook balances split explicitly per Accounting Section rules.
class SubVendorSeparatedBalances {
  final double openingBalance;
  final double totalCredit;
  final double totalDebit;
  final double netBalance; // Opening + Credit - Debit (+ Cr = Payable, - Dr = Receivable)

  final double openingMaterialReceivable;
  final double totalMaterialOutward;
  final double totalMaterialPaymentsReceived;
  final double materialReceivableBalance; // Closing Material Receivable (+ = Receivable from Vendor)

  final double openingAdvanceBalance;
  final double totalAdvanceGiven;
  final double totalAdvanceRefundReceived;
  final double advanceBalance; // Closing Advance Balance (+ = Advance lying with Vendor)

  // Separated 5-Account Breakdown (excluding mixed mirror rows when built from unified views)
  final double customerCollectionsCredit;
  final double siteMaterialNetDebit;
  final double payoutsDisbursedDebit;
  final double pureAdvanceGiven;
  final double pureAdvanceRefundReceived;
  final double pureAdvanceBalance;

  const SubVendorSeparatedBalances({
    this.openingBalance = 0.0,
    required this.totalCredit,
    required this.totalDebit,
    required this.netBalance,
    this.openingMaterialReceivable = 0.0,
    required this.totalMaterialOutward,
    required this.totalMaterialPaymentsReceived,
    required this.materialReceivableBalance,
    this.openingAdvanceBalance = 0.0,
    required this.totalAdvanceGiven,
    required this.totalAdvanceRefundReceived,
    required this.advanceBalance,
    this.customerCollectionsCredit = 0.0,
    this.siteMaterialNetDebit = 0.0,
    this.payoutsDisbursedDebit = 0.0,
    this.pureAdvanceGiven = 0.0,
    this.pureAdvanceRefundReceived = 0.0,
    this.pureAdvanceBalance = 0.0,
  });

  bool get isPayable => netBalance > 0.001;
  bool get isReceivable => netBalance < -0.001;
  double get closingMaterialReceivable => materialReceivableBalance;
  double get closingAdvanceBalance => advanceBalance;
}

/// Monthly Account Statement data calculated deterministically from the centralized engine.
class SubVendorMonthlyStatement {
  final int year;
  final int month;
  final String monthLabel;
  final double openingMaterialReceivable;
  final double openingAdvanceBalance;
  final double openingNetBalance;
  final int outwardCount;
  final double totalTaxableAmount;
  final double totalCgst;
  final double totalSgst;
  final double totalIgst;
  final double totalGst;
  final double totalMaterialValue;
  final double totalMaterialPaymentReceived;
  final double totalAdvanceGiven;
  final double totalAdvanceRefundReceived;
  final double closingMaterialReceivable;
  final double closingAdvanceBalance;
  final double closingNetBalance;
  final Map<double, double> gstByRate;
  final List<SubVendorMaterialOutward> outwards;
  final List<SubVendorAccountLedgerEntry> ledgerEntries;

  const SubVendorMonthlyStatement({
    required this.year,
    required this.month,
    required this.monthLabel,
    required this.openingMaterialReceivable,
    required this.openingAdvanceBalance,
    required this.openingNetBalance,
    required this.outwardCount,
    required this.totalTaxableAmount,
    required this.totalCgst,
    required this.totalSgst,
    required this.totalIgst,
    required this.totalGst,
    required this.totalMaterialValue,
    required this.totalMaterialPaymentReceived,
    required this.totalAdvanceGiven,
    required this.totalAdvanceRefundReceived,
    required this.closingMaterialReceivable,
    required this.closingAdvanceBalance,
    required this.closingNetBalance,
    this.gstByRate = const {},
    this.outwards = const [],
    this.ledgerEntries = const [],
  });

  bool get isNetReceivable => closingNetBalance < -0.001;
  bool get isNetPayable => closingNetBalance > 0.001;
}

/// Centralized, decimal-safe Calculation & Reconciliation Engine for the entire
/// Sub-Vendor Module across Web Admin, Sub-Vendor Portal, Mobile App, PDFs, and CSVs.
///
/// Standardized Sign Convention (Party Passbook / Option A):
/// - Credit (+ Cr): Increases balance payable to Sub-Vendor / reduces vendor debit
///   (Customer Collections, Bank Loan Credits, Material Returns, Material Payments
///    received from Sub-Vendor, Advance Refunds received from Sub-Vendor).
/// - Debit (- Dr): Increases deduction or receivable from Sub-Vendor
///   (Material Outward, Site Material Issues, SIYA Charges, Approved Expenses,
///    Statutory Net GST, Approved Contractual GST Recoveries, Payouts & Advances Given).
class SubVendorFinancialEngine {
  static final NumberFormat currencyFormatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static final NumberFormat pdfCurrencyFormatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs. ',
    decimalDigits: 2,
  );

  /// Format an amount cleanly in Indian Rupees (e.g., ₹1,34,440.26).
  static String formatCurrency(double amount, {bool asciiPrefix = false}) {
    final val = round2(amount);
    return asciiPrefix ? pdfCurrencyFormatter.format(val) : currencyFormatter.format(val);
  }

  /// Convert rupee amount to integer paise to prevent IEEE-754 drift.
  static int toPaise(double amount) {
    if (amount.isNaN || amount.isInfinite) return 0;
    return (amount * 100.0).round();
  }

  /// Convert integer paise back to rounded rupees.
  static double fromPaise(int paise) => paise / 100.0;

  /// Round strictly to 2 decimal places using paise arithmetic.
  static double round2(double value) => fromPaise(toPaise(value));

  /// Sum an iterable of doubles in exact integer paise.
  static double sumPaise<T>(Iterable<T> items, double Function(T item) selector) {
    int total = 0;
    for (final item in items) {
      total += toPaise(selector(item));
    }
    return fromPaise(total);
  }

  /// Deduplicates records by non-empty ID while keeping insertion order
  /// (protects against duplicate rows merged from multiple views/queries).
  static List<T> deduplicateById<T>(
    Iterable<T> items,
    String Function(T item) idSelector,
  ) {
    final seen = <String>{};
    final result = <T>[];
    for (final item in items) {
      final id = idSelector(item).trim();
      if (id.isNotEmpty) {
        if (!seen.add(id)) continue;
      }
      result.add(item);
    }
    return result;
  }

  /// Infers nearest statutory GST slab (5% / 18% / 12% / 28% / 0%) from header totals
  /// when a legacy/header-only Material Outward has no line items.
  static double inferGstRateFromHeader({
    required double taxable,
    required double gstAmount,
  }) {
    if (taxable <= 0.001 || gstAmount <= 0.001) return 0.0;
    final pct = (gstAmount / taxable) * 100.0;
    for (final slab in const [5.0, 12.0, 18.0, 28.0]) {
      if ((pct - slab).abs() < 0.75) return slab;
    }
    return round2(pct);
  }

  /// Authoritative active (non-cancelled) site assignments filter.
  static List<VendorSiteAssignment> filterActiveAssignments(
    Iterable<VendorSiteAssignment> assignments, {
    String? vendorId,
  }) {
    return deduplicateById(assignments, (a) => a.id).where((a) {
      if (vendorId != null && vendorId.isNotEmpty && vendorId != 'All' && a.vendorId != vendorId) {
        return false;
      }
      return a.status.trim().toLowerCase() != 'cancelled';
    }).toList();
  }

  /// Authoritative financial site material issues/returns filter
  /// (excludes Cancelled records and zero-financial RECEIPT_ACK physical acknowledgements).
  static List<VendorMaterialTransaction> filterActiveSiteMaterials(
    Iterable<VendorMaterialTransaction> materials, {
    String? vendorId,
    String? assignmentId,
  }) {
    return deduplicateById(materials, (m) => m.id).where((m) {
      if (vendorId != null && vendorId.isNotEmpty && vendorId != 'All' && m.vendorId != vendorId) {
        return false;
      }
      if (assignmentId != null && assignmentId.isNotEmpty && m.assignmentId != assignmentId) {
        return false;
      }
      return m.isActive && !m.isReceiptAck;
    }).toList();
  }

  /// Calculates total Approved Customer Payments in paise.
  /// Strictly excludes Pending, Rejected, Void, and Cancelled records.
  static double calculateApprovedCustomerPaymentTotal(
    Iterable<VendorCustomerPayment> payments, {
    String? vendorId,
    String? assignmentId,
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    int totalP = 0;
    for (final p in deduplicateById(payments, (e) => e.id)) {
      if (vendorId != null && vendorId.isNotEmpty && vendorId != 'All' && p.vendorId != vendorId) {
        continue;
      }
      if (assignmentId != null && assignmentId.isNotEmpty && p.assignmentId != assignmentId) {
        continue;
      }
      if (!p.isApproved) continue;
      if ((fromDate != null || toDate != null) &&
          !isWithinDateRange(p.paymentDate, fromDate: fromDate, toDate: toDate)) {
        continue;
      }
      totalP += toPaise(p.amount);
    }
    return fromPaise(totalP);
  }

  /// Normalize any DateTime (including UTC timestamps) to local calendar midnight
  /// so date filters never drop boundary-day transactions due to timezone offsets.
  static DateTime normalizeDate(DateTime dt) {
    final local = dt.isUtc ? dt.toLocal() : dt;
    return DateTime(local.year, local.month, local.day);
  }

  /// Parse dynamic date inputs safely into local calendar date.
  static DateTime parseCalendarDate(dynamic value, {DateTime? fallback}) {
    if (value is DateTime) return normalizeDate(value);
    if (value != null) {
      final raw = value.toString().trim();
      if (raw.isNotEmpty) {
        final dateOnlyMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
        if (dateOnlyMatch != null && !raw.contains('T')) {
          final y = int.parse(dateOnlyMatch.group(1)!);
          final m = int.parse(dateOnlyMatch.group(2)!);
          final d = int.parse(dateOnlyMatch.group(3)!);
          return DateTime(y, m, d);
        }
        final parsed = DateTime.tryParse(raw);
        if (parsed != null) return normalizeDate(parsed);
      }
    }
    return normalizeDate(fallback ?? DateTime.now());
  }

  /// Inclusive calendar-date range check.
  static bool isWithinDateRange(
    DateTime date, {
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final target = normalizeDate(date);
    if (fromDate != null && target.isBefore(normalizeDate(fromDate))) {
      return false;
    }
    if (toDate != null && target.isAfter(normalizeDate(toDate))) {
      return false;
    }
    return true;
  }

  static String dayKey(DateTime date) {
    final d = normalizeDate(date);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String monthKey(DateTime date) {
    final d = normalizeDate(date);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  static String monthLabel(DateTime date) => DateFormat('MMM yyyy').format(normalizeDate(date));

  /// Indian Financial Year (April 1 to March 31).
  static String financialYearKey(DateTime date) {
    final d = normalizeDate(date);
    final startYear = d.month >= 4 ? d.year : d.year - 1;
    final endSuffix = (startYear + 1).toString().substring(2);
    return 'FY $startYear-$endSuffix';
  }

  // ---------------------------------------------------------------------------
  // 1. MATERIAL OUTWARD ROW & TOTAL CALCULATIONS
  // ---------------------------------------------------------------------------

  /// Calculates a single Material Outward row with exact 2-decimal rounding:
  /// - Exempt / Nil-rated forces 0% GST.
  /// - EXCLUSIVE: Base = round2(Qty * Rate), GST = round2(Base * GST% / 100), Final = round2(Base + GST)
  /// - INCLUSIVE: Final = round2(Qty * Rate), Base = round2(Final / (1 + GST% / 100)), GST = round2(Final - Base)
  /// - INTRA_STATE: CGST = round2(GST / 2), SGST = round2(GST - CGST), IGST = 0
  /// - INTER_STATE: IGST = GST, CGST = 0, SGST = 0
  static MaterialOutwardRowCalculation calculateOutwardRow({
    required double quantity,
    required double ratePerUnit,
    double gstPercentage = 0.0,
    String gstMode = 'EXCLUSIVE',
    String taxSupplyType = 'INTRA_STATE',
    String taxCategory = 'TAXABLE',
  }) {
    final safeQty = quantity < 0 ? 0.0 : quantity;
    final safeRate = ratePerUnit < 0 ? 0.0 : ratePerUnit;
    final mode = gstMode.trim().toUpperCase() == 'INCLUSIVE' ? 'INCLUSIVE' : 'EXCLUSIVE';
    final supply = taxSupplyType.trim().toUpperCase() == 'INTER_STATE' ? 'INTER_STATE' : 'INTRA_STATE';
    final cat = taxCategory.trim().toUpperCase();
    final effectiveCat = (cat == 'EXEMPT' || cat == 'NIL_RATED') ? cat : 'TAXABLE';
    final safeGstPct = effectiveCat == 'TAXABLE' ? (gstPercentage < 0 ? 0.0 : round2(gstPercentage)) : 0.0;

    late final double base;
    late final double gstAmt;
    late final double finalAmt;

    if (mode == 'INCLUSIVE' && safeGstPct > 0.0) {
      final gross = round2(safeQty * safeRate);
      base = round2(gross / (1.0 + (safeGstPct / 100.0)));
      gstAmt = round2(gross - base);
      finalAmt = gross;
    } else {
      base = round2(safeQty * safeRate);
      gstAmt = safeGstPct == 0.0 ? 0.0 : round2(base * (safeGstPct / 100.0));
      finalAmt = round2(base + gstAmt);
    }

    late final double cgstPct, cgstAmt, sgstPct, sgstAmt, igstPct, igstAmt;
    if (supply == 'INTER_STATE') {
      igstPct = safeGstPct;
      igstAmt = gstAmt;
      cgstPct = 0.0;
      cgstAmt = 0.0;
      sgstPct = 0.0;
      sgstAmt = 0.0;
    } else {
      cgstPct = round2(safeGstPct / 2.0);
      sgstPct = round2(safeGstPct - cgstPct);
      cgstAmt = round2(gstAmt / 2.0);
      sgstAmt = round2(gstAmt - cgstAmt);
      igstPct = 0.0;
      igstAmt = 0.0;
    }

    return MaterialOutwardRowCalculation(
      quantity: round2(safeQty),
      ratePerUnit: round2(safeRate),
      gstPercentage: safeGstPct,
      gstMode: mode,
      taxSupplyType: supply,
      taxCategory: effectiveCat,
      baseAmount: base,
      gstAmount: gstAmt,
      cgstPercentage: cgstPct,
      cgstAmount: cgstAmt,
      sgstPercentage: sgstPct,
      sgstAmount: sgstAmt,
      igstPercentage: igstPct,
      igstAmount: igstAmt,
      finalAmount: finalAmt,
    );
  }

  /// Normalizes every outward line item so stored base/gst/cgst/sgst/igst/total match exact formula.
  static List<SubVendorMaterialOutwardItem> normalizeOutwardItems(
    List<SubVendorMaterialOutwardItem> items, {
    String? outwardId,
  }) {
    return items.map((item) {
      final calc = calculateOutwardRow(
        quantity: item.quantity,
        ratePerUnit: item.unitRate,
        gstPercentage: item.gstPercentage,
        gstMode: item.gstMode,
        taxSupplyType: item.taxSupplyType,
        taxCategory: item.taxCategory,
      );
      return item.copyWith(
        outwardId: outwardId ?? item.outwardId,
        quantity: item.quantity,
        unitRate: calc.ratePerUnit,
        gstMode: calc.gstMode,
        taxSupplyType: calc.taxSupplyType,
        taxCategory: calc.taxCategory,
        baseAmount: calc.baseAmount,
        gstPercentage: calc.gstPercentage,
        gstAmount: calc.gstAmount,
        cgstPercentage: calc.cgstPercentage,
        cgstAmount: calc.cgstAmount,
        sgstPercentage: calc.sgstPercentage,
        sgstAmount: calc.sgstAmount,
        igstPercentage: calc.igstPercentage,
        igstAmount: calc.igstAmount,
        totalPrice: calc.finalAmount,
      );
    }).toList();
  }

  /// Aggregates multi-row Material Outward totals in exact paise so that:
  /// Subtotal = sum(row.baseAmount), Total GST = sum(row.gstAmount),
  /// Grand Total = Subtotal + Total GST.
  static MaterialOutwardTotalsCalculation calculateOutwardTotals(
    List<SubVendorMaterialOutwardItem> items,
  ) {
    int qtyPaise = 0;
    int subPaise = 0;
    int cgstPaise = 0;
    int sgstPaise = 0;
    int igstPaise = 0;
    int gstPaise = 0;
    final Map<double, int> gstBucketsPaise = {};

    for (final item in items) {
      // Preserve historical DB snapshot values when present; recompute dynamically otherwise.
      final bool hasSavedSnapshot = item.id.trim().isNotEmpty &&
          (item.totalPrice > 0.001 || item.baseAmount > 0.001) &&
          ((item.taxCategory.trim().toUpperCase() == 'EXEMPT' ||
                  item.taxCategory.trim().toUpperCase() == 'NIL_RATED')
              ? item.gstAmount <= 0.001
              : true);
      final row = hasSavedSnapshot
          ? (() {
              final effPct = (item.taxCategory.trim().toUpperCase() == 'EXEMPT' ||
                      item.taxCategory.trim().toUpperCase() == 'NIL_RATED')
                  ? 0.0
                  : item.gstPercentage;
              final base = round2(item.baseAmount);
              final gst = round2(item.gstAmount);
              final isInter = item.taxSupplyType.trim().toUpperCase() == 'INTER_STATE';
              final bool hasSplit = item.cgstAmount > 0.001 ||
                  item.sgstAmount > 0.001 ||
                  item.igstAmount > 0.001 ||
                  gst <= 0.001;
              final cgst = hasSplit ? round2(item.cgstAmount) : (isInter ? 0.0 : round2(gst / 2.0));
              final sgst = hasSplit ? round2(item.sgstAmount) : (isInter ? 0.0 : round2(gst - cgst));
              final igst = hasSplit ? round2(item.igstAmount) : (isInter ? gst : 0.0);
              return MaterialOutwardRowCalculation(
                quantity: item.quantity,
                ratePerUnit: item.unitRate,
                baseAmount: base,
                gstPercentage: effPct,
                cgstPercentage: item.cgstPercentage,
                cgstAmount: cgst,
                sgstPercentage: item.sgstPercentage,
                sgstAmount: sgst,
                igstPercentage: item.igstPercentage,
                igstAmount: igst,
                gstAmount: gst,
                finalAmount: item.totalPrice > 0.001 ? round2(item.totalPrice) : round2(base + gst),
                gstMode: item.gstMode,
                taxSupplyType: item.taxSupplyType,
                taxCategory: item.taxCategory,
              );
            })()
          : calculateOutwardRow(
              quantity: item.quantity,
              ratePerUnit: item.unitRate,
              gstPercentage: item.gstPercentage,
              gstMode: item.gstMode,
              taxSupplyType: item.taxSupplyType,
              taxCategory: item.taxCategory,
            );
      qtyPaise += toPaise(item.quantity);
      subPaise += toPaise(row.baseAmount);
      cgstPaise += toPaise(row.cgstAmount);
      sgstPaise += toPaise(row.sgstAmount);
      igstPaise += toPaise(row.igstAmount);
      final rowGstP = toPaise(row.gstAmount);
      gstPaise += rowGstP;
      gstBucketsPaise[row.gstPercentage] =
          (gstBucketsPaise[row.gstPercentage] ?? 0) + rowGstP;
    }

    return MaterialOutwardTotalsCalculation(
      totalItems: items.length,
      totalQuantity: fromPaise(qtyPaise),
      subtotal: fromPaise(subPaise),
      totalCgst: fromPaise(cgstPaise),
      totalSgst: fromPaise(sgstPaise),
      totalIgst: fromPaise(igstPaise),
      totalGst: fromPaise(gstPaise),
      grandTotal: fromPaise(subPaise + gstPaise),
      gstByRate: {
        for (final e in gstBucketsPaise.entries) e.key: fromPaise(e.value),
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 2. STATUS, COLLECTION & DYNAMIC SITE MATERIAL GST HELPERS
  // ---------------------------------------------------------------------------

  /// Only 'Approved' and 'Paid' payouts (or legacy blank) reduce payable balance.
  /// Excludes 'Pending', 'Rejected', and 'Cancelled'.
  static bool isDisbursedPayout(VendorPayout payout) {
    final st = payout.status.trim().toLowerCase();
    return st.isEmpty || st == 'paid' || st == 'approved';
  }

  /// Reconciles site realized collections consistently with SQL GREATEST rule.
  static double reconcileSiteReceivedAmount(
    VendorSiteAssignment assignment, {
    List<VendorCustomerPayment> siteCustomerPayments = const [],
  }) {
    final storedMax = math.max(
      assignment.totalCustomerReceived,
      assignment.customerPaidAmount,
    );
    int approvedCpPaise = 0;
    for (final cp in siteCustomerPayments) {
      if (cp.assignmentId == assignment.id && cp.isApproved) {
        approvedCpPaise += toPaise(cp.amount);
      }
    }
    return round2(math.max(storedMax, fromPaise(approvedCpPaise)));
  }

  /// Centralized calculation for Customer Receivables Separate Accounts
  /// (Margin Receipt, Customer Cash, Loan Account, Other Receivables, Overdue).
  static SubVendorCustomerReceivablesSummary computeCustomerReceivables({
    required List<VendorSiteAssignment> assignments,
    required List<VendorCustomerPayment> customerPayments,
    List<CustomerMarginReceipt> marginReceipts = const [],
    String? vendorId,
    DateTime? asOfDate,
  }) {
    return SubVendorCustomerReceivablesSummary.compute(
      assignments: assignments,
      customerPayments: customerPayments,
      marginReceipts: marginReceipts,
      vendorId: vendorId,
      asOfDate: asOfDate,
    );
  }

  /// Classifies Site Materials (`VendorMaterialTransaction`) by actual GST rate
  /// and `isItcEligible` flag without misrouting 0% GST items into 18%.
  static MaterialGstBreakdownResult classifySiteMaterialsGst(
    List<VendorMaterialTransaction> materials,
  ) {
    int m5Tax = 0, m5Gst = 0;
    int m18Tax = 0, m18Gst = 0;
    int mOtherTax = 0, mOtherGst = 0;
    int eligibleItc = 0, ineligibleItc = 0;

    for (final item in materials) {
      if (!item.isActive || item.isReceiptAck) continue;
      final sign = item.isReturn ? -1 : 1;
      final rate = item.gstRate;
      final taxP = sign * toPaise(item.taxableAmount);
      final gstP = sign * toPaise(item.gstAmount);

      if ((rate - 5.0).abs() < 0.01) {
        m5Tax += taxP;
        m5Gst += gstP;
      } else if ((rate - 18.0).abs() < 0.01) {
        m18Tax += taxP;
        m18Gst += gstP;
      } else {
        mOtherTax += taxP;
        mOtherGst += gstP;
      }

      if (item.isItcEligible) {
        eligibleItc += gstP;
      } else {
        ineligibleItc += gstP;
      }
    }

    final m5Tot = m5Tax + m5Gst;
    final m18Tot = m18Tax + m18Gst;
    final mOtherTot = mOtherTax + mOtherGst;
    final totTax = m5Tax + m18Tax + mOtherTax;
    final totGst = m5Gst + m18Gst + mOtherGst;

    return MaterialGstBreakdownResult(
      material5Taxable: fromPaise(m5Tax),
      material5Gst: fromPaise(m5Gst),
      material5Total: fromPaise(m5Tot),
      material18Taxable: fromPaise(m18Tax),
      material18Gst: fromPaise(m18Gst),
      material18Total: fromPaise(m18Tot),
      otherAndZeroTaxable: fromPaise(mOtherTax),
      otherAndZeroGst: fromPaise(mOtherGst),
      otherAndZeroTotal: fromPaise(mOtherTot),
      totalTaxable: fromPaise(totTax),
      totalInvoiceGst: fromPaise(totGst),
      totalEligibleInputGst: fromPaise(eligibleItc),
      totalIneligibleInputGst: fromPaise(ineligibleItc),
      totalMaterialCost: fromPaise(totTax + totGst),
    );
  }

  /// Expands active site-allocated Material Outwards (`assignmentId != null`)
  /// into read-only [VendorMaterialTransaction] rows so site settlements, GST ITC
  /// comparisons, and drill-downs reflect linked dispatch materials identically
  /// without duplicating records in Postgres.
  static List<VendorMaterialTransaction> outwardItemsAsSiteTransactions(
    List<SubVendorMaterialOutward> outwards, {
    String? assignmentIdFilter,
  }) {
    final result = <VendorMaterialTransaction>[];
    for (final o in outwards) {
      if (!o.isActive) continue;
      final aId = o.assignmentId;
      if (aId == null || aId.isEmpty) continue;
      if (assignmentIdFilter != null && aId != assignmentIdFilter) continue;

      if (o.items.isNotEmpty) {
        for (var idx = 0; idx < o.items.length; idx++) {
          final item = o.items[idx];
          final effMode = item.gstMode.trim().isNotEmpty ? item.gstMode : o.gstMode;
          final effSupply = item.taxSupplyType.trim().isNotEmpty
              ? item.taxSupplyType
              : o.taxSupplyType;
          final effTaxCat = item.taxCategory.trim().toUpperCase();
          final calc = calculateOutwardRow(
            quantity: item.quantity,
            ratePerUnit: item.unitRate,
            gstPercentage: item.gstPercentage,
            gstMode: effMode,
            taxSupplyType: effSupply,
            taxCategory: effTaxCat,
          );
          final double effectiveRate =
              (effTaxCat == 'EXEMPT' || effTaxCat == 'NIL_RATED')
                  ? 0.0
                  : item.gstPercentage;
          final category = (effectiveRate - 5.0).abs() < 0.01
              ? 'SOLAR_PANEL'
              : ((effectiveRate - 18.0).abs() < 0.01 ? 'BOS' : 'OTHER');
          result.add(
            VendorMaterialTransaction(
              id: 'mo_item_${o.id}_${item.id.isNotEmpty ? item.id : idx}',
              assignmentId: aId,
              vendorId: o.vendorId,
              customerId: o.customerId ?? '',
              transactionType: 'ISSUE',
              transactionDate: o.outwardDate,
              itemName: item.materialName,
              itemCategory: category,
              gstRate: effectiveRate,
              quantity: item.quantity,
              unit: item.unit,
              unitRate: item.unitRate,
              taxableAmount: item.baseAmount > 0 ? item.baseAmount : calc.baseAmount,
              gstAmount: (effTaxCat == 'EXEMPT' || effTaxCat == 'NIL_RATED')
                  ? 0.0
                  : (item.gstAmount > 0 ? item.gstAmount : calc.gstAmount),
              totalAmount: item.totalPrice > 0 ? item.totalPrice : calc.finalAmount,
              challanNumber: o.outwardNumber,
              remarks: o.remarks,
              supplierName: 'Material Outward (${o.outwardNumber})',
              isItcEligible: true,
              createdAt: o.createdAt,
              createdBy: o.createdBy,
            ),
          );
        }
      } else if (o.totalValue > 0) {
        final taxable = o.subtotal > 0 ? o.subtotal : o.totalValue;
        final inferredRate = inferGstRateFromHeader(taxable: taxable, gstAmount: o.totalGst);
        final headerCat = (inferredRate - 5.0).abs() < 0.01
            ? 'SOLAR_PANEL'
            : ((inferredRate - 18.0).abs() < 0.01 ? 'BOS' : 'OTHER');
        result.add(
          VendorMaterialTransaction(
            id: 'mo_item_${o.id}',
            assignmentId: aId,
            vendorId: o.vendorId,
            customerId: o.customerId ?? '',
            transactionType: 'ISSUE',
            transactionDate: o.outwardDate,
            itemName: 'Material Outward (${o.totalItems > 0 ? o.totalItems : 1} items)',
            itemCategory: headerCat,
            gstRate: inferredRate,
            quantity: o.totalQuantity > 0 ? o.totalQuantity : 1.0,
            unit: 'LOT',
            unitRate: taxable,
            taxableAmount: taxable,
            gstAmount: o.totalGst,
            totalAmount: o.totalValue,
            challanNumber: o.outwardNumber,
            remarks: o.remarks,
            supplierName: 'Material Outward (${o.outwardNumber})',
            isItcEligible: true,
            createdAt: o.createdAt,
            createdBy: o.createdBy,
          ),
        );
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 3. PASSBOOK POLARITY & CENTRAL DEDUPLICATION
  // ---------------------------------------------------------------------------

  /// Ensures any ledger entry (including legacy pre-000051 inverted rows)
  /// resolves cleanly under Standard Party Passbook Credit/Debit rules.
  static SubVendorAccountLedgerEntry normalizeLedgerEntryPolarity(
    SubVendorAccountLedgerEntry entry,
  ) {
    if (entry.id.startsWith('cp_') ||
        entry.id.startsWith('cpt_') ||
        entry.id.startsWith('a_coll_') ||
        entry.id.startsWith('vmt_') ||
        entry.id.startsWith('mo_') ||
        entry.id.startsWith('vp_')) {
      return entry;
    }

    final tType = entry.transactionType.toUpperCase();
    final absAmount = entry.creditAmount > 0.001
        ? entry.creditAmount
        : entry.debitAmount;

    if (tType == 'MATERIAL_PAYMENT' || tType == 'ADVANCE_REFUND') {
      if (entry.creditAmount > 0.001 && entry.debitAmount <= 0.001) return entry;
      return entry.copyWith(creditAmount: absAmount, debitAmount: 0.0);
    }

    if (tType == 'MATERIAL_OUTWARD' || tType == 'ADVANCE_GIVEN') {
      if (entry.debitAmount > 0.001 && entry.creditAmount <= 0.001) return entry;
      return entry.copyWith(creditAmount: 0.0, debitAmount: absAmount);
    }

    return entry;
  }

  /// Filters non-duplicated, active direct ledger entries for a vendor
  /// (excluding rows already mirrored from raw operational tables or [knownRawIds]).
  static List<SubVendorAccountLedgerEntry> filterDirectLedgerEntries({
    String? vendorIdFilter,
    List<SubVendorAccountLedgerEntry> accountLedgerEntries = const [],
    Set<String> knownRawIds = const {},
    Set<String> outwardVendorKeys = const {},
  }) {
    final Set<String> seenDirectIds = {};
    final List<SubVendorAccountLedgerEntry> directEntries = [];

    for (final raw in accountLedgerEntries) {
      final le = normalizeLedgerEntryPolarity(raw);
      if (!le.isActive) continue;
      if (vendorIdFilter != null && le.vendorId != vendorIdFilter) continue;
      if (le.id.isNotEmpty && !seenDirectIds.add(le.id)) continue;

      if (le.id.startsWith('mo_') ||
          le.id.startsWith('vmt_') ||
          le.id.startsWith('cp_') ||
          le.id.startsWith('cpt_') ||
          le.id.startsWith('a_coll_') ||
          le.id.startsWith('vp_')) {
        continue;
      }

      if (le.referenceId != null && knownRawIds.contains(le.referenceId)) {
        continue;
      }

      final tType = le.transactionType.toUpperCase();
      final outKey = '${le.vendorId}::${le.referenceNumber.trim().toUpperCase()}';
      if (tType == 'MATERIAL_OUTWARD' &&
          le.referenceNumber.trim().isNotEmpty &&
          outwardVendorKeys.contains(outKey)) {
        continue;
      }

      directEntries.add(le);
    }

    return directEntries;
  }

  /// Extracts non-duplicated Outwards & Direct Ledger figures for a vendor
  /// (consistent across Dashboard, Summaries, Settlement, and Mobile).
  static SubVendorCentralLedgerExtras extractCentralExtras({
    String? vendorIdFilter,
    List<SubVendorMaterialOutward> materialOutwards = const [],
    List<SubVendorAccountLedgerEntry> accountLedgerEntries = const [],
    Set<String> knownRawIds = const {},
  }) {
    int outwardCostP = 0;
    int outwardSubP = 0;
    int outwardGstP = 0;
    int manualOutwardP = 0;
    int directPaymentsP = 0;
    int directAdvancesP = 0;
    int directRefundsP = 0;

    final Set<String> outwardIds = {};
    final Set<String> outwardVendorKeys = {};

    for (final o in materialOutwards) {
      if (vendorIdFilter != null && o.vendorId != vendorIdFilter) continue;
      if (!o.isActive) continue;
      if (o.id.isNotEmpty) outwardIds.add(o.id);
      final outNo = o.outwardNumber.trim().toUpperCase();
      if (outNo.isNotEmpty) outwardVendorKeys.add('${o.vendorId}::$outNo');

      // Site-allocated outwards are included in SiteFinancialDetail / siteMaterialCost
      // to avoid double-counting against unallocated warehouse outward totals.
      if (o.isSiteAllocated) continue;

      if (o.items.isNotEmpty) {
        final calc = calculateOutwardTotals(o.items);
        outwardSubP += toPaise(calc.subtotal);
        outwardGstP += toPaise(calc.totalGst);
        outwardCostP += toPaise(calc.grandTotal);
      } else {
        outwardSubP += toPaise(o.subtotal > 0 ? o.subtotal : o.totalValue);
        outwardGstP += toPaise(o.totalGst);
        outwardCostP += toPaise(o.totalValue);
      }
    }

    final directEntries = filterDirectLedgerEntries(
      vendorIdFilter: vendorIdFilter,
      accountLedgerEntries: accountLedgerEntries,
      knownRawIds: {...knownRawIds, ...outwardIds},
      outwardVendorKeys: outwardVendorKeys,
    );

    for (final le in directEntries) {
      final tType = le.transactionType.toUpperCase();
      if (tType == 'MATERIAL_PAYMENT') {
        directPaymentsP += toPaise(le.creditAmount);
      } else if (tType == 'ADVANCE_GIVEN') {
        directAdvancesP += toPaise(le.debitAmount);
      } else if (tType == 'ADVANCE_REFUND') {
        directRefundsP += toPaise(le.creditAmount);
      } else if (tType == 'MATERIAL_OUTWARD') {
        manualOutwardP += toPaise(le.debitAmount);
      }
    }

    return SubVendorCentralLedgerExtras(
      activeOutwardCost: fromPaise(outwardCostP),
      activeOutwardSubtotal: fromPaise(outwardSubP),
      activeOutwardGst: fromPaise(outwardGstP),
      manualLedgerOutwardCost: fromPaise(manualOutwardP),
      directVendorPayments: fromPaise(directPaymentsP),
      directAdvancesGiven: fromPaise(directAdvancesP),
      directAdvanceRefunds: fromPaise(directRefundsP),
    );
  }

  /// Filters ledger entries strictly to pure Sub-Vendor Portal Material + Advance
  /// accounts (excluding CRM customer collection / loan mirror prefixes cp_, cpt_, a_coll_,
  /// legacy mirrored payout prefix vp_, and site material tracking mirror prefix vmt_).
  static List<SubVendorAccountLedgerEntry> filterPureVendorPortalEntries(
    List<SubVendorAccountLedgerEntry> allEntries, {
    String? vendorId,
    bool includeCancelled = true,
  }) {
    final deduped = deduplicateById(allEntries, (e) => e.id);
    return deduped
        .map(normalizeLedgerEntryPolarity)
        .where((e) {
          if (vendorId != null && vendorId != 'All' && e.vendorId != vendorId) return false;
          if (!includeCancelled && !e.isActive) return false;
          if (e.id.startsWith('cp_') ||
              e.id.startsWith('cpt_') ||
              e.id.startsWith('a_coll_') ||
              e.id.startsWith('vp_') ||
              e.id.startsWith('vmt_')) {
            return false;
          }
          return true;
        })
        .toList();
  }

  /// Compute Passbook opening/period/closing & separated Material vs Advance
  /// balances for any ledger entry list (supports arbitrary date boundaries without
  /// losing prior-period Material Receivable or Advance opening balances).
  static SubVendorSeparatedBalances calculatePassbookBalances(
    List<SubVendorAccountLedgerEntry> allEntries, {
    String? vendorId,
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final active = deduplicateById(allEntries, (e) => e.id)
        .map(normalizeLedgerEntryPolarity)
        .where((e) => e.isActive && (vendorId == null || vendorId == 'All' || e.vendorId == vendorId))
        .toList()
      ..sort((a, b) {
        final dCmp = normalizeDate(a.transactionDate).compareTo(normalizeDate(b.transactionDate));
        if (dCmp != 0) return dCmp;
        final cA = a.createdAt;
        final cB = b.createdAt;
        if (cA != null && cB != null) {
          final cCmp = cA.compareTo(cB);
          if (cCmp != 0) return cCmp;
        }
        return a.id.compareTo(b.id);
      });

    int openP = 0;
    int openMatP = 0;
    int openAdvP = 0;
    int openPureAdvP = 0;
    int periodCrP = 0;
    int periodDrP = 0;
    int matOutP = 0;
    int matPayP = 0;
    int advGivenP = 0;
    int advRefundP = 0;
    int custCollCrP = 0;
    int siteMatNetDrP = 0;
    int payoutsDrP = 0;
    int pureAdvGivenP = 0;

    final DateTime? normFrom = fromDate != null ? normalizeDate(fromDate) : null;
    final DateTime? normTo = toDate != null ? normalizeDate(toDate) : null;

    for (final e in active) {
      final d = normalizeDate(e.transactionDate);
      final crP = toPaise(e.creditAmount);
      final drP = toPaise(e.debitAmount);
      final tType = e.transactionType.toUpperCase();
      final bool isCustMirror = e.id.startsWith('cp_') || e.id.startsWith('cpt_') || e.id.startsWith('a_coll_');
      final bool isSiteMatMirror = e.id.startsWith('vmt_');
      final bool isPayoutMirror = e.id.startsWith('vp_');

      if (normFrom != null && d.isBefore(normFrom)) {
        openP += (crP - drP);
        switch (tType) {
          case 'MATERIAL_OUTWARD':
            openMatP += drP;
            break;
          case 'MATERIAL_PAYMENT':
            openMatP -= crP;
            break;
          case 'ADVANCE_GIVEN':
            openAdvP += drP;
            if (!isPayoutMirror) openPureAdvP += drP;
            break;
          case 'ADVANCE_REFUND':
            openAdvP -= crP;
            openPureAdvP -= crP;
            break;
        }
        continue;
      }
      if (normTo != null && d.isAfter(normTo)) {
        continue;
      }

      periodCrP += crP;
      periodDrP += drP;

      if (isCustMirror) {
        custCollCrP += crP;
      } else if (isSiteMatMirror) {
        siteMatNetDrP += (drP - crP);
      } else if (isPayoutMirror) {
        payoutsDrP += drP;
      }

      switch (tType) {
        case 'MATERIAL_OUTWARD':
          matOutP += drP;
          break;
        case 'MATERIAL_PAYMENT':
          matPayP += crP;
          break;
        case 'ADVANCE_GIVEN':
          advGivenP += drP;
          if (!isPayoutMirror) pureAdvGivenP += drP;
          break;
        case 'ADVANCE_REFUND':
          advRefundP += crP;
          break;
      }
    }

    final closingMatP = openMatP + matOutP - matPayP;
    final closingAdvP = openAdvP + advGivenP - advRefundP;
    final closingPureAdvP = openPureAdvP + pureAdvGivenP - advRefundP;

    return SubVendorSeparatedBalances(
      openingBalance: fromPaise(openP),
      totalCredit: fromPaise(periodCrP),
      totalDebit: fromPaise(periodDrP),
      netBalance: fromPaise(openP + periodCrP - periodDrP),
      openingMaterialReceivable: fromPaise(openMatP),
      totalMaterialOutward: fromPaise(matOutP),
      totalMaterialPaymentsReceived: fromPaise(matPayP),
      materialReceivableBalance: fromPaise(closingMatP),
      openingAdvanceBalance: fromPaise(openAdvP),
      totalAdvanceGiven: fromPaise(advGivenP),
      totalAdvanceRefundReceived: fromPaise(advRefundP),
      advanceBalance: fromPaise(closingAdvP),
      customerCollectionsCredit: fromPaise(custCollCrP),
      siteMaterialNetDebit: fromPaise(siteMatNetDrP),
      payoutsDisbursedDebit: fromPaise(payoutsDrP),
      pureAdvanceGiven: fromPaise(pureAdvGivenP),
      pureAdvanceRefundReceived: fromPaise(advRefundP),
      pureAdvanceBalance: fromPaise(closingPureAdvP),
    );
  }

  /// Calculates a complete Monthly Statement for a Sub-Vendor covering Opening
  /// Material & Advance balances, Material Outwards + GST breakdown (CGST/SGST/IGST),
  /// Payments, Advances/Refunds, and Closing balances.
  static SubVendorMonthlyStatement calculateMonthlyStatement({
    required int year,
    required int month,
    String? vendorId,
    required List<SubVendorMaterialOutward> outwards,
    required List<SubVendorAccountLedgerEntry> ledgerEntries,
  }) {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0);

    final filteredLedger = filterPureVendorPortalEntries(
      ledgerEntries,
      vendorId: vendorId,
      includeCancelled: true,
    );

    // Ensure every active outward passed into Monthly Statement participates in
    // Opening/Period/Closing Material Receivable even if not yet mirrored in ledgerEntries.
    final Set<String> mirroredOutIds = {
      for (final e in filteredLedger)
        if (e.referenceId != null && e.referenceId!.isNotEmpty) e.referenceId!,
    };
    final Set<String> mirroredOutNos = {
      for (final e in filteredLedger)
        if (e.transactionType.toUpperCase() == 'MATERIAL_OUTWARD' && e.referenceNumber.trim().isNotEmpty)
          e.referenceNumber.trim().toUpperCase(),
    };
    final List<SubVendorAccountLedgerEntry> effectiveLedger = List.from(filteredLedger);
    for (final o in deduplicateById(outwards, (e) => e.id)) {
      if (vendorId != null && vendorId != 'All' && o.vendorId != vendorId) continue;
      if (!o.isActive) continue;
      final outNo = o.outwardNumber.trim().toUpperCase();
      if (mirroredOutIds.contains(o.id) || (outNo.isNotEmpty && mirroredOutNos.contains(outNo))) {
        continue;
      }
      if (o.totalValue <= 0) continue;
      effectiveLedger.add(SubVendorAccountLedgerEntry(
        id: 'mo_${o.id}',
        vendorId: o.vendorId,
        vendorName: o.vendorName,
        transactionDate: o.outwardDate,
        transactionType: 'MATERIAL_OUTWARD',
        category: 'MATERIAL',
        debitAmount: o.totalValue,
        referenceNumber: o.outwardNumber,
        referenceId: o.id,
        paymentMode: 'Inventory',
        particulars: 'Material Outward Dispatch (${o.totalItems} items)',
        status: o.status,
      ));
      mirroredOutIds.add(o.id);
    }

    final balances = calculatePassbookBalances(
      effectiveLedger,
      vendorId: vendorId,
      fromDate: start,
      toDate: end,
    );

    final monthOutwards = outwards.where((o) {
      if (vendorId != null && vendorId != 'All' && o.vendorId != vendorId) return false;
      if (!o.isActive) return false;
      return isWithinDateRange(o.outwardDate, fromDate: start, toDate: end);
    }).toList()
      ..sort((a, b) => a.outwardDate.compareTo(b.outwardDate));

    int subP = 0, cgstP = 0, sgstP = 0, igstP = 0, gstP = 0, totP = 0;
    final Map<double, int> gstBuckets = {};

    for (final o in monthOutwards) {
      if (o.items.isNotEmpty) {
        final calc = calculateOutwardTotals(o.items);
        subP += toPaise(calc.subtotal);
        cgstP += toPaise(calc.totalCgst);
        sgstP += toPaise(calc.totalSgst);
        igstP += toPaise(calc.totalIgst);
        gstP += toPaise(calc.totalGst);
        totP += toPaise(calc.grandTotal);
        for (final e in calc.gstByRate.entries) {
          gstBuckets[e.key] = (gstBuckets[e.key] ?? 0) + toPaise(e.value);
        }
      } else {
        final s = toPaise(o.subtotal > 0 ? o.subtotal : o.totalValue);
        final g = toPaise(o.totalGst);
        final c = toPaise(o.totalCgst);
        final sg = toPaise(o.totalSgst);
        final ig = toPaise(o.totalIgst);
        subP += s;
        cgstP += c;
        sgstP += sg;
        igstP += ig;
        gstP += g;
        totP += toPaise(o.totalValue);
      }
    }

    final monthLedger = filteredLedger.where((e) {
      return isWithinDateRange(e.transactionDate, fromDate: start, toDate: end);
    }).toList()
      ..sort((a, b) {
        final dCmp = normalizeDate(a.transactionDate).compareTo(normalizeDate(b.transactionDate));
        if (dCmp != 0) return dCmp;
        return a.id.compareTo(b.id);
      });

    return SubVendorMonthlyStatement(
      year: year,
      month: month,
      monthLabel: DateFormat('MMMM yyyy').format(start),
      openingMaterialReceivable: balances.openingMaterialReceivable,
      openingAdvanceBalance: balances.openingAdvanceBalance,
      openingNetBalance: balances.openingBalance,
      outwardCount: monthOutwards.length,
      totalTaxableAmount: fromPaise(subP),
      totalCgst: fromPaise(cgstP),
      totalSgst: fromPaise(sgstP),
      totalIgst: fromPaise(igstP),
      totalGst: fromPaise(gstP),
      totalMaterialValue: fromPaise(totP),
      totalMaterialPaymentReceived: balances.totalMaterialPaymentsReceived,
      totalAdvanceGiven: balances.totalAdvanceGiven,
      totalAdvanceRefundReceived: balances.totalAdvanceRefundReceived,
      closingMaterialReceivable: balances.closingMaterialReceivable,
      closingAdvanceBalance: balances.closingAdvanceBalance,
      closingNetBalance: balances.netBalance,
      gstByRate: {for (final e in gstBuckets.entries) e.key: fromPaise(e.value)},
      outwards: monthOutwards,
      ledgerEntries: monthLedger,
    );
  }

  /// Groups active Material Outwards by Day, Month, or Indian Financial Year
  /// with exact ₹ Subtotal, GST, and Grand Total reconciliation.
  static List<PeriodReconciliationSummary> buildOutwardPeriodSummary(
    List<SubVendorMaterialOutward> outwards, {
    required String grouping, // 'DAILY', 'MONTHLY', 'FINANCIAL_YEAR'
  }) {
    final Map<String, _PeriodAcc> buckets = {};

    for (final o in outwards) {
      if (!o.isActive) continue;
      final d = normalizeDate(o.outwardDate);
      String key;
      String label;
      switch (grouping.toUpperCase()) {
        case 'DAILY':
          key = dayKey(d);
          label = DateFormat('dd-MM-yyyy').format(d);
          break;
        case 'FINANCIAL_YEAR':
          key = financialYearKey(d);
          label = key;
          break;
        case 'MONTHLY':
        default:
          key = monthKey(d);
          label = monthLabel(d);
          break;
      }

      final acc = buckets.putIfAbsent(key, () => _PeriodAcc(key, label));
      acc.count++;
      if (o.items.isNotEmpty) {
        final calc = calculateOutwardTotals(o.items);
        acc.qtyP += toPaise(calc.totalQuantity);
        acc.subP += toPaise(calc.subtotal);
        acc.gstP += toPaise(calc.totalGst);
        acc.totP += toPaise(calc.grandTotal);
      } else {
        acc.qtyP += toPaise(o.totalQuantity);
        acc.subP += toPaise(o.subtotal > 0 ? o.subtotal : o.totalValue);
        acc.gstP += toPaise(o.totalGst);
        acc.totP += toPaise(o.totalValue);
      }
    }

    final list = buckets.values
        .map((a) => PeriodReconciliationSummary(
              periodKey: a.key,
              periodLabel: a.label,
              entryCount: a.count,
              totalQuantity: fromPaise(a.qtyP),
              subtotal: fromPaise(a.subP),
              totalGst: fromPaise(a.gstP),
              grandTotal: fromPaise(a.totP),
            ))
        .toList()
      ..sort((a, b) => b.periodKey.compareTo(a.periodKey));

    return list;
  }

  /// Returns true if an assigned site has at least one active direct site
  /// material issue OR active site-linked material outward dispatch.
  static bool hasSiteMaterialIssued(
    VendorSiteAssignment assignment, {
    List<VendorMaterialTransaction> materials = const [],
    List<SubVendorMaterialOutward> outwards = const [],
  }) {
    final hasDirectIssue = materials.any(
      (m) =>
          m.isActive &&
          m.isIssue &&
          m.quantity > 0 &&
          (m.assignmentId == assignment.id ||
              (m.vendorId == assignment.vendorId &&
                  m.customerId == assignment.customerId)),
    );
    if (hasDirectIssue) return true;

    final cNo = (assignment.consumerNo ?? '').trim().toLowerCase();
    return outwards.any((o) {
      if (!o.isActive) return false;
      if (o.assignmentId == assignment.id) return true;
      if (o.vendorId == assignment.vendorId &&
          o.customerId != null &&
          o.customerId == assignment.customerId) {
        return true;
      }
      if (o.vendorId == assignment.vendorId &&
          cNo.length >= 4 &&
          (o.remarks ?? '').toLowerCase().contains(cNo)) {
        return true;
      }
      return false;
    });
  }

  /// Classifies any Sub-Vendor material line item (from Individual site issues,
  /// Bulk Material Outwards, or Material Returns) into one of the 6 dashboard categories.
  static SubVendorMaterialBucket classifyMaterialBucket({
    String? rawCategory,
    required String itemName,
    String? itemCode,
  }) {
    final cat = (rawCategory ?? '').trim().toUpperCase();
    final name = itemName.trim().toLowerCase();
    final code = (itemCode ?? '').trim().toLowerCase();
    final text = '$name $code'.trim();

    if (cat == 'INVERTER' || cat == 'INVERTERS' || code.startsWith('mat-inv')) {
      return SubVendorMaterialBucket.inverters;
    }
    if (cat == 'STRUCTURE' ||
        cat == 'GI_STRUCTURE' ||
        cat == 'GI_PIPE' ||
        code.startsWith('mat-gi')) {
      return SubVendorMaterialBucket.giStructure;
    }
    if (cat == 'ACDB_DCDB' || cat == 'ACDB' || cat == 'DCDB') {
      return SubVendorMaterialBucket.acdbDcdb;
    }
    if (cat == 'CABLE' || cat == 'CABLES') {
      return SubVendorMaterialBucket.cables;
    }

    // 1. Inverters (including common field typos like "inveter" / "invertr")
    if (text.contains('inverter') ||
        text.contains('inveter') ||
        text.contains('invertr') ||
        text.contains('invtr') ||
        text.contains('on-grid') ||
        text.contains('ongrid') ||
        text.contains('hybrid inv') ||
        text.contains('mppt') ||
        text.contains('ksolare') ||
        text.contains('deye') ||
        text.contains('growatt') ||
        text.contains('goodwe') ||
        text.contains('sungrow') ||
        text.contains('solis')) {
      return SubVendorMaterialBucket.inverters;
    }

    // 2. ACDB / DCDB Boxes
    if (text.contains('acdb') ||
        text.contains('dcdb') ||
        text.contains('acdc') ||
        text.contains('ac/dc') ||
        text.contains('ac-dc') ||
        text.contains('distribution box') ||
        text.contains('combiner box') ||
        text.contains('ajb')) {
      return SubVendorMaterialBucket.acdbDcdb;
    }

    // 3. Cables (exclude "cable tray" / "cable trey" hardware)
    final isCableTray = text.contains('cable tray') || text.contains('cable trey');
    if (!isCableTray &&
        (text.contains('cable') ||
            text.contains('wire') ||
            text.contains('sq.mm') ||
            text.contains('sqmm') ||
            text.contains('core cu') ||
            text.contains('core al') ||
            text.contains('armoured'))) {
      return SubVendorMaterialBucket.cables;
    }

    // 4. GI Structure (GI pipes, GP pipes, mounting structure)
    if (text.contains('structure') ||
        text.contains('mounting') ||
        text.contains('galvanized') ||
        text.contains('rafter') ||
        text.contains('purlin') ||
        text.contains('gp pipe') ||
        text.contains('gi pipe') ||
        text.contains('apollo') ||
        text.contains('appolo') ||
        text.contains('gi ') ||
        text.startsWith('gi-') ||
        text.contains(' gi')) {
      return SubVendorMaterialBucket.giStructure;
    }

    // 5. Solar Panels (explicit category/code, panel/module keywords, or panel wattage/brand)
    if (cat == 'SOLAR_PANEL' ||
        cat == 'PANEL' ||
        cat == 'PANELS' ||
        code.startsWith('mat-pan') ||
        text.contains('panel') ||
        text.contains('pv module') ||
        text.contains('solar module') ||
        text.contains('topcon') ||
        text.contains('mono perc') ||
        text.contains('monoperc') ||
        text.contains('bifacial') ||
        text.contains('photovoltaic') ||
        text.contains('waree') ||
        text.contains('waaree') ||
        text.contains('vikram solar') ||
        text.contains('adani solar') ||
        text.contains('goldi solar') ||
        RegExp(r'\b[3-9]\d{2}\s*w[p]?\b').hasMatch(text)) {
      return SubVendorMaterialBucket.solarPanels;
    }

    return SubVendorMaterialBucket.otherMaterials;
  }

  /// Returns `true` when an issued/returned item represents a complete Solar /
  /// Tata System Kit that physically includes **6 Solar Panels + 1 Inverter**
  /// per kit unit (excluding non-generation hardware such as Earthing/LA kits).
  static bool isSolarSystemKit({
    String? rawCategory,
    required String itemName,
    String? itemCode,
  }) {
    final name = itemName.trim().toLowerCase();
    final code = (itemCode ?? '').trim().toLowerCase();
    final cat = (rawCategory ?? '').trim().toUpperCase();
    final text = '$name $code'.trim();

    if (!RegExp(r'\bkit\b').hasMatch(text)) {
      return false;
    }

    // Never expand earthing, lightning-arrester, tool, cable, or structure kits.
    if (text.contains('earthing') ||
        text.contains('earthig') ||
        text.contains('la-kit') ||
        text.contains('la kit') ||
        text.contains('lightning') ||
        text.contains('tool') ||
        text.contains('cable') ||
        text.contains('structure')) {
      return false;
    }

    return text.contains('tata') ||
        text.contains('solar') ||
        RegExp(r'\b\d+(\.\d+)?\s*kw\b').hasMatch(text) ||
        cat == 'SOLAR_PANEL' ||
        cat == 'SOLAR_KIT';
  }

  /// Computes cumulative issued material quantities for a Sub-Vendor from the
  /// beginning until today (inclusive of [asOfDate]), combining:
  /// - Individual Material Outward (`vendor_material_transactions` active issues)
  /// - Bulk Material Outward (`sub_vendor_material_outwards` + items)
  /// while:
  /// - Avoiding duplicate counting (ID deduplication + skipping linked `outwardId` rows)
  /// - Excluding cancelled entries & non-issue `RECEIPT_ACK` tracking rows
  /// - Subtracting confirmed physical returns (`RETURN` / `PHYSICAL_RETURN`)
  /// - Enforcing strict vendor isolation when [vendorId] is provided.
  static SubVendorCumulativeMaterialCounts computeCumulativeMaterialQuantities({
    Iterable<VendorMaterialTransaction> siteMaterials = const [],
    Iterable<SubVendorMaterialOutward> materialOutwards = const [],
    Map<String, String> materialCategoryById = const {},
    String? vendorId,
    DateTime? asOfDate,
  }) {
    final now = asOfDate ?? DateTime.now();
    final cutoffDay = normalizeDate(now);
    final bool scopeVendor =
        vendorId != null && vendorId.trim().isNotEmpty && vendorId != 'All';

    final dedupOutwards = deduplicateById(materialOutwards, (o) => o.id);
    final dedupSiteMaterials = deduplicateById(siteMaterials, (m) => m.id);

    final Set<String> knownOutwardIds = {};
    final Set<String> cancelledOutwardIds = {};
    for (final o in dedupOutwards) {
      if (scopeVendor && o.vendorId != vendorId) continue;
      if (o.id.isNotEmpty) {
        knownOutwardIds.add(o.id);
        if (!o.isActive) {
          cancelledOutwardIds.add(o.id);
        }
      }
    }

    final Map<SubVendorMaterialBucket, int> issuedP = {
      for (final b in SubVendorMaterialBucket.values) b: 0,
    };
    final Map<SubVendorMaterialBucket, int> returnedP = {
      for (final b in SubVendorMaterialBucket.values) b: 0,
    };

    int bulkOutwardCount = 0;
    int individualIssueCount = 0;
    int returnCount = 0;

    void addQty(
      Map<SubVendorMaterialBucket, int> target, {
      required int qtyP,
      String? rawCategory,
      required String itemName,
      String? itemCode,
    }) {
      if (isSolarSystemKit(
        rawCategory: rawCategory,
        itemName: itemName,
        itemCode: itemCode,
      )) {
        target[SubVendorMaterialBucket.solarPanels] =
            (target[SubVendorMaterialBucket.solarPanels] ?? 0) + (qtyP * 6);
        target[SubVendorMaterialBucket.inverters] =
            (target[SubVendorMaterialBucket.inverters] ?? 0) + qtyP;
        return;
      }

      final bucket = classifyMaterialBucket(
        rawCategory: rawCategory,
        itemName: itemName,
        itemCode: itemCode,
      );
      target[bucket] = (target[bucket] ?? 0) + qtyP;
    }

    // 1. Bulk / Warehouse Material Outwards (Active, <= cutoffDay)
    for (final o in dedupOutwards) {
      if (scopeVendor && o.vendorId != vendorId) continue;
      if (!o.isActive) continue;
      if (normalizeDate(o.outwardDate).isAfter(cutoffDay)) continue;

      bulkOutwardCount++;
      if (o.items.isNotEmpty) {
        final dedupItems = deduplicateById(o.items, (i) => i.id);
        for (final item in dedupItems) {
          final qtyP = toPaise(item.quantity);
          if (qtyP <= 0) continue;
          final rawCat = item.materialId != null
              ? materialCategoryById[item.materialId!]
              : null;
          addQty(
            issuedP,
            qtyP: qtyP,
            rawCategory: rawCat,
            itemName: item.materialName,
            itemCode: item.itemCode,
          );
        }
      } else if (o.totalQuantity > 0) {
        issuedP[SubVendorMaterialBucket.otherMaterials] =
            (issuedP[SubVendorMaterialBucket.otherMaterials] ?? 0) +
                toPaise(o.totalQuantity);
      }
    }

    // 2. Individual Material Issues & Confirmed Returns (`vendor_material_transactions`)
    for (final m in dedupSiteMaterials) {
      if (scopeVendor && m.vendorId != vendorId) continue;
      if (!m.isActive || m.isReceiptAck) continue;
      if (normalizeDate(m.transactionDate).isAfter(cutoffDay)) continue;

      final linkedOutwardId = m.outwardId?.trim() ?? '';
      if (linkedOutwardId.isNotEmpty && cancelledOutwardIds.contains(linkedOutwardId)) {
        // Parent dispatch was cancelled -> do not count linked issue or return.
        continue;
      }

      final qtyP = toPaise(m.quantity);
      if (qtyP <= 0) continue;

      if (m.isReturn) {
        returnCount++;
        addQty(
          returnedP,
          qtyP: qtyP,
          rawCategory: m.itemCategory,
          itemName: m.itemName,
        );
      } else if (m.isIssue) {
        if (linkedOutwardId.isNotEmpty && knownOutwardIds.contains(linkedOutwardId)) {
          // Already accounted for via sub_vendor_material_outwards items (avoid double-count).
          continue;
        }
        individualIssueCount++;
        addQty(
          issuedP,
          qtyP: qtyP,
          rawCategory: m.itemCategory,
          itemName: m.itemName,
        );
      }
    }

    int netFor(SubVendorMaterialBucket b) =>
        math.max(0, (issuedP[b] ?? 0) - (returnedP[b] ?? 0));

    final int grossTotalP = issuedP.values.fold(0, (a, b) => a + b);
    final int returnedTotalP = returnedP.values.fold(0, (a, b) => a + b);

    return SubVendorCumulativeMaterialCounts(
      solarPanels: fromPaise(netFor(SubVendorMaterialBucket.solarPanels)),
      inverters: fromPaise(netFor(SubVendorMaterialBucket.inverters)),
      acdbDcdb: fromPaise(netFor(SubVendorMaterialBucket.acdbDcdb)),
      cables: fromPaise(netFor(SubVendorMaterialBucket.cables)),
      giStructure: fromPaise(netFor(SubVendorMaterialBucket.giStructure)),
      otherMaterials: fromPaise(netFor(SubVendorMaterialBucket.otherMaterials)),
      individualIssueCount: individualIssueCount,
      bulkOutwardCount: bulkOutwardCount,
      returnCount: returnCount,
      grossIssuedTotal: fromPaise(grossTotalP),
      returnedTotal: fromPaise(returnedTotalP),
    );
  }
}

class _PeriodAcc {
  final String key;
  final String label;
  int count = 0;
  int qtyP = 0;
  int subP = 0;
  int gstP = 0;
  int totP = 0;

  _PeriodAcc(this.key, this.label);
}

/// Canonical quotation & site financial breakdown used to keep Sub-Vendor assignments,
/// Customer Master (`consumer_records`), Customer Quotations (`customer_quotations`),
/// Bank Loan Quotations (`customer_documents`), and unapproved Settlements in sync.
class SubVendorQuotationSyncResult {
  final double quotationTotalAmount;
  final double taxableAmount;
  final double gstAmount;
  final SolarQuotationGstBreakdown gstBreakdown;
  final String normalizedPaymentType;
  final bool isBankLoan;
  final double expectedLoanAmount;
  final double remaining10Percent;
  final double? siteCapacityKw;
  final double? ratePerKw;
  final double? vendorCharges;
  final String? refQuotationNo;
  final DateTime? quotationDate;
  final String? loanBankName;
  final String? loanApplicationId;
  final double? loanAppliedAmount;
  final double? loanSanctionedAmount;
  final double loanShortfall;
  final double customerPaidAmount;
  final double customerOutstanding;
  final String customerPaymentStatus;

  const SubVendorQuotationSyncResult({
    required this.quotationTotalAmount,
    required this.taxableAmount,
    required this.gstAmount,
    required this.gstBreakdown,
    required this.normalizedPaymentType,
    required this.isBankLoan,
    required this.expectedLoanAmount,
    required this.remaining10Percent,
    this.siteCapacityKw,
    this.ratePerKw,
    this.vendorCharges,
    this.refQuotationNo,
    this.quotationDate,
    this.loanBankName,
    this.loanApplicationId,
    this.loanAppliedAmount,
    this.loanSanctionedAmount,
    required this.loanShortfall,
    required this.customerPaidAmount,
    required this.customerOutstanding,
    required this.customerPaymentStatus,
  });

  Map<String, dynamic> toAssignmentUpdateMap({DateTime? timestamp}) {
    final nowIso = (timestamp ?? DateTime.now()).toIso8601String();
    final map = <String, dynamic>{
      'quotation_total_amount': quotationTotalAmount,
      'total_customer_site_amount': quotationTotalAmount,
      'quotation_taxable_amount': taxableAmount,
      'quotation_gst_amount': gstAmount,
      'payment_type': normalizedPaymentType,
      'expected_loan_amount': expectedLoanAmount,
      'remaining_10_percent': remaining10Percent,
      'loan_shortfall': loanShortfall,
      'customer_outstanding': customerOutstanding,
      'customer_payment_status': customerPaymentStatus,
      'updated_at': nowIso,
    };
    if (refQuotationNo != null && refQuotationNo!.trim().isNotEmpty) {
      map['ref_quotation_no'] = refQuotationNo!.trim();
    }
    if (quotationDate != null) {
      map['quotation_date'] = quotationDate!.toIso8601String().split('T').first;
    }
    if (siteCapacityKw != null && siteCapacityKw! > 0) {
      map['site_capacity_kw'] = siteCapacityKw;
    }
    if (ratePerKw != null && ratePerKw! >= 0) {
      map['rate_per_kw'] = ratePerKw;
    }
    if (vendorCharges != null && vendorCharges! >= 0) {
      map['vendor_charges'] = vendorCharges;
    }
    if (loanBankName != null) {
      map['loan_bank_name'] = loanBankName!.trim().isEmpty ? null : loanBankName!.trim();
    }
    if (loanApplicationId != null) {
      map['loan_application_id'] = loanApplicationId!.trim().isEmpty ? null : loanApplicationId!.trim();
    }
    if (loanAppliedAmount != null) {
      map['loan_applied_amount'] = loanAppliedAmount;
    }
    if (loanSanctionedAmount != null) {
      map['loan_sanctioned_amount'] = loanSanctionedAmount;
    }
    return map;
  }

  Map<String, dynamic> toConsumerRecordUpdateMap({DateTime? timestamp}) {
    final nowIso = (timestamp ?? DateTime.now()).toIso8601String();
    final map = <String, dynamic>{
      'total_amount': quotationTotalAmount,
      'pending_amount': customerOutstanding,
      'payment_status': customerPaymentStatus,
      'loan_required': isBankLoan ? 'Yes' : 'No',
      'updated_at': nowIso,
    };
    if (siteCapacityKw != null && siteCapacityKw! > 0) {
      final capStr = siteCapacityKw == siteCapacityKw!.roundToDouble()
          ? '${siteCapacityKw!.toInt()} kW'
          : '${siteCapacityKw!.toStringAsFixed(2)} kW';
      map['system_capacity'] = capStr;
    }
    if (loanSanctionedAmount != null) {
      map['loan_sanctioned_amount'] = loanSanctionedAmount;
    }
    return map;
  }

  Map<String, dynamic> toCustomerQuotationUpdateMap({DateTime? timestamp}) {
    final map = <String, dynamic>{
      'grand_total': quotationTotalAmount,
      'total_system_cost': taxableAmount,
      'gst_amount': gstAmount,
      'bank_loan_amount': isBankLoan ? expectedLoanAmount : 0.0,
      'customer_contribution': isBankLoan ? remaining10Percent : quotationTotalAmount,
    };
    if (refQuotationNo != null && refQuotationNo!.trim().isNotEmpty) {
      map['quotation_no'] = refQuotationNo!.trim();
    }
    if (siteCapacityKw != null && siteCapacityKw! > 0) {
      final capStr = siteCapacityKw == siteCapacityKw!.roundToDouble()
          ? '${siteCapacityKw!.toInt()} kW'
          : '${siteCapacityKw!.toStringAsFixed(2)} kW';
      map['system_capacity'] = capStr;
    }
    return map;
  }

  Map<String, dynamic> toUnapprovedSettlementUpdateMap({DateTime? timestamp}) {
    final nowIso = (timestamp ?? DateTime.now()).toIso8601String();
    return {
      'total_quotation': quotationTotalAmount,
      'expected_loan_amount': expectedLoanAmount,
      'loan_difference_amount': remaining10Percent,
      'taxable_revenue': taxableAmount,
      'output_gst_liability': gstAmount,
      'goods_taxable_70': SubVendorFinancialEngine.round2(gstBreakdown.taxable70),
      'goods_gst_5': SubVendorFinancialEngine.round2(gstBreakdown.gst5),
      'services_taxable_30': SubVendorFinancialEngine.round2(gstBreakdown.taxable30),
      'services_gst_18': SubVendorFinancialEngine.round2(gstBreakdown.gst18),
      'updated_at': nowIso,
    };
  }
}

/// Deterministic helper computing cross-table quotation sync payloads using the
/// statutory 70:30 Solar GST rule (70% @ 5% GST, 30% @ 18% GST) and 90:10 Bank Loan split.
class SubVendorQuotationSyncHelper {
  static String normalizePaymentType(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.contains('part')) return 'Part Cash + Part Loan';
    if (lower.contains('loan')) return 'Bank Loan Customer';
    return 'Cash Customer';
  }

  /// Parse numeric kW from strings like "3 kW", "3.5kW", "5".
  static double? parseCapacityKw(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw);
    if (match == null) return null;
    final val = double.tryParse(match.group(1)!);
    return (val != null && val > 0) ? SubVendorFinancialEngine.round2(val) : null;
  }

  static SubVendorQuotationSyncResult compute({
    required double quotationTotalAmount,
    required String paymentType,
    double? siteCapacityKw,
    double? ratePerKw,
    double? vendorCharges,
    double customerPaidAmount = 0.0,
    double? customTaxableAmount,
    double? customGstAmount,
    String? refQuotationNo,
    DateTime? quotationDate,
    String? loanBankName,
    String? loanApplicationId,
    double? loanAppliedAmount,
    double? loanSanctionedAmount,
  }) {
    final total = SubVendorFinancialEngine.round2(math.max(0.0, quotationTotalAmount));
    final breakdown = SolarQuotationGstBreakdown.calculate(total);

    double taxable;
    double gst;
    if (customTaxableAmount != null && customTaxableAmount > 0 && customGstAmount != null && customGstAmount >= 0) {
      taxable = SubVendorFinancialEngine.round2(customTaxableAmount);
      gst = SubVendorFinancialEngine.round2(customGstAmount);
    } else {
      taxable = SubVendorFinancialEngine.round2(breakdown.totalTaxableValue);
      gst = SubVendorFinancialEngine.round2(breakdown.totalGstIncluded);
    }

    final normalizedType = normalizePaymentType(paymentType);
    final isBankLoan = normalizedType != 'Cash Customer';
    final expectedLoan = isBankLoan ? SubVendorFinancialEngine.round2(total * 0.90) : 0.0;
    final remaining10 = isBankLoan ? SubVendorFinancialEngine.round2(total - expectedLoan) : 0.0;

    final paid = SubVendorFinancialEngine.round2(math.max(0.0, customerPaidAmount));
    final outstanding = SubVendorFinancialEngine.round2(math.max(0.0, total - paid));

    String paymentStatus;
    if (total > 0 && outstanding <= 0.01) {
      paymentStatus = 'Paid';
    } else if (paid > 0.01) {
      paymentStatus = 'Partial';
    } else {
      paymentStatus = 'Pending';
    }

    final sanctioned = loanSanctionedAmount ?? 0.0;
    final shortfall = isBankLoan
        ? SubVendorFinancialEngine.round2(math.max(0.0, expectedLoan - sanctioned))
        : 0.0;

    double? effectiveRatePerKw = ratePerKw;
    if ((effectiveRatePerKw == null || effectiveRatePerKw <= 0) &&
        siteCapacityKw != null &&
        siteCapacityKw > 0 &&
        total > 0) {
      effectiveRatePerKw = SubVendorFinancialEngine.round2(total / siteCapacityKw);
    }

    return SubVendorQuotationSyncResult(
      quotationTotalAmount: total,
      taxableAmount: taxable,
      gstAmount: gst,
      gstBreakdown: breakdown,
      normalizedPaymentType: normalizedType,
      isBankLoan: isBankLoan,
      expectedLoanAmount: expectedLoan,
      remaining10Percent: remaining10,
      siteCapacityKw: siteCapacityKw != null && siteCapacityKw > 0
          ? SubVendorFinancialEngine.round2(siteCapacityKw)
          : null,
      ratePerKw: effectiveRatePerKw,
      vendorCharges: vendorCharges != null ? SubVendorFinancialEngine.round2(vendorCharges) : null,
      refQuotationNo: refQuotationNo,
      quotationDate: quotationDate,
      loanBankName: loanBankName,
      loanApplicationId: loanApplicationId,
      loanAppliedAmount: loanAppliedAmount != null ? SubVendorFinancialEngine.round2(loanAppliedAmount) : null,
      loanSanctionedAmount:
          loanSanctionedAmount != null ? SubVendorFinancialEngine.round2(loanSanctionedAmount) : null,
      loanShortfall: shortfall,
      customerPaidAmount: paid,
      customerOutstanding: outstanding,
      customerPaymentStatus: paymentStatus,
    );
  }
}

enum SubVendorMaterialBucket {
  solarPanels,
  inverters,
  acdbDcdb,
  cables,
  giStructure,
  otherMaterials,
}

/// Cumulative net material quantities issued to a Sub-Vendor across both
/// Individual Material Outward and Bulk Material Outward, net of confirmed returns.
class SubVendorCumulativeMaterialCounts {
  final double solarPanels;
  final double inverters;
  final double acdbDcdb;
  final double cables;
  final double giStructure;
  final double otherMaterials;
  final int individualIssueCount;
  final int bulkOutwardCount;
  final int returnCount;
  final double grossIssuedTotal;
  final double returnedTotal;

  const SubVendorCumulativeMaterialCounts({
    this.solarPanels = 0.0,
    this.inverters = 0.0,
    this.acdbDcdb = 0.0,
    this.cables = 0.0,
    this.giStructure = 0.0,
    this.otherMaterials = 0.0,
    this.individualIssueCount = 0,
    this.bulkOutwardCount = 0,
    this.returnCount = 0,
    this.grossIssuedTotal = 0.0,
    this.returnedTotal = 0.0,
  });

  double get netIssuedTotal => SubVendorFinancialEngine.round2(
        solarPanels + inverters + acdbDcdb + cables + giStructure + otherMaterials,
      );

  static String formatQty(double qty) {
    final rounded = SubVendorFinancialEngine.round2(qty);
    if ((rounded - rounded.roundToDouble()).abs() < 0.005) {
      return rounded.round().toString();
    }
    return rounded.toStringAsFixed(2);
  }
}
