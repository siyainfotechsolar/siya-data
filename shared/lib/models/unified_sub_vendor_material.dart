import '../services/sub_vendor_financial_engine.dart';
import 'sub_vendor_account_ledger.dart';
import 'sub_vendor_material_outward.dart';
import 'vendor_material_transaction.dart';

/// Unified material transaction item combining:
/// 1. Site-wise Material Issues & Returns (`vendor_material_transactions`)
/// 2. Warehouse Material Outward Dispatches (`sub_vendor_material_outwards` + items)
/// 3. Unlinked manual `MATERIAL_OUTWARD` ledger entries (`sub_vendor_account_ledger`)
class UnifiedSubVendorMaterialEntry {
  final String id;
  final String vendorId;
  final String vendorName;
  final String? assignmentId;
  final String? customerId;
  final String? customerName;
  final DateTime transactionDate;
  final String sourceType; // 'SITE_ISSUE', 'SITE_RETURN', 'MATERIAL_OUTWARD', 'LEDGER_OUTWARD'
  final String itemName;
  final String itemCategory;
  final double quantity;
  final String unit;
  final double unitRate;
  final double gstRate;
  final double taxableAmount;
  final double gstAmount;
  final double totalAmount;
  final String? referenceNo;
  final String? remarks;
  final VendorMaterialTransaction? originalSiteMaterial;
  final SubVendorMaterialOutward? originalOutward;
  final SubVendorAccountLedgerEntry? originalLedgerEntry;

  const UnifiedSubVendorMaterialEntry({
    required this.id,
    required this.vendorId,
    required this.vendorName,
    this.assignmentId,
    this.customerId,
    this.customerName,
    required this.transactionDate,
    required this.sourceType,
    required this.itemName,
    required this.itemCategory,
    required this.quantity,
    required this.unit,
    required this.unitRate,
    required this.gstRate,
    required this.taxableAmount,
    required this.gstAmount,
    required this.totalAmount,
    this.referenceNo,
    this.remarks,
    this.originalSiteMaterial,
    this.originalOutward,
    this.originalLedgerEntry,
  });

  bool get isReturn => sourceType == 'SITE_RETURN';
  bool get isOutward => sourceType == 'MATERIAL_OUTWARD' || sourceType == 'LEDGER_OUTWARD';
  bool get isSiteMaterial => sourceType == 'SITE_ISSUE' || sourceType == 'SITE_RETURN';

  double get signedTaxable => isReturn ? -taxableAmount : taxableAmount;
  double get signedGst => isReturn ? -gstAmount : gstAmount;
  double get signedTotal => isReturn ? -totalAmount : totalAmount;

  String get sourceLabel {
    switch (sourceType) {
      case 'SITE_ISSUE':
        return 'Site Material Issue';
      case 'SITE_RETURN':
        return 'Site Material Return';
      case 'MATERIAL_OUTWARD':
        return 'Material Outward';
      case 'LEDGER_OUTWARD':
        return 'Manual Outward Entry';
      default:
        return sourceType;
    }
  }
}

class UnifiedSubVendorMaterialResult {
  final List<UnifiedSubVendorMaterialEntry> entries;
  final double siteIssueTotal;
  final double siteReturnTotal;
  final double outwardTotal;
  final double material5Total;
  final double material5Gst;
  final double material18Total;
  final double material18Gst;
  final double otherAndZeroGstTotal;
  final double otherAndZeroGstTax;
  final double siteGstTotal;
  final double outwardGstTotal;
  final int siteEntryCount;
  final int outwardDispatchCount;

  const UnifiedSubVendorMaterialResult({
    required this.entries,
    required this.siteIssueTotal,
    required this.siteReturnTotal,
    required this.outwardTotal,
    this.material5Total = 0.0,
    this.material5Gst = 0.0,
    this.material18Total = 0.0,
    this.material18Gst = 0.0,
    this.otherAndZeroGstTotal = 0.0,
    this.otherAndZeroGstTax = 0.0,
    this.siteGstTotal = 0.0,
    this.outwardGstTotal = 0.0,
    required this.siteEntryCount,
    required this.outwardDispatchCount,
  });

  double get netSiteMaterialTotal =>
      double.parse((siteIssueTotal - siteReturnTotal).toStringAsFixed(2));

  double get combinedMaterialTotal =>
      double.parse((netSiteMaterialTotal + outwardTotal).toStringAsFixed(2));

  double get totalInputGst =>
      double.parse((siteGstTotal + outwardGstTotal).toStringAsFixed(2));
}

class UnifiedSubVendorMaterialBuilder {
  static String? _extractSiteFromParticulars(String particulars) {
    final idx = particulars.indexOf(' | Site: ');
    if (idx < 0) return null;
    final after = particulars.substring(idx + 9).trim();
    if (after.isEmpty) return null;
    final nextPipe = after.indexOf(' | ');
    final siteName = (nextPipe >= 0 ? after.substring(0, nextPipe) : after).trim();
    return siteName.isEmpty ? null : siteName;
  }

  static UnifiedSubVendorMaterialResult build({
    List<VendorMaterialTransaction> siteMaterials = const [],
    List<SubVendorMaterialOutward> materialOutwards = const [],
    List<SubVendorAccountLedgerEntry> accountLedgerEntries = const [],
    Map<String, String> vendorNameById = const {},
    Map<String, String> customerNameByAssignmentId = const {},
    String? vendorIdFilter,
  }) {
    final List<UnifiedSubVendorMaterialEntry> items = [];
    final Set<String> knownSiteIds = {};
    final Set<String> knownOutwardIds = {};
    final Set<String> knownOutwardVendorKeys = {};

    double siteIssueTotal = 0.0;
    double siteReturnTotal = 0.0;
    double outwardTotal = 0.0;
    int siteEntryCount = 0;
    int outwardDispatchCount = 0;

    // 1. Site-wise Material Issues & Returns (Active, non-acknowledgement only, deduplicated by id)
    for (final m in SubVendorFinancialEngine.deduplicateById(siteMaterials, (e) => e.id)) {
      if (vendorIdFilter != null && m.vendorId != vendorIdFilter) continue;
      if (!m.isActive || m.isReceiptAck) continue;
      if (m.id.isNotEmpty) knownSiteIds.add(m.id);

      final isRet = m.isReturn;
      if (isRet) {
        siteReturnTotal += m.totalAmount;
      } else {
        siteIssueTotal += m.totalAmount;
      }
      siteEntryCount++;

      items.add(
        UnifiedSubVendorMaterialEntry(
          id: 'vmt_${m.id}',
          vendorId: m.vendorId,
          vendorName: vendorNameById[m.vendorId] ?? 'Sub-Vendor',
          assignmentId: m.assignmentId,
          customerId: m.customerId,
          customerName: customerNameByAssignmentId[m.assignmentId],
          transactionDate: m.transactionDate,
          sourceType: isRet ? 'SITE_RETURN' : 'SITE_ISSUE',
          itemName: m.itemName,
          itemCategory: m.itemCategory,
          quantity: m.quantity,
          unit: m.unit,
          unitRate: m.unitRate,
          gstRate: m.gstRate,
          taxableAmount: m.taxableAmount,
          gstAmount: m.gstAmount,
          totalAmount: m.totalAmount,
          referenceNo: m.invoiceNumber ?? m.challanNumber,
          remarks: m.remarks ?? m.serialNumbers,
          originalSiteMaterial: m,
        ),
      );
    }

    // 2. Warehouse Material Outwards (Active only, deduplicated) with item-level expansion
    for (final o in SubVendorFinancialEngine.deduplicateById(materialOutwards, (e) => e.id)) {
      if (vendorIdFilter != null && o.vendorId != vendorIdFilter) continue;
      if (!o.isActive) continue;
      if (o.id.isNotEmpty) knownOutwardIds.add(o.id);
      final normalizedOutNo = o.outwardNumber.trim().toUpperCase();
      if (normalizedOutNo.isNotEmpty) {
        knownOutwardVendorKeys.add('${o.vendorId}::$normalizedOutNo');
      }

      outwardDispatchCount++;
      outwardTotal += o.totalValue;

      if (o.items.isNotEmpty) {
        for (var idx = 0; idx < o.items.length; idx++) {
          final item = o.items[idx];
          items.add(
            UnifiedSubVendorMaterialEntry(
              id: 'mo_${o.id}_${item.id.isNotEmpty ? item.id : idx}',
              vendorId: o.vendorId,
              vendorName: vendorNameById[o.vendorId] ?? o.vendorName,
              assignmentId: o.assignmentId,
              customerId: o.customerId,
              customerName: o.customerName ??
                  (o.assignmentId != null ? customerNameByAssignmentId[o.assignmentId] : null),
              transactionDate: o.outwardDate,
              sourceType: 'MATERIAL_OUTWARD',
              itemName: item.materialName,
              itemCategory: 'OUTWARD',
              quantity: item.quantity,
              unit: item.unit,
              unitRate: item.unitRate,
              gstRate: item.gstPercentage,
              taxableAmount: item.baseAmount,
              gstAmount: item.gstAmount,
              totalAmount: item.totalPrice,
              referenceNo: o.outwardNumber,
              remarks: o.remarks,
              originalOutward: o,
            ),
          );
        }
      } else {
        items.add(
          UnifiedSubVendorMaterialEntry(
            id: 'mo_${o.id}',
            vendorId: o.vendorId,
            vendorName: vendorNameById[o.vendorId] ?? o.vendorName,
            assignmentId: o.assignmentId,
            customerId: o.customerId,
            customerName: o.customerName ??
                (o.assignmentId != null ? customerNameByAssignmentId[o.assignmentId] : null),
            transactionDate: o.outwardDate,
            sourceType: 'MATERIAL_OUTWARD',
            itemName: 'Material Outward (${o.totalItems > 0 ? o.totalItems : 1} items)',
            itemCategory: 'OUTWARD',
            quantity: o.totalQuantity,
            unit: 'QTY',
            unitRate: o.totalQuantity > 0
                ? double.parse(((o.subtotal > 0 ? o.subtotal : o.totalValue) / o.totalQuantity).toStringAsFixed(2))
                : o.totalValue,
            gstRate: SubVendorFinancialEngine.inferGstRateFromHeader(
              taxable: o.subtotal > 0 ? o.subtotal : o.totalValue,
              gstAmount: o.totalGst,
            ),
            taxableAmount: o.subtotal > 0 ? o.subtotal : o.totalValue,
            gstAmount: o.totalGst,
            totalAmount: o.totalValue,
            referenceNo: o.outwardNumber,
            remarks: o.remarks,
            originalOutward: o,
          ),
        );
      }
    }

    // 3. Unlinked manual MATERIAL_OUTWARD entries in sub_vendor_account_ledger
    for (final rawLe in accountLedgerEntries) {
      final le = SubVendorFinancialEngine.normalizeLedgerEntryPolarity(rawLe);
      if (!le.isActive) continue;
      if (vendorIdFilter != null && le.vendorId != vendorIdFilter) continue;
      if (le.transactionType.toUpperCase() != 'MATERIAL_OUTWARD') continue;
      if (le.id.startsWith('mo_') || le.id.startsWith('vmt_')) continue;

      final refId = le.referenceId;
      if (refId != null && (knownOutwardIds.contains(refId) || knownSiteIds.contains(refId))) {
        continue;
      }
      final refKey = '${le.vendorId}::${le.referenceNumber.trim().toUpperCase()}';
      if (le.referenceNumber.trim().isNotEmpty && knownOutwardVendorKeys.contains(refKey)) {
        continue;
      }

      final amt = SubVendorFinancialEngine.round2(
          le.debitAmount > 0 ? le.debitAmount : le.creditAmount);
      if (amt <= 0) continue;

      final parsedSiteName = _extractSiteFromParticulars(le.particulars);
      String? matchedAssignmentId;
      if (parsedSiteName != null) {
        final lowerSite = parsedSiteName.toLowerCase();
        for (final entry in customerNameByAssignmentId.entries) {
          final label = entry.value.trim().toLowerCase();
          if (label == lowerSite || label.startsWith('$lowerSite (')) {
            matchedAssignmentId = entry.key;
            break;
          }
        }
      }

      outwardDispatchCount++;
      outwardTotal += amt;

      items.add(
        UnifiedSubVendorMaterialEntry(
          id: 'led_${le.id}',
          vendorId: le.vendorId,
          vendorName: vendorNameById[le.vendorId] ?? le.vendorName,
          assignmentId: matchedAssignmentId,
          customerName: parsedSiteName,
          transactionDate: le.transactionDate,
          sourceType: 'LEDGER_OUTWARD',
          itemName: le.particulars,
          itemCategory: 'OUTWARD',
          quantity: 1.0,
          unit: 'LOT',
          unitRate: amt,
          gstRate: 0.0,
          taxableAmount: amt,
          gstAmount: 0.0,
          totalAmount: amt,
          referenceNo: le.referenceNumber,
          remarks: le.remarks,
          originalLedgerEntry: le,
        ),
      );
    }

    // Sort newest first
    items.sort((a, b) {
      final dCmp = b.transactionDate.compareTo(a.transactionDate);
      if (dCmp != 0) return dCmp;
      return a.id.compareTo(b.id);
    });

    double material5Total = 0.0;
    double material5Gst = 0.0;
    double material18Total = 0.0;
    double material18Gst = 0.0;
    double otherAndZeroGstTotal = 0.0;
    double otherAndZeroGstTax = 0.0;
    double siteGstTotal = 0.0;
    double outwardGstTotal = 0.0;

    for (final entry in items) {
      final signedTot = entry.signedTotal;
      final signedGst = entry.signedGst;
      final rate = entry.gstRate;

      if (entry.isSiteMaterial) {
        siteGstTotal += signedGst;
      } else {
        outwardGstTotal += signedGst;
      }

      if ((rate - 5.0).abs() < 0.01) {
        material5Total += signedTot;
        material5Gst += signedGst;
      } else if ((rate - 18.0).abs() < 0.01) {
        material18Total += signedTot;
        material18Gst += signedGst;
      } else {
        otherAndZeroGstTotal += signedTot;
        otherAndZeroGstTax += signedGst;
      }
    }

    return UnifiedSubVendorMaterialResult(
      entries: items,
      siteIssueTotal: double.parse(siteIssueTotal.toStringAsFixed(2)),
      siteReturnTotal: double.parse(siteReturnTotal.toStringAsFixed(2)),
      outwardTotal: double.parse(outwardTotal.toStringAsFixed(2)),
      material5Total: double.parse(material5Total.toStringAsFixed(2)),
      material5Gst: double.parse(material5Gst.toStringAsFixed(2)),
      material18Total: double.parse(material18Total.toStringAsFixed(2)),
      material18Gst: double.parse(material18Gst.toStringAsFixed(2)),
      otherAndZeroGstTotal: double.parse(otherAndZeroGstTotal.toStringAsFixed(2)),
      otherAndZeroGstTax: double.parse(otherAndZeroGstTax.toStringAsFixed(2)),
      siteGstTotal: double.parse(siteGstTotal.toStringAsFixed(2)),
      outwardGstTotal: double.parse(outwardGstTotal.toStringAsFixed(2)),
      siteEntryCount: siteEntryCount,
      outwardDispatchCount: outwardDispatchCount,
    );
  }
}

/// A single chronological row in the Android Material Outward date-wise timeline.
class MaterialTimelineItem {
  final DateTime sortDate;
  final DateTime createdDate;
  final SubVendorMaterialOutward? outward;
  final VendorMaterialTransaction? siteMaterial;

  const MaterialTimelineItem._({
    required this.sortDate,
    required this.createdDate,
    this.outward,
    this.siteMaterial,
  });

  factory MaterialTimelineItem.fromOutward(SubVendorMaterialOutward o) => MaterialTimelineItem._(
        sortDate: o.outwardDate,
        createdDate: o.createdAt ?? o.outwardDate,
        outward: o,
      );

  factory MaterialTimelineItem.fromSiteMaterial(VendorMaterialTransaction m) => MaterialTimelineItem._(
        sortDate: m.transactionDate,
        createdDate: m.createdAt ?? m.transactionDate,
        siteMaterial: m,
      );

  bool get isOutward => outward != null;
  bool get isSiteMaterial => siteMaterial != null;
  bool get isCancelled => outward?.isCancelled ?? false;
  bool get isReturn => siteMaterial?.isReturn ?? false;
  bool get isActive => outward != null ? outward!.isActive : (siteMaterial?.isActive ?? false);

  /// Signed financial amount in paise (0 for cancelled records, negative for returns).
  int get activeTotalPaise {
    if (outward != null) {
      return outward!.isActive ? SubVendorFinancialEngine.toPaise(outward!.totalValue) : 0;
    }
    if (siteMaterial != null) {
      if (!siteMaterial!.isActive || siteMaterial!.isReceiptAck) return 0;
      final p = SubVendorFinancialEngine.toPaise(siteMaterial!.totalAmount);
      return siteMaterial!.isReturn ? -p : p;
    }
    return 0;
  }

  /// Active quantity scaled in hundredths (0 for cancelled or receipt acknowledgements).
  int get activeQtyPaise {
    if (outward != null) {
      return outward!.isActive ? SubVendorFinancialEngine.toPaise(outward!.totalQuantity) : 0;
    }
    if (siteMaterial != null) {
      if (!siteMaterial!.isActive || siteMaterial!.isReceiptAck) return 0;
      final q = SubVendorFinancialEngine.toPaise(siteMaterial!.quantity);
      return siteMaterial!.isReturn ? -q : q;
    }
    return 0;
  }

  String get referenceKey =>
      outward?.outwardNumber ?? siteMaterial?.challanNumber ?? siteMaterial?.itemName ?? '';
}

/// Groups material outward vouchers and direct site material issues by calendar date.
class MaterialDateGroup {
  final DateTime date;
  final List<MaterialTimelineItem> items;
  final int outwardCount;
  final int siteIssueCount;
  final int cancelledCount;
  final double activeTotalAmount;
  final double activeTotalQty;

  const MaterialDateGroup({
    required this.date,
    required this.items,
    required this.outwardCount,
    required this.siteIssueCount,
    required this.cancelledCount,
    required this.activeTotalAmount,
    required this.activeTotalQty,
  });

  int get totalEntries => items.length;
}

class SubVendorMaterialDateGrouper {
  /// Groups outward vouchers and direct site issues into date-ordered sections.
  static List<MaterialDateGroup> groupByDate({
    List<SubVendorMaterialOutward> outwards = const [],
    List<VendorMaterialTransaction> siteMaterials = const [],
    bool descending = true,
  }) {
    final Map<DateTime, List<MaterialTimelineItem>> buckets = {};

    for (final o in outwards) {
      final day = SubVendorFinancialEngine.normalizeDate(o.outwardDate);
      buckets.putIfAbsent(day, () => []).add(MaterialTimelineItem.fromOutward(o));
    }

    for (final m in siteMaterials) {
      final day = SubVendorFinancialEngine.normalizeDate(m.transactionDate);
      buckets.putIfAbsent(day, () => []).add(MaterialTimelineItem.fromSiteMaterial(m));
    }

    final sortedDates = buckets.keys.toList()
      ..sort((a, b) => descending ? b.compareTo(a) : a.compareTo(b));

    return sortedDates.map((day) {
      final entries = buckets[day]!
        ..sort((a, b) {
          final tsCmp = descending
              ? b.createdDate.compareTo(a.createdDate)
              : a.createdDate.compareTo(b.createdDate);
          if (tsCmp != 0) return tsCmp;
          return a.referenceKey.compareTo(b.referenceKey);
        });

      var outwardCount = 0;
      var siteIssueCount = 0;
      var cancelledCount = 0;
      var totalPaise = 0;
      var qtyPaise = 0;

      for (final item in entries) {
        if (item.isOutward) outwardCount++;
        if (item.isSiteMaterial) siteIssueCount++;
        if (item.isCancelled) cancelledCount++;
        totalPaise += item.activeTotalPaise;
        qtyPaise += item.activeQtyPaise;
      }

      return MaterialDateGroup(
        date: day,
        items: entries,
        outwardCount: outwardCount,
        siteIssueCount: siteIssueCount,
        cancelledCount: cancelledCount,
        activeTotalAmount: SubVendorFinancialEngine.fromPaise(totalPaise),
        activeTotalQty: SubVendorFinancialEngine.fromPaise(qtyPaise),
      );
    }).toList();
  }

  /// Concise one-line preview of materials inside an outward voucher.
  static String summarizeOutwardItems(SubVendorMaterialOutward o, {int maxItems = 2}) {
    if (o.items.isEmpty) {
      final qtyStr = o.totalQuantity == o.totalQuantity.roundToDouble()
          ? o.totalQuantity.toStringAsFixed(0)
          : o.totalQuantity.toStringAsFixed(2);
      return '${o.totalItems > 0 ? o.totalItems : 1} item(s) • Qty $qtyStr';
    }
    final shown = o.items.take(maxItems).map((it) {
      final q = it.quantity == it.quantity.roundToDouble()
          ? it.quantity.toStringAsFixed(0)
          : it.quantity.toStringAsFixed(2);
      return '${it.materialName} ($q ${it.unit})';
    }).join(', ');
    final remaining = o.items.length - maxItems;
    return remaining > 0 ? '$shown +$remaining more' : shown;
  }
}
