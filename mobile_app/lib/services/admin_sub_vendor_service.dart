import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'sub_vendor_service.dart';
import 'supabase_service.dart';

/// Pure DTOs and Admin service workflows for all 6 Sub-Vendor data-entry forms
/// in the SIYA ONE Android app. Reuses existing tables, RPCs, and balance rules.
class ConsumerSiteOption {
  final String id;
  final String name;
  final String consumerNo;
  final String mobile;
  final String address;
  final String villageCity;
  final double capacityKw;
  final double totalAmount;
  final double paidAmount;
  final double pendingAmount;
  final String loanRequired;

  const ConsumerSiteOption({
    required this.id,
    required this.name,
    required this.consumerNo,
    this.mobile = '',
    this.address = '',
    this.villageCity = '',
    this.capacityKw = 3.0,
    this.totalAmount = 0.0,
    this.paidAmount = 0.0,
    this.pendingAmount = 0.0,
    this.loanRequired = 'No',
  });

  factory ConsumerSiteOption.fromJson(Map<String, dynamic> json) {
    final total = (json['total_amount'] as num?)?.toDouble() ?? 0.0;
    final paid = (json['paid_amount'] as num?)?.toDouble() ?? 0.0;
    final pending = (json['pending_amount'] as num?)?.toDouble() ??
        (total - paid > 0 ? total - paid : 0.0);
    return ConsumerSiteOption(
      id: json['id']?.toString() ?? '',
      name: (json['name'] ?? json['customer_name'] ?? 'Customer').toString(),
      consumerNo: (json['consumer_no'] ?? json['consumer_number'] ?? '').toString(),
      mobile: (json['mobile'] ?? json['phone'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      villageCity: (json['village_city'] ?? '').toString(),
      capacityKw: (json['capacity_kw'] as num?)?.toDouble() ?? 3.0,
      totalAmount: total,
      paidAmount: paid,
      pendingAmount: pending,
      loanRequired: (json['loan_required'] ?? 'No').toString(),
    );
  }

  String get displayLabel =>
      consumerNo.isNotEmpty ? '$name (CA: $consumerNo)' : name;
}

class OutwardDispatchItemDraft {
  final String? materialId;
  final String itemCode;
  final String materialName;
  final String unit;
  final double quantity;
  final double unitRate;
  final String gstMode;
  final String taxSupplyType;
  final String taxCategory;
  final double gstPercentage;

  const OutwardDispatchItemDraft({
    this.materialId,
    this.itemCode = '',
    required this.materialName,
    this.unit = 'NOS',
    required this.quantity,
    required this.unitRate,
    this.gstMode = 'EXCLUSIVE',
    this.taxSupplyType = 'INTRA_STATE',
    this.taxCategory = 'TAXABLE',
    required this.gstPercentage,
  });

  MaterialOutwardRowCalculation calculate() => SubVendorFinancialEngine.calculateOutwardRow(
        quantity: quantity,
        ratePerUnit: unitRate,
        gstPercentage: gstPercentage,
        gstMode: gstMode,
        taxSupplyType: taxSupplyType,
        taxCategory: taxCategory,
      );

  SubVendorMaterialOutwardItem toOutwardItem({String outwardId = ''}) {
    final c = calculate();
    return SubVendorMaterialOutwardItem(
      id: '',
      outwardId: outwardId,
      materialId: materialId,
      itemCode: itemCode.trim().isEmpty ? null : itemCode.trim(),
      materialName: materialName.trim(),
      unit: unit.trim().isEmpty ? 'NOS' : unit.trim().toUpperCase(),
      quantity: quantity,
      unitRate: unitRate,
      gstMode: gstMode,
      taxSupplyType: taxSupplyType,
      taxCategory: taxCategory,
      baseAmount: c.baseAmount,
      gstPercentage: c.gstPercentage,
      gstAmount: c.gstAmount,
      cgstPercentage: c.cgstPercentage,
      cgstAmount: c.cgstAmount,
      sgstPercentage: c.sgstPercentage,
      sgstAmount: c.sgstAmount,
      igstPercentage: c.igstPercentage,
      igstAmount: c.igstAmount,
      totalPrice: c.finalAmount,
    );
  }
}

enum SiteAssignmentCheckKind {
  freshOrReactivate,
  duplicateSameVendor,
  reassignOtherVendor,
}

class SiteAssignmentCheckResult {
  final SiteAssignmentCheckKind kind;
  final VendorSiteAssignment? conflictingAssignment;

  const SiteAssignmentCheckResult({
    required this.kind,
    this.conflictingAssignment,
  });
}

class AdminSubVendorService {
  static SupabaseClient? get _client {
    try {
      return SupabaseService.client;
    } catch (_) {
      return null;
    }
  }

  /// Ensures strictly Admin/Super-Admin/Owner permissions before performing mutations.
  static bool isAdminRole(String? role) {
    final norm = (role ?? '').trim().toLowerCase();
    return norm == 'admin' || norm == 'super_admin' || norm == 'owner';
  }

  static Future<void> requireAdminRole({String? explicitRole}) async {
    if (explicitRole != null) {
      if (!isAdminRole(explicitRole)) {
        throw StateError('Unauthorized: Only users with Admin permissions can perform this action.');
      }
      return;
    }

    final client = _client;
    if (client == null) {
      throw StateError('Supabase is not initialized.');
    }
    final user = SupabaseService.currentUser;
    if (user == null) {
      throw StateError('Please sign in with an Admin account to continue.');
    }

    final profile = await client
        .from('profiles')
        .select('role, is_active')
        .eq('id', user.id)
        .maybeSingle();

    final role = (profile?['role'] as String?) ??
        (user.userMetadata?['role'] as String?) ??
        (user.appMetadata['role'] as String?);
    final isActive = (profile?['is_active'] as bool?) ?? true;
    if (!isActive || !isAdminRole(role)) {
      throw StateError('Unauthorized: Only Admin users can create or modify Sub-Vendor entries.');
    }
  }

  // ============================================================================
  // PURE TESTABLE VALIDATION & CALCULATION HELPERS
  // ============================================================================

  /// Validates stock availability across all items in an outward batch.
  /// When editing an existing outward, credits back prior quantities for matching materialIds.
  static void validateOutwardRequest({
    required String vendorId,
    required List<OutwardDispatchItemDraft> items,
    required List<MaterialMasterItem> catalog,
    SubVendorMaterialOutward? editingExisting,
    String? editReason,
  }) {
    if (vendorId.trim().isEmpty) {
      throw ArgumentError('Please select a Sub-Vendor.');
    }
    if (items.isEmpty) {
      throw ArgumentError('Add at least one material row before saving.');
    }
    if (editingExisting != null && (editReason ?? '').trim().isEmpty) {
      throw ArgumentError('Please enter an edit reason for audit history.');
    }

    final catalogMap = {for (final m in catalog) m.id: m};
    final priorQtyByMaterialId = <String, double>{};
    if (editingExisting != null) {
      for (final oldItem in editingExisting.items) {
        if (oldItem.materialId != null && oldItem.materialId!.isNotEmpty) {
          priorQtyByMaterialId[oldItem.materialId!] =
              (priorQtyByMaterialId[oldItem.materialId!] ?? 0.0) + oldItem.quantity;
        }
      }
    }

    final requestedByMaterialId = <String, double>{};
    for (final item in items) {
      if (item.materialName.trim().isEmpty) {
        throw ArgumentError('Material name is required for every row.');
      }
      if (item.quantity <= 0) {
        throw ArgumentError('Quantity for "${item.materialName}" must be greater than zero.');
      }
      if (item.unitRate < 0) {
        throw ArgumentError('Rate for "${item.materialName}" cannot be negative.');
      }
      if (item.gstPercentage < 0 || item.gstPercentage > 28) {
        throw ArgumentError('GST % for "${item.materialName}" must be between 0% and 28%.');
      }
      if (item.materialId != null && item.materialId!.isNotEmpty) {
        requestedByMaterialId[item.materialId!] =
            (requestedByMaterialId[item.materialId!] ?? 0.0) + item.quantity;
      }
    }

    for (final entry in requestedByMaterialId.entries) {
      final master = catalogMap[entry.key];
      if (master == null) continue;
      final effectiveAvailable =
          SubVendorFinancialEngine.round2(master.availableStock + (priorQtyByMaterialId[entry.key] ?? 0.0));
      if (entry.value > effectiveAvailable + 0.001) {
        throw ArgumentError(
          'Insufficient stock for "${master.itemName}": requested ${entry.value.toStringAsFixed(2)} ${master.unit}, '
          'available ${effectiveAvailable.toStringAsFixed(2)} ${master.unit}.',
        );
      }
    }
  }

  /// Calculates remaining outstanding quantity allowed for a Receipt Acknowledgement or Physical Return.
  static double computeOutstandingDispatchQty({
    required String entryKind, // 'RECEIPT_ACK' or 'PHYSICAL_RETURN'
    required String vendorId,
    required String itemName,
    String? outwardId,
    String? excludeTxId,
    required List<SubVendorMaterialOutward> outwards,
    required List<VendorMaterialTransaction> existingTxs,
  }) {
    final normName = itemName.trim().toLowerCase();
    if (normName.isEmpty) return 0.0;

    double dispatched = 0.0;
    double used = 0.0;

    if (outwardId != null && outwardId.isNotEmpty) {
      final outward = outwards.where((o) => o.id == outwardId && !o.isCancelled).firstOrNull;
      if (outward != null) {
        for (final item in outward.items) {
          if (item.materialName.trim().toLowerCase() == normName) {
            dispatched += item.quantity;
          }
        }
      }
      for (final tx in existingTxs) {
        if (!tx.isActive || tx.id == excludeTxId) continue;
        if (tx.outwardId == outwardId && tx.itemName.trim().toLowerCase() == normName) {
          if (entryKind.toUpperCase() == 'RECEIPT_ACK') {
            if (tx.isReceiptAck || tx.isReturn) used += tx.quantity;
          } else {
            if (tx.isReturn) used += tx.quantity;
          }
        }
      }
      return SubVendorFinancialEngine.round2((dispatched - used).clamp(0.0, double.infinity));
    }

    // Without a specific outward link, compute net dispatched to vendor across outwards + site issues
    for (final o in outwards) {
      if (o.isCancelled || o.vendorId != vendorId) continue;
      for (final item in o.items) {
        if (item.materialName.trim().toLowerCase() == normName) {
          dispatched += item.quantity;
        }
      }
    }
    for (final tx in existingTxs) {
      if (!tx.isActive || tx.id == excludeTxId || tx.vendorId != vendorId) continue;
      if (tx.itemName.trim().toLowerCase() != normName) continue;
      if (tx.isIssue) {
        dispatched += tx.quantity;
      } else if (entryKind.toUpperCase() == 'RECEIPT_ACK') {
        if (tx.isReceiptAck || tx.isReturn) used += tx.quantity;
      } else {
        if (tx.isReturn) used += tx.quantity;
      }
    }
    return SubVendorFinancialEngine.round2((dispatched - used).clamp(0.0, double.infinity));
  }

  /// Checks whether assigning `customerId` to `vendorId` is fresh, duplicate, or reassignment.
  static SiteAssignmentCheckResult classifySiteAssignment({
    required String vendorId,
    required String customerId,
    required List<VendorSiteAssignment> allAssignments,
  }) {
    final activeForCustomer = allAssignments
        .where((a) => a.customerId == customerId && a.status.toLowerCase() != 'cancelled')
        .toList();

    for (final a in activeForCustomer) {
      if (a.vendorId == vendorId) {
        return SiteAssignmentCheckResult(
          kind: SiteAssignmentCheckKind.duplicateSameVendor,
          conflictingAssignment: a,
        );
      }
    }
    if (activeForCustomer.isNotEmpty) {
      return SiteAssignmentCheckResult(
        kind: SiteAssignmentCheckKind.reassignOtherVendor,
        conflictingAssignment: activeForCustomer.first,
      );
    }
    return const SiteAssignmentCheckResult(kind: SiteAssignmentCheckKind.freshOrReactivate);
  }

  /// Computes default Item Code if catalog item does not specify one.
  static String defaultItemCode(MaterialMasterItem item) {
    if (item.itemCode != null && item.itemCode!.trim().isNotEmpty) {
      return item.itemCode!.trim();
    }
    if (item.specification != null && item.specification!.trim().isNotEmpty && item.specification!.trim().length <= 24) {
      return item.specification!.trim().toUpperCase();
    }
    final prefix = item.category.trim().isEmpty
        ? 'MAT'
        : item.category.trim().toUpperCase().substring(0, item.category.trim().length >= 3 ? 3 : item.category.trim().length);
    final seq = item.displayOrder > 0 ? item.displayOrder.toString().padLeft(3, '0') : '001';
    return 'MAT-$prefix-$seq';
  }

  // ============================================================================
  // MASTER & HISTORY FETCHERS
  // ============================================================================

  static Future<List<SubVendor>> fetchVendors({bool activeOnly = true}) async {
    final all = await SubVendorService.fetchAllVendors();
    if (!activeOnly) return all;
    return all.where((v) => v.isActive).toList();
  }

  static Future<List<ConsumerSiteOption>> fetchCustomers({int limit = 1000}) async {
    final client = _client;
    if (client == null) return [];
    final rows = await client
        .from('consumer_records')
        .select('id, name, consumer_no, mobile, address, village_city, capacity_kw, total_amount, paid_amount, pending_amount, loan_required, deleted')
        .or('deleted.is.null,deleted.eq.false')
        .order('name', ascending: true)
        .limit(limit);
    return (rows as List<dynamic>)
        .map((r) => ConsumerSiteOption.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  static Future<List<VendorSiteAssignment>> fetchAllAssignments({String? vendorId}) async {
    if (vendorId != null && vendorId.isNotEmpty) {
      return SubVendorService.fetchAssignments(vendorId: vendorId);
    }
    final client = _client;
    if (client == null) return [];
    final rows = await client
        .from('vendor_site_assignments')
        .select('*, consumer_records!customer_id(*), sub_vendors!vendor_id(name, vendor_code)')
        .order('assigned_date', ascending: false);
    return (rows as List<dynamic>).map((json) {
      final map = Map<String, dynamic>.from(json as Map);
      final cust = map['consumer_records'] as Map?;
      if (cust != null) {
        map['customer_name'] ??= cust['name'] ?? cust['customer_name'];
        map['consumer_no'] ??= cust['consumer_no'] ?? cust['consumer_number'];
        map['customer_address'] ??= cust['address'];
        map['customer_mobile'] ??= cust['mobile'] ?? cust['mobile_number'];
      }
      final vnd = map['sub_vendors'] as Map?;
      if (vnd != null) {
        map['vendor_name'] ??= vnd['name'];
        map['vendor_code'] ??= vnd['vendor_code'];
      }
      return VendorSiteAssignment.fromJson(map);
    }).toList();
  }

  static Future<List<MaterialMasterItem>> fetchMaterialCatalog() {
    return SubVendorService.fetchMaterialMasterCatalog();
  }

  static Future<List<SubVendorMaterialOutward>> fetchOutwards({String? vendorId}) async {
    final client = _client;
    if (client == null) return [];
    var query = client
        .from('sub_vendor_material_outwards')
        .select('*, sub_vendor_material_outward_items(*)');
    if (vendorId != null && vendorId.isNotEmpty) {
      query = query.eq('vendor_id', vendorId);
    }
    final rows = await query.order('outward_date', ascending: false).order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((r) => SubVendorMaterialOutward.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  static Future<List<VendorMaterialTransaction>> fetchMaterialTransactions({String? vendorId}) async {
    final client = _client;
    if (client == null) return [];
    var query = client
        .from('vendor_material_transactions')
        .select('*, customer:consumer_records!customer_id(name, consumer_no)');
    if (vendorId != null && vendorId.isNotEmpty) {
      query = query.eq('vendor_id', vendorId);
    }
    final rows = await query.order('transaction_date', ascending: false).order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((r) => VendorMaterialTransaction.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  static Future<List<VendorCustomerPayment>> fetchCustomerPayments({String? vendorId}) async {
    final client = _client;
    if (client == null) return [];
    var query = client
        .from('vendor_customer_payments')
        .select('*, consumer_records!customer_id(name, consumer_no), sub_vendors!vendor_id(name, vendor_code)');
    if (vendorId != null && vendorId.isNotEmpty) {
      query = query.eq('vendor_id', vendorId);
    }
    final rows = await query.order('payment_date', ascending: false).order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((r) => VendorCustomerPayment.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  static Future<List<VendorPayout>> fetchVendorPayouts({String? vendorId}) async {
    final client = _client;
    if (client == null) return [];
    var query = client
        .from('vendor_payouts')
        .select('*, sub_vendors!vendor_id(name), vendor_site_assignments!assignment_id(consumer_records!customer_id(consumer_no, name))');
    if (vendorId != null && vendorId.isNotEmpty) {
      query = query.eq('vendor_id', vendorId);
    }
    final rows = await query.order('payout_date', ascending: false).order('created_at', ascending: false);
    return (rows as List<dynamic>).map((r) {
      final map = Map<String, dynamic>.from(r as Map);
      final assignment = map['vendor_site_assignments'] as Map<String, dynamic>?;
      final customer = assignment?['consumer_records'] as Map<String, dynamic>?;
      if (customer != null) {
        map['consumer_no'] = customer['consumer_no'];
        map['customer_name'] = customer['name'];
      }
      return VendorPayout.fromJson(map);
    }).toList();
  }

  static Future<List<SubVendorAccountLedgerEntry>> fetchAdvanceLedgerEntries({String? vendorId}) async {
    final client = _client;
    if (client == null) return [];
    var query = client
        .from('sub_vendor_account_ledger')
        .select('*')
        .inFilter('transaction_type', ['ADVANCE_GIVEN', 'ADVANCE_REFUND']);
    if (vendorId != null && vendorId.isNotEmpty) {
      query = query.eq('vendor_id', vendorId);
    }
    final rows = await query.order('transaction_date', ascending: false).order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((r) => SubVendorAccountLedgerEntry.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  // ============================================================================
  // FORM 1: MATERIAL OUTWARD ENTRY (CREATE / EDIT / SOFT-CANCEL)
  // ============================================================================

  static Future<SubVendorMaterialOutward> createOutward({
    required String vendorId,
    required String vendorName,
    required DateTime outwardDate,
    String? assignmentId,
    String? customerId,
    String? customerName,
    String? consumerNo,
    String taxSupplyType = 'INTRA_STATE',
    String gstMode = 'EXCLUSIVE',
    bool gstInvoiceIssued = false,
    String? remarks,
    required List<OutwardDispatchItemDraft> items,
    required List<MaterialMasterItem> catalog,
  }) async {
    await requireAdminRole();
    validateOutwardRequest(vendorId: vendorId, items: items, catalog: catalog);

    final outwardItems = items.map((d) => d.toOutwardItem()).toList();
    return SubVendorService.recordAdminMaterialOutward(
      vendorId: vendorId,
      vendorName: vendorName,
      outwardDate: outwardDate,
      assignmentId: assignmentId,
      customerId: customerId,
      customerName: customerName,
      consumerNo: consumerNo,
      taxSupplyType: taxSupplyType,
      gstMode: gstMode,
      gstInvoiceIssued: gstInvoiceIssued,
      remarks: remarks,
      items: outwardItems,
    );
  }

  static Future<SubVendorMaterialOutward> updateOutward({
    required SubVendorMaterialOutward existing,
    required String vendorId,
    required String vendorName,
    required DateTime outwardDate,
    String? assignmentId,
    String? customerId,
    String? customerName,
    String? consumerNo,
    String taxSupplyType = 'INTRA_STATE',
    String gstMode = 'EXCLUSIVE',
    bool gstInvoiceIssued = false,
    String? remarks,
    required List<OutwardDispatchItemDraft> items,
    required List<MaterialMasterItem> catalog,
    required String editReason,
  }) async {
    await requireAdminRole();
    if (existing.isCancelled) {
      throw StateError('Cannot edit a Cancelled Material Outward entry.');
    }
    validateOutwardRequest(
      vendorId: vendorId,
      items: items,
      catalog: catalog,
      editingExisting: existing,
      editReason: editReason,
    );

    final client = _client!;
    final normItems = items.map((d) => d.toOutwardItem(outwardId: existing.id)).toList();
    final totals = SubVendorFinancialEngine.calculateOutwardTotals(normItems);
    final itemsPayload = normItems.map((i) => {
      'material_id': i.materialId,
      'item_code': i.itemCode,
      'material_name': i.materialName,
      'unit': i.unit,
      'quantity': i.quantity,
      'unit_rate': i.unitRate,
      'gst_mode': i.gstMode,
      'tax_supply_type': taxSupplyType,
      'tax_category': i.taxCategory,
      'base_amount': i.baseAmount,
      'gst_percentage': i.gstPercentage,
      'gst_amount': i.gstAmount,
      'cgst_percentage': i.cgstPercentage,
      'cgst_amount': i.cgstAmount,
      'sgst_percentage': i.sgstPercentage,
      'sgst_amount': i.sgstAmount,
      'igst_percentage': i.igstPercentage,
      'igst_amount': i.igstAmount,
      'total_price': i.totalPrice,
    }).toList();

    final params = <String, dynamic>{
      'p_outward_id': existing.id,
      'p_vendor_id': vendorId,
      'p_outward_date': SubVendorFinancialEngine.normalizeDate(outwardDate).toIso8601String().split('T').first,
      'p_remarks': remarks,
      'p_items': itemsPayload,
      'p_updated_by': SupabaseService.currentUser?.id,
      'p_assignment_id': assignmentId,
      'p_tax_supply_type': taxSupplyType,
      'p_gst_mode': gstMode,
      'p_gst_invoice_issued': gstInvoiceIssued,
      'p_edit_reason': editReason.trim(),
    };

    try {
      await client.rpc('update_sub_vendor_material_outward', params: params);
    } catch (rpcErr) {
      final msg = rpcErr.toString();
      if (msg.contains('PGRST202') || msg.contains('Could not find the function')) {
        params.remove('p_tax_supply_type');
        params.remove('p_gst_mode');
        params.remove('p_gst_invoice_issued');
        params.remove('p_edit_reason');
        await client.rpc('update_sub_vendor_material_outward', params: params);
      } else {
        rethrow;
      }
    }

    return existing.copyWith(
      vendorId: vendorId,
      vendorName: vendorName,
      outwardDate: SubVendorFinancialEngine.normalizeDate(outwardDate),
      taxSupplyType: taxSupplyType,
      gstMode: gstMode,
      gstInvoiceIssued: gstInvoiceIssued,
      editReason: editReason.trim(),
      editedAt: DateTime.now(),
      remarks: remarks,
      items: normItems,
      totalItems: normItems.length,
      totalQuantity: totals.totalQuantity,
      subtotal: totals.subtotal,
      totalCgst: totals.totalCgst,
      totalSgst: totals.totalSgst,
      totalIgst: totals.totalIgst,
      totalGst: totals.totalGst,
      totalValue: totals.grandTotal,
      assignmentId: assignmentId,
      customerId: customerId,
      customerName: customerName,
      consumerNo: consumerNo,
      clearSiteLink: assignmentId == null,
    );
  }

  static Future<void> softCancelOutward({
    required SubVendorMaterialOutward existing,
    required String reason,
  }) async {
    await requireAdminRole();
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Cancellation reason is required.');
    }
    if (existing.isCancelled) {
      throw StateError('This Material Outward entry is already cancelled.');
    }
    final client = _client!;
    await client.rpc('cancel_sub_vendor_material_outward', params: {
      'p_outward_id': existing.id,
      'p_cancellation_reason': trimmed,
      'p_cancelled_by': SupabaseService.currentUser?.id,
    });
  }

  // ============================================================================
  // FORM 2: MATERIAL RECEIVED / RETURN ENTRY (CREATE / EDIT / SOFT-CANCEL)
  // ============================================================================

  static Future<VendorMaterialTransaction> createMaterialReceiptOrReturn({
    required SubVendor vendor,
    required VendorSiteAssignment assignment,
    SubVendorMaterialOutward? outward,
    required String entryKind, // 'RECEIPT_ACK' or 'PHYSICAL_RETURN'
    required String itemName,
    String itemCategory = 'SOLAR_PANEL',
    required String unit,
    required double quantity,
    double unitRate = 0.0,
    double gstRate = 5.0,
    required DateTime transactionDate,
    String materialCondition = 'Good',
    String? challanNumber,
    String? serialNumbers,
    String? remarks,
    bool isItcEligible = true,
    required List<SubVendorMaterialOutward> allOutwards,
    required List<VendorMaterialTransaction> existingTxs,
  }) async {
    await requireAdminRole();
    final normKind = entryKind.toUpperCase();
    if (normKind != 'RECEIPT_ACK' && normKind != 'PHYSICAL_RETURN') {
      throw ArgumentError('Select either Receipt Acknowledgement or Physical Material Return.');
    }
    if (itemName.trim().isEmpty) {
      throw ArgumentError('Please select or enter the Material item.');
    }
    if (quantity <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }

    final maxAllowed = computeOutstandingDispatchQty(
      entryKind: normKind,
      vendorId: vendor.id,
      itemName: itemName,
      outwardId: outward?.id,
      outwards: allOutwards,
      existingTxs: existingTxs,
    );
    if (maxAllowed > 0 || outward != null) {
      if (quantity > maxAllowed + 0.001) {
        throw ArgumentError(
          'Quantity (${quantity.toStringAsFixed(2)}) exceeds outstanding dispatched quantity '
          '(${maxAllowed.toStringAsFixed(2)} $unit) for "$itemName".',
        );
      }
    }

    final isReceipt = normKind == 'RECEIPT_ACK';
    final returnCalc = (!isReceipt && outward != null)
        ? SubVendorFinancialEngine.calculateOutwardRow(
            quantity: quantity,
            ratePerUnit: unitRate,
            gstPercentage: gstRate,
            gstMode: outward.gstMode,
            taxSupplyType: outward.taxSupplyType,
            taxCategory: gstRate <= 0 ? 'NIL_RATED' : 'TAXABLE',
          )
        : null;
    final effectiveRemarks = _formatReceiptOrReturnRemarks(
      isReceipt: isReceipt,
      condition: materialCondition,
      outwardNumber: outward?.outwardNumber,
      remarks: remarks,
    );

    final tx = VendorMaterialTransaction.create(
      assignmentId: assignment.id,
      vendorId: vendor.id,
      customerId: assignment.customerId,
      transactionType: isReceipt ? 'RECEIPT' : 'RETURN',
      transactionDate: transactionDate,
      itemName: itemName.trim(),
      itemCategory: itemCategory,
      gstRate: isReceipt ? 0.0 : gstRate,
      quantity: quantity,
      unit: unit,
      unitRate: isReceipt ? 0.0 : (returnCalc != null && outward!.gstMode.toUpperCase() == 'INCLUSIVE' ? SubVendorFinancialEngine.round2(returnCalc.baseAmount / quantity) : unitRate),
      challanNumber: challanNumber?.trim().isNotEmpty == true
          ? challanNumber!.trim()
          : outward?.outwardNumber,
      serialNumbers: serialNumbers?.trim(),
      remarks: effectiveRemarks,
      isItcEligible: isItcEligible,
      outwardId: outward?.id,
      outwardNumber: outward?.outwardNumber,
      entryKind: normKind,
      materialCondition: materialCondition,
    );
    final adjustedTx = (returnCalc != null && !isReceipt)
        ? tx.copyWith(
            taxableAmount: returnCalc.baseAmount,
            gstAmount: returnCalc.gstAmount,
            totalAmount: returnCalc.finalAmount,
          )
        : tx;

    final saved = await _insertOrUpdateVmtSafe(adjustedTx, isUpdate: false);
    await _insertAuditLog(
      vendorId: vendor.id,
      entityType: 'MATERIAL_RECEIPT_RETURN',
      entityId: saved.id,
      referenceNumber: outward?.outwardNumber ?? saved.challanNumber,
      action: 'CREATE',
      reason: isReceipt ? 'Material receipt acknowledged' : 'Physical material return recorded',
      newValues: saved.toJson(),
    );
    return saved;
  }

  static Future<VendorMaterialTransaction> updateMaterialReceiptOrReturn({
    required VendorMaterialTransaction existing,
    required VendorSiteAssignment assignment,
    SubVendorMaterialOutward? outward,
    required String entryKind,
    required String itemName,
    String itemCategory = 'SOLAR_PANEL',
    required String unit,
    required double quantity,
    double unitRate = 0.0,
    double gstRate = 5.0,
    required DateTime transactionDate,
    String materialCondition = 'Good',
    String? challanNumber,
    String? serialNumbers,
    String? remarks,
    required String editReason,
    required List<SubVendorMaterialOutward> allOutwards,
    required List<VendorMaterialTransaction> existingTxs,
  }) async {
    await requireAdminRole();
    if (existing.isCancelled) {
      throw StateError('Cannot edit a Cancelled entry.');
    }
    if (editReason.trim().isEmpty) {
      throw ArgumentError('Edit reason is required.');
    }
    if (quantity <= 0) {
      throw ArgumentError('Quantity must be greater than zero.');
    }

    final normKind = entryKind.toUpperCase();
    final maxAllowed = computeOutstandingDispatchQty(
      entryKind: normKind,
      vendorId: existing.vendorId,
      itemName: itemName,
      outwardId: outward?.id ?? existing.outwardId,
      excludeTxId: existing.id,
      outwards: allOutwards,
      existingTxs: existingTxs,
    );
    if (outward != null || existing.outwardId != null || maxAllowed > 0 || allOutwards.isNotEmpty) {
      if (quantity > maxAllowed + 0.001) {
        throw ArgumentError(
          'Updated quantity (${quantity.toStringAsFixed(2)}) exceeds outstanding quantity '
          '(${maxAllowed.toStringAsFixed(2)} $unit).',
        );
      }
    }

    final isReceipt = normKind == 'RECEIPT_ACK';
    final matchedOutward = outward ??
        allOutwards.cast<SubVendorMaterialOutward?>().firstWhere(
              (o) => o != null && o.id == existing.outwardId,
              orElse: () => null,
            );
    final returnCalc = isReceipt
        ? null
        : SubVendorFinancialEngine.calculateOutwardRow(
            quantity: quantity,
            ratePerUnit: unitRate,
            gstPercentage: gstRate,
            gstMode: matchedOutward?.gstMode ?? 'EXCLUSIVE',
            taxSupplyType: matchedOutward?.taxSupplyType ?? 'INTRA_STATE',
            taxCategory: gstRate <= 0 ? 'NIL_RATED' : 'TAXABLE',
          );
    final taxable = isReceipt ? 0.0 : returnCalc!.baseAmount;
    final gst = isReceipt ? 0.0 : returnCalc!.gstAmount;
    final total = isReceipt ? 0.0 : returnCalc!.finalAmount;

    final updated = existing.copyWith(
      assignmentId: assignment.id,
      customerId: assignment.customerId,
      transactionType: isReceipt ? 'RECEIPT' : 'RETURN',
      transactionDate: transactionDate,
      itemName: itemName.trim(),
      itemCategory: itemCategory,
      gstRate: isReceipt ? 0.0 : gstRate,
      quantity: quantity,
      unit: unit,
      unitRate: isReceipt ? 0.0 : unitRate,
      taxableAmount: taxable,
      gstAmount: gst,
      totalAmount: total,
      challanNumber: challanNumber?.trim().isNotEmpty == true ? challanNumber!.trim() : outward?.outwardNumber,
      serialNumbers: serialNumbers?.trim(),
      remarks: _formatReceiptOrReturnRemarks(
        isReceipt: isReceipt,
        condition: materialCondition,
        outwardNumber: outward?.outwardNumber ?? existing.outwardNumber,
        remarks: remarks,
      ),
      outwardId: outward?.id ?? existing.outwardId,
      outwardNumber: outward?.outwardNumber ?? existing.outwardNumber,
      entryKind: normKind,
      materialCondition: materialCondition,
      editReason: editReason.trim(),
      editedAt: DateTime.now(),
      editedBy: SupabaseService.currentUser?.id,
    );

    final saved = await _insertOrUpdateVmtSafe(updated, isUpdate: true);
    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'MATERIAL_RECEIPT_RETURN',
      entityId: existing.id,
      referenceNumber: saved.challanNumber,
      action: 'UPDATE',
      reason: editReason.trim(),
      previousValues: existing.toJson(),
      newValues: saved.toJson(),
    );
    return saved;
  }

  static Future<void> softCancelMaterialReceiptOrReturn({
    required VendorMaterialTransaction existing,
    required String reason,
  }) async {
    await requireAdminRole();
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Cancellation reason is required.');
    }
    if (existing.isCancelled) {
      throw StateError('This entry is already cancelled.');
    }
    final client = _client!;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    try {
      await client.from('vendor_material_transactions').update({
        'status': 'Cancelled',
        'cancellation_reason': trimmed,
        'cancelled_at': nowIso,
        'cancelled_by': SupabaseService.currentUser?.id,
        'remarks': '${existing.remarks ?? ''} [Cancelled: $trimmed]'.trim(),
      }).eq('id', existing.id);
    } catch (e) {
      if (e.toString().contains('column') && e.toString().contains('does not exist')) {
        await client.from('vendor_material_transactions').update({
          'remarks': '${existing.remarks ?? ''} [Cancelled: $trimmed]'.trim(),
        }).eq('id', existing.id);
      } else {
        rethrow;
      }
    }

    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'MATERIAL_RECEIPT_RETURN',
      entityId: existing.id,
      referenceNumber: existing.challanNumber,
      action: 'CANCEL',
      reason: trimmed,
      previousValues: existing.toJson(),
      newValues: {'status': 'Cancelled', 'cancellation_reason': trimmed},
    );
  }

  static String _formatReceiptOrReturnRemarks({
    required bool isReceipt,
    required String condition,
    String? outwardNumber,
    String? remarks,
  }) {
    final cleaned = (remarks ?? '')
        .replaceAll(RegExp(r'\[(?:RECEIPT_ACK|PHYSICAL_RETURN)[^\]]*\]'), '')
        .trim();
    final tag = isReceipt ? 'RECEIPT_ACK' : 'PHYSICAL_RETURN';
    final parts = [
      '[$tag | Cond: $condition${outwardNumber != null && outwardNumber.isNotEmpty ? ' | Outward: $outwardNumber' : ''}]',
      if (cleaned.isNotEmpty) cleaned,
    ];
    return parts.join(' ');
  }

  static Future<VendorMaterialTransaction> _insertOrUpdateVmtSafe(
    VendorMaterialTransaction tx, {
    required bool isUpdate,
  }) async {
    final client = _client!;
    final payload = tx.toJson();
    if (!isUpdate) {
      payload.remove('id');
      payload['created_by'] = SupabaseService.currentUser?.id;
    } else {
      payload.remove('id');
      payload.remove('created_at');
      payload.remove('created_by');
    }

    Future<Map<String, dynamic>> executeWrite(Map<String, dynamic> body) async {
      if (isUpdate) {
        final res = await client
            .from('vendor_material_transactions')
            .update(body)
            .eq('id', tx.id)
            .select()
            .single();
        return Map<String, dynamic>.from(res);
      } else {
        final res = await client
            .from('vendor_material_transactions')
            .insert(body)
            .select()
            .single();
        return Map<String, dynamic>.from(res);
      }
    }

    try {
      return VendorMaterialTransaction.fromJson(await executeWrite(payload));
    } catch (e) {
      final msg = e.toString();
      // Backward compatibility if Migration 061 hasn't been executed on remote DB yet
      if (msg.contains('column') || msg.contains('vendor_material_transactions_transaction_type_check')) {
        final fallback = Map<String, dynamic>.from(payload)
          ..remove('outward_id')
          ..remove('outward_number')
          ..remove('entry_kind')
          ..remove('material_condition')
          ..remove('status')
          ..remove('edit_reason')
          ..remove('edited_at')
          ..remove('edited_by')
          ..remove('cancellation_reason')
          ..remove('cancelled_at')
          ..remove('cancelled_by');
        if (fallback['transaction_type'] == 'RECEIPT') {
          fallback['transaction_type'] = 'ISSUE';
          fallback['unit_rate'] = 0.0;
          fallback['taxable_amount'] = 0.0;
          fallback['gst_amount'] = 0.0;
          fallback['total_amount'] = 0.0;
        }
        return VendorMaterialTransaction.fromJson(await executeWrite(fallback));
      }
      rethrow;
    }
  }

  // ============================================================================
  // FORM 3: CUSTOMER PAYMENT ENTRY (CREATE / EDIT / SOFT-CANCEL)
  // ============================================================================

  static Future<VendorCustomerPayment> createCustomerPayment({
    required VendorSiteAssignment assignment,
    required DateTime paymentDate,
    String? receiptNumber,
    required double amount,
    required String paymentType, // 'CASH' or 'BANK_LOAN'
    required String paymentStage, // 'ADVANCE', 'PARTIAL', 'FINAL', 'LOAN_CREDIT'
    required String paymentMode,
    String? referenceNumber,
    String? bankName,
    String? loanApplicationId,
    String? remarks,
  }) async {
    await requireAdminRole();
    if (amount <= 0) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }
    final cleanRef = referenceNumber?.trim();
    if (cleanRef != null && cleanRef.isNotEmpty) {
      await _assertNoDuplicateCustomerUtr(
        assignmentId: assignment.id,
        referenceNumber: cleanRef,
      );
    }

    final payment = VendorCustomerPayment.create(
      assignmentId: assignment.id,
      vendorId: assignment.vendorId,
      customerId: assignment.customerId,
      paymentType: paymentType,
      paymentStage: paymentStage,
      amount: amount,
      paymentDate: paymentDate,
      paymentMode: paymentMode,
      referenceNumber: cleanRef,
      receiptNumber: receiptNumber,
      bankName: bankName,
      loanApplicationId: loanApplicationId,
      remarks: remarks,
      status: 'Approved',
      createdBy: SupabaseService.currentUser?.id,
    );

    final client = _client!;
    final payload = payment.toJson()..remove('id');
    payload['approved_by'] = SupabaseService.currentUser?.id;
    payload['approved_at'] = DateTime.now().toUtc().toIso8601String();

    Map<String, dynamic> inserted;
    try {
      final res = await client.from('vendor_customer_payments').insert(payload).select().single();
      inserted = Map<String, dynamic>.from(res);
    } catch (e) {
      if (e.toString().contains('column')) {
        final fallback = Map<String, dynamic>.from(payload)..remove('receipt_number');
        final res = await client.from('vendor_customer_payments').insert(fallback).select().single();
        inserted = Map<String, dynamic>.from(res);
      } else {
        rethrow;
      }
    }

    final saved = VendorCustomerPayment.fromJson(inserted);
    await _insertAuditLog(
      vendorId: assignment.vendorId,
      entityType: 'CUSTOMER_PAYMENT',
      entityId: saved.id,
      referenceNumber: saved.receiptNumber ?? saved.referenceNumber,
      action: 'CREATE',
      reason: 'Customer payment recorded by Admin',
      newValues: saved.toJson(),
    );
    return saved;
  }

  static Future<VendorCustomerPayment> updateCustomerPayment({
    required VendorCustomerPayment existing,
    required VendorSiteAssignment assignment,
    required DateTime paymentDate,
    String? receiptNumber,
    required double amount,
    required String paymentType,
    required String paymentStage,
    required String paymentMode,
    String? referenceNumber,
    String? bankName,
    String? loanApplicationId,
    String? remarks,
    required String editReason,
  }) async {
    await requireAdminRole();
    if (existing.isCancelled) {
      throw StateError('Cannot edit a Cancelled customer payment.');
    }
    if (editReason.trim().isEmpty) {
      throw ArgumentError('Edit reason is required.');
    }
    if (amount <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    final cleanRef = referenceNumber?.trim();
    if (cleanRef != null && cleanRef.isNotEmpty) {
      await _assertNoDuplicateCustomerUtr(
        assignmentId: assignment.id,
        referenceNumber: cleanRef,
        excludeId: existing.id,
      );
    }

    final updated = existing.copyWith(
      assignmentId: assignment.id,
      vendorId: assignment.vendorId,
      customerId: assignment.customerId,
      paymentType: paymentType.toUpperCase(),
      paymentStage: paymentStage.toUpperCase(),
      amount: SubVendorFinancialEngine.round2(amount),
      paymentDate: paymentDate,
      paymentMode: paymentMode,
      referenceNumber: cleanRef,
      receiptNumber: receiptNumber?.trim(),
      bankName: bankName?.trim(),
      loanApplicationId: loanApplicationId?.trim(),
      remarks: remarks?.trim(),
      editReason: editReason.trim(),
      editedAt: DateTime.now(),
      editedBy: SupabaseService.currentUser?.id,
    );

    final client = _client!;
    final body = {
      'assignment_id': updated.assignmentId,
      'vendor_id': updated.vendorId,
      'customer_id': updated.customerId,
      'payment_type': updated.paymentType,
      'payment_stage': updated.paymentStage,
      'amount': updated.amount,
      'payment_date': updated.paymentDate.toIso8601String().split('T').first,
      'payment_mode': updated.paymentMode,
      'reference_number': updated.referenceNumber,
      'receipt_number': updated.receiptNumber,
      'bank_name': updated.bankName,
      'loan_application_id': updated.loanApplicationId,
      'remarks': updated.remarks,
      'edit_reason': updated.editReason,
      'edited_at': DateTime.now().toUtc().toIso8601String(),
      'edited_by': SupabaseService.currentUser?.id,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      await client.from('vendor_customer_payments').update(body).eq('id', existing.id);
    } catch (e) {
      if (e.toString().contains('column')) {
        body
          ..remove('receipt_number')
          ..remove('edit_reason')
          ..remove('edited_at')
          ..remove('edited_by');
        await client.from('vendor_customer_payments').update(body).eq('id', existing.id);
      } else {
        rethrow;
      }
    }

    await _insertAuditLog(
      vendorId: updated.vendorId,
      entityType: 'CUSTOMER_PAYMENT',
      entityId: existing.id,
      referenceNumber: updated.receiptNumber ?? updated.referenceNumber,
      action: 'UPDATE',
      reason: editReason.trim(),
      previousValues: existing.toJson(),
      newValues: updated.toJson(),
    );
    return updated;
  }

  static Future<void> softCancelCustomerPayment({
    required VendorCustomerPayment existing,
    required String reason,
  }) async {
    await requireAdminRole();
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Cancellation reason is required.');
    }
    if (existing.isCancelled) {
      throw StateError('Customer payment is already cancelled.');
    }
    final client = _client!;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    try {
      await client.from('vendor_customer_payments').update({
        'status': 'Rejected',
        'cancellation_reason': trimmed,
        'cancelled_at': nowIso,
        'cancelled_by': SupabaseService.currentUser?.id,
        'remarks': '${existing.remarks ?? ''} [Cancelled: $trimmed]'.trim(),
        'updated_at': nowIso,
      }).eq('id', existing.id);
    } catch (e) {
      if (e.toString().contains('column')) {
        await client.from('vendor_customer_payments').update({
          'status': 'Rejected',
          'remarks': '${existing.remarks ?? ''} [Cancelled: $trimmed]'.trim(),
          'updated_at': nowIso,
        }).eq('id', existing.id);
      } else {
        rethrow;
      }
    }

    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'CUSTOMER_PAYMENT',
      entityId: existing.id,
      referenceNumber: existing.receiptNumber ?? existing.referenceNumber,
      action: 'CANCEL',
      reason: trimmed,
      previousValues: existing.toJson(),
      newValues: {'status': 'Rejected', 'cancellation_reason': trimmed},
    );
  }

  static Future<void> _assertNoDuplicateCustomerUtr({
    required String assignmentId,
    required String referenceNumber,
    String? excludeId,
  }) async {
    final client = _client;
    if (client == null) return;
    final rows = await client
        .from('vendor_customer_payments')
        .select('id, status')
        .eq('assignment_id', assignmentId)
        .ilike('reference_number', referenceNumber.trim());
    for (final r in (rows as List<dynamic>)) {
      final map = Map<String, dynamic>.from(r as Map);
      if (excludeId != null && map['id']?.toString() == excludeId) continue;
      final st = (map['status'] ?? 'Approved').toString().toUpperCase();
      if (st != 'REJECTED' && st != 'CANCELLED') {
        throw ArgumentError('Duplicate Reference / UTR "$referenceNumber" already exists for this site.');
      }
    }
  }

  // ============================================================================
  // FORM 4: SUB-VENDOR PAYMENT ENTRY (vendor_payouts — SEPARATE FROM ADVANCE)
  // ============================================================================

  static Future<VendorPayout> createVendorPayout({
    required SubVendor vendor,
    String? assignmentId,
    required DateTime payoutDate,
    required double amount,
    required String paymentMode,
    String? referenceNumber,
    String? bankName,
    required String paymentPurpose,
    String? remarks,
  }) async {
    await requireAdminRole();
    if (amount <= 0) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }
    final cleanRef = referenceNumber?.trim();
    if (cleanRef != null && cleanRef.isNotEmpty) {
      await _assertNoDuplicateVendorUtr(vendorId: vendor.id, referenceNumber: cleanRef);
    }

    final payout = VendorPayout(
      id: '',
      vendorId: vendor.id,
      assignmentId: assignmentId,
      payoutDate: payoutDate,
      amount: SubVendorFinancialEngine.round2(amount),
      paymentMode: paymentMode,
      referenceNumber: cleanRef,
      bankName: bankName?.trim(),
      paymentPurpose: paymentPurpose.trim().isEmpty ? 'Site Work Payout' : paymentPurpose.trim(),
      remarks: remarks?.trim(),
      status: 'Paid',
      createdBy: SupabaseService.currentUser?.id,
    );

    final client = _client!;
    final payload = payout.toJson()..remove('id');

    Map<String, dynamic> inserted;
    try {
      final res = await client.from('vendor_payouts').insert(payload).select().single();
      inserted = Map<String, dynamic>.from(res);
    } catch (e) {
      if (e.toString().contains('column')) {
        final fallback = Map<String, dynamic>.from(payload)..remove('payment_purpose');
        fallback['remarks'] = '[${payout.paymentPurpose}] ${payout.remarks ?? ''}'.trim();
        final res = await client.from('vendor_payouts').insert(fallback).select().single();
        inserted = Map<String, dynamic>.from(res);
      } else {
        rethrow;
      }
    }

    final saved = VendorPayout.fromJson(inserted);
    await _insertAuditLog(
      vendorId: vendor.id,
      entityType: 'VENDOR_PAYOUT',
      entityId: saved.id,
      referenceNumber: saved.referenceNumber,
      action: 'CREATE',
      reason: 'Sub-Vendor payment (${payout.paymentPurpose}) recorded',
      newValues: saved.toJson(),
    );
    return saved;
  }

  static Future<VendorPayout> updateVendorPayout({
    required VendorPayout existing,
    String? assignmentId,
    required DateTime payoutDate,
    required double amount,
    required String paymentMode,
    String? referenceNumber,
    String? bankName,
    required String paymentPurpose,
    String? remarks,
    required String editReason,
  }) async {
    await requireAdminRole();
    if (existing.isCancelled) {
      throw StateError('Cannot edit a Cancelled Sub-Vendor payment.');
    }
    if (editReason.trim().isEmpty) {
      throw ArgumentError('Edit reason is required.');
    }
    if (amount <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    final cleanRef = referenceNumber?.trim();
    if (cleanRef != null && cleanRef.isNotEmpty) {
      await _assertNoDuplicateVendorUtr(
        vendorId: existing.vendorId,
        referenceNumber: cleanRef,
        excludeId: existing.id,
      );
    }

    final updated = existing.copyWith(
      assignmentId: assignmentId,
      payoutDate: payoutDate,
      amount: SubVendorFinancialEngine.round2(amount),
      paymentMode: paymentMode,
      referenceNumber: cleanRef,
      bankName: bankName?.trim(),
      paymentPurpose: paymentPurpose.trim(),
      remarks: remarks?.trim(),
      editReason: editReason.trim(),
      editedAt: DateTime.now(),
      editedBy: SupabaseService.currentUser?.id,
    );

    final client = _client!;
    final body = {
      'assignment_id': assignmentId,
      'payout_date': updated.payoutDate.toIso8601String().split('T').first,
      'amount': updated.amount,
      'payment_mode': updated.paymentMode,
      'reference_number': updated.referenceNumber,
      'bank_name': updated.bankName,
      'payment_purpose': updated.paymentPurpose,
      'remarks': updated.remarks,
      'edit_reason': updated.editReason,
      'edited_at': DateTime.now().toUtc().toIso8601String(),
      'edited_by': SupabaseService.currentUser?.id,
    };

    try {
      await client.from('vendor_payouts').update(body).eq('id', existing.id);
    } catch (e) {
      if (e.toString().contains('column')) {
        body
          ..remove('payment_purpose')
          ..remove('edit_reason')
          ..remove('edited_at')
          ..remove('edited_by');
        await client.from('vendor_payouts').update(body).eq('id', existing.id);
      } else {
        rethrow;
      }
    }

    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'VENDOR_PAYOUT',
      entityId: existing.id,
      referenceNumber: updated.referenceNumber,
      action: 'UPDATE',
      reason: editReason.trim(),
      previousValues: existing.toJson(),
      newValues: updated.toJson(),
    );
    return updated;
  }

  static Future<void> softCancelVendorPayout({
    required VendorPayout existing,
    required String reason,
  }) async {
    await requireAdminRole();
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Cancellation reason is required.');
    }
    if (existing.isCancelled) {
      throw StateError('Payment entry is already cancelled.');
    }
    final client = _client!;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    try {
      await client.from('vendor_payouts').update({
        'status': 'Cancelled',
        'cancellation_reason': trimmed,
        'cancelled_at': nowIso,
        'cancelled_by': SupabaseService.currentUser?.id,
        'remarks': '${existing.remarks ?? ''} [Cancelled: $trimmed]'.trim(),
      }).eq('id', existing.id);
    } catch (e) {
      if (e.toString().contains('column') || e.toString().contains('vendor_payouts_status_check')) {
        await client.from('vendor_payouts').update({
          'status': 'Rejected',
          'remarks': '${existing.remarks ?? ''} [Cancelled: $trimmed]'.trim(),
        }).eq('id', existing.id);
      } else {
        rethrow;
      }
    }

    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'VENDOR_PAYOUT',
      entityId: existing.id,
      referenceNumber: existing.referenceNumber,
      action: 'CANCEL',
      reason: trimmed,
      previousValues: existing.toJson(),
      newValues: {'status': 'Cancelled', 'cancellation_reason': trimmed},
    );
  }

  static Future<void> _assertNoDuplicateVendorUtr({
    required String vendorId,
    required String referenceNumber,
    String? excludeId,
  }) async {
    final client = _client;
    if (client == null) return;
    final clean = referenceNumber.trim();
    if (clean.isEmpty || clean == '-') return;

    final payouts = await client
        .from('vendor_payouts')
        .select('id, status')
        .eq('vendor_id', vendorId)
        .ilike('reference_number', clean);
    for (final p in (payouts as List<dynamic>)) {
      final map = Map<String, dynamic>.from(p as Map);
      if (excludeId != null && map['id']?.toString() == excludeId) continue;
      final st = (map['status'] ?? 'Paid').toString().toUpperCase();
      if (st != 'CANCELLED' && st != 'REJECTED') {
        throw ArgumentError('Duplicate Reference / UTR "$clean" already exists in Sub-Vendor Payments.');
      }
    }

    final ledger = await client
        .from('sub_vendor_account_ledger')
        .select('id, reference_id')
        .eq('vendor_id', vendorId)
        .eq('status', 'Active')
        .ilike('reference_number', clean);
    for (final row in (ledger as List<dynamic>)) {
      final map = Map<String, dynamic>.from(row as Map);
      final rowId = map['id']?.toString() ?? '';
      final refId = map['reference_id']?.toString();
      if (excludeId != null && (rowId == excludeId || refId == excludeId || rowId == 'vp_$excludeId')) {
        continue;
      }
      throw ArgumentError('Duplicate Reference / UTR "$clean" already exists in Sub-Vendor Ledger.');
    }
  }

  // ============================================================================
  // FORM 5: SITE ASSIGNMENT ENTRY (ASSIGN / REASSIGN / EDIT / SOFT-CANCEL)
  // ============================================================================

  static Future<VendorSiteAssignment> assignOrReassignSite({
    required SubVendor vendor,
    required ConsumerSiteOption customer,
    required DateTime assignedDate,
    required double siteCapacityKw,
    required double ratePerKw,
    double otherExpenses = 0.0,
    String? remarks,
    bool allowReassign = false,
    required List<VendorSiteAssignment> allAssignments,
  }) async {
    await requireAdminRole();
    if (siteCapacityKw <= 0) {
      throw ArgumentError('Site capacity must be greater than 0 kW.');
    }
    if (ratePerKw < 0) {
      throw ArgumentError('Rate per kW cannot be negative.');
    }

    final check = classifySiteAssignment(
      vendorId: vendor.id,
      customerId: customer.id,
      allAssignments: allAssignments,
    );
    if (check.kind == SiteAssignmentCheckKind.duplicateSameVendor) {
      throw StateError('Site "${customer.displayLabel}" is already actively assigned to ${vendor.name}.');
    }
    if (check.kind == SiteAssignmentCheckKind.reassignOtherVendor && !allowReassign) {
      throw StateError(
        'Site "${customer.displayLabel}" is currently assigned to ${check.conflictingAssignment?.vendorName ?? 'another Sub-Vendor'}. '
        'Confirm reassignment to proceed.',
      );
    }

    final client = _client!;
    final dateStr = SubVendorFinancialEngine.normalizeDate(assignedDate).toIso8601String().split('T').first;
    final charges = SubVendorFinancialEngine.round2(siteCapacityKw * ratePerKw);

    try {
      final rpcRes = await client.rpc('admin_assign_or_reassign_site', params: {
        'p_vendor_id': vendor.id,
        'p_customer_id': customer.id,
        'p_assigned_date': dateStr,
        'p_site_capacity_kw': siteCapacityKw,
        'p_rate_per_kw': ratePerKw,
        'p_other_expenses': otherExpenses,
        'p_remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
        'p_allow_reassign': allowReassign,
      });
      final newId = (rpcRes as Map)['id']?.toString();
      if (newId != null && newId.isNotEmpty) {
        final refreshed = await fetchAllAssignments(vendorId: vendor.id);
        final match = refreshed.where((a) => a.id == newId).firstOrNull;
        if (match != null) return match;
      }
    } catch (rpcErr) {
      final msg = rpcErr.toString();
      if (!msg.contains('PGRST202') && !msg.contains('Could not find the function')) {
        rethrow;
      }
      // Graceful fallback if Migration 061 RPC is not yet deployed remotely
      if (check.kind == SiteAssignmentCheckKind.reassignOtherVendor && check.conflictingAssignment != null) {
        final old = check.conflictingAssignment!;
        await client.from('vendor_site_assignments').update({
          'status': 'Cancelled',
          'notes': '${old.notes ?? ''}\n[Reassigned to ${vendor.name} on $dateStr: ${remarks?.trim() ?? 'Admin Reassign'}]'.trim(),
          'updated_by': SupabaseService.currentUser?.id,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', old.id);

        await _insertAuditLog(
          vendorId: old.vendorId,
          entityType: 'SITE_ASSIGNMENT',
          entityId: old.id,
          referenceNumber: customer.consumerNo,
          action: 'CANCEL',
          reason: remarks?.trim().isNotEmpty == true ? remarks!.trim() : 'Reassigned to ${vendor.name}',
          previousValues: {'vendor_id': old.vendorId, 'vendor_name': old.vendorName, 'status': old.status},
          newValues: {'new_vendor_id': vendor.id, 'new_vendor_name': vendor.name, 'status': 'Cancelled'},
        );
      }

      final existingSameCancelledRows = await client
          .from('vendor_site_assignments')
          .select('id')
          .eq('vendor_id', vendor.id)
          .eq('customer_id', customer.id)
          .limit(1);
      final existingSameCancelled = (existingSameCancelledRows as List<dynamic>).isNotEmpty
          ? Map<String, dynamic>.from(existingSameCancelledRows.first as Map)
          : null;

      final rowData = {
        'assigned_date': dateStr,
        'site_capacity_kw': siteCapacityKw,
        'rate_per_kw': ratePerKw,
        'vendor_charges': charges,
        'other_expenses': otherExpenses,
        'total_customer_site_amount': customer.totalAmount,
        'payment_type': customer.loanRequired.toLowerCase() == 'yes'
            ? 'Bank Loan Customer'
            : 'Cash Customer',
        'completion_date': null,
        'financial_approved': false,
        'settlement_approved': false,
        'status': 'Assigned',
        'notes': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
        'updated_by': SupabaseService.currentUser?.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

      String savedId;
      if (existingSameCancelled != null) {
        savedId = existingSameCancelled['id'].toString();
        await client.from('vendor_site_assignments').update(rowData).eq('id', savedId);
      } else {
        rowData['vendor_id'] = vendor.id;
        rowData['customer_id'] = customer.id;
        rowData['created_by'] = SupabaseService.currentUser?.id;
        final ins = await client.from('vendor_site_assignments').insert(rowData).select().single();
        savedId = ins['id'].toString();
      }

      await _insertAuditLog(
        vendorId: vendor.id,
        entityType: 'SITE_ASSIGNMENT',
        entityId: savedId,
        referenceNumber: customer.consumerNo,
        action: check.kind == SiteAssignmentCheckKind.reassignOtherVendor ? 'UPDATE' : 'CREATE',
        reason: remarks?.trim().isNotEmpty == true ? remarks!.trim() : 'Assigned by Admin',
        newValues: rowData,
      );
    }

    final updatedList = await fetchAllAssignments(vendorId: vendor.id);
    return updatedList.firstWhere(
      (a) => a.customerId == customer.id,
      orElse: () => VendorSiteAssignment(
        id: '',
        vendorId: vendor.id,
        customerId: customer.id,
        assignedDate: assignedDate,
        siteCapacityKw: siteCapacityKw,
        ratePerKw: ratePerKw,
        vendorCharges: charges,
        otherExpenses: otherExpenses,
        notes: remarks,
        consumerNo: customer.consumerNo,
        customerName: customer.name,
        vendorName: vendor.name,
      ),
    );
  }

  static Future<void> updateSiteAssignment({
    required VendorSiteAssignment existing,
    required DateTime assignedDate,
    required double siteCapacityKw,
    required double ratePerKw,
    double otherExpenses = 0.0,
    String? notes,
    required String editReason,
  }) async {
    await requireAdminRole();
    if (editReason.trim().isEmpty) {
      throw ArgumentError('Edit reason is required.');
    }
    if (siteCapacityKw <= 0) {
      throw ArgumentError('Site capacity must be greater than 0 kW.');
    }
    final client = _client!;
    final charges = SubVendorFinancialEngine.round2(siteCapacityKw * ratePerKw);
    final updateData = {
      'assigned_date': SubVendorFinancialEngine.normalizeDate(assignedDate).toIso8601String().split('T').first,
      'site_capacity_kw': siteCapacityKw,
      'rate_per_kw': ratePerKw,
      'vendor_charges': charges,
      'other_expenses': otherExpenses,
      'notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      'updated_by': SupabaseService.currentUser?.id,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    await client.from('vendor_site_assignments').update(updateData).eq('id', existing.id);
    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'SITE_ASSIGNMENT',
      entityId: existing.id,
      referenceNumber: existing.consumerNo,
      action: 'UPDATE',
      reason: editReason.trim(),
      previousValues: {
        'assigned_date': existing.assignedDate.toIso8601String().split('T').first,
        'site_capacity_kw': existing.siteCapacityKw,
        'rate_per_kw': existing.ratePerKw,
        'vendor_charges': existing.vendorCharges,
      },
      newValues: updateData,
    );
  }

  static Future<void> softCancelSiteAssignment({
    required VendorSiteAssignment existing,
    required String reason,
  }) async {
    await requireAdminRole();
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Cancellation reason is required.');
    }
    final client = _client!;
    await client.from('vendor_site_assignments').update({
      'status': 'Cancelled',
      'notes': '${existing.notes ?? ''}\n[Cancelled by Admin: $trimmed]'.trim(),
      'updated_by': SupabaseService.currentUser?.id,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', existing.id);

    await _insertAuditLog(
      vendorId: existing.vendorId,
      entityType: 'SITE_ASSIGNMENT',
      entityId: existing.id,
      referenceNumber: existing.consumerNo,
      action: 'CANCEL',
      reason: trimmed,
      previousValues: {'status': existing.status, 'vendor_id': existing.vendorId},
      newValues: {'status': 'Cancelled', 'reason': trimmed},
    );
  }

  // ============================================================================
  // FORM 6: ADVANCE / DEPOSIT ENTRY (SEPARATE ADVANCE LEDGER ONLY)
  // ============================================================================

  static Future<SubVendorAccountLedgerEntry> createAdvanceEntry({
    required SubVendor vendor,
    required DateTime transactionDate,
    required String transactionType, // 'ADVANCE_GIVEN' or 'ADVANCE_REFUND'
    required double amount,
    required String paymentMode,
    String? referenceNumber,
    String? remarks,
  }) async {
    await requireAdminRole();
    final normType = transactionType.toUpperCase();
    if (normType != 'ADVANCE_GIVEN' && normType != 'ADVANCE_REFUND') {
      throw ArgumentError('Advance Ledger only accepts Advance Given or Advance/Deposit Refund Received.');
    }
    final normAmt = SubVendorFinancialEngine.round2(amount);
    if (normAmt <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }

    final cleanRef = (referenceNumber ?? '').trim().isEmpty ? '-' : referenceNumber!.trim();
    final client = _client!;
    if (cleanRef != '-' && cleanRef.toUpperCase() != 'N/A') {
      final dup = await client
          .from('sub_vendor_account_ledger')
          .select('id')
          .eq('vendor_id', vendor.id)
          .eq('transaction_type', normType)
          .eq('status', 'Active')
          .ilike('reference_number', cleanRef);
      if ((dup as List<dynamic>).isNotEmpty) {
        throw ArgumentError('Duplicate Reference / UTR "$cleanRef" already exists in Advance Ledger.');
      }
    }

    final dateStr = SubVendorFinancialEngine.normalizeDate(transactionDate).toIso8601String().split('T').first;
    final particulars = normType == 'ADVANCE_GIVEN'
        ? 'Advance / Deposit Given to Sub-Vendor'
        : 'Advance / Deposit Refund Received from Sub-Vendor';

    final res = await client.rpc('record_sub_vendor_ledger_entry', params: {
      'p_vendor_id': vendor.id,
      'p_transaction_date': dateStr,
      'p_transaction_type': normType,
      'p_amount': normAmt,
      'p_reference_number': cleanRef,
      'p_payment_mode': paymentMode,
      'p_particulars': particulars,
      'p_remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
      'p_reference_id': null,
      'p_created_by': SupabaseService.currentUser?.id,
    });

    final id = (res is Map ? res['id'] : null)?.toString() ?? '';
    return SubVendorAccountLedgerEntry(
      id: id,
      vendorId: vendor.id,
      vendorName: vendor.name,
      transactionDate: transactionDate,
      transactionType: normType,
      category: 'ADVANCE',
      creditAmount: normType == 'ADVANCE_REFUND' ? normAmt : 0.0,
      debitAmount: normType == 'ADVANCE_GIVEN' ? normAmt : 0.0,
      referenceNumber: cleanRef,
      paymentMode: paymentMode,
      particulars: particulars,
      remarks: remarks?.trim(),
      status: 'Active',
      createdAt: DateTime.now(),
      createdBy: SupabaseService.currentUser?.id,
    );
  }

  static Future<void> updateAdvanceEntry({
    required SubVendorAccountLedgerEntry existing,
    required DateTime transactionDate,
    required String transactionType,
    required double amount,
    required String paymentMode,
    String? referenceNumber,
    String? remarks,
    required String editReason,
  }) async {
    await requireAdminRole();
    if (existing.isCancelled) {
      throw StateError('Cannot edit a Cancelled Advance entry.');
    }
    if (editReason.trim().isEmpty) {
      throw ArgumentError('Edit reason is required.');
    }
    final normType = transactionType.toUpperCase();
    if (normType != 'ADVANCE_GIVEN' && normType != 'ADVANCE_REFUND') {
      throw ArgumentError('Invalid Advance transaction type.');
    }
    final normAmt = SubVendorFinancialEngine.round2(amount);
    if (normAmt <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    final cleanRef = (referenceNumber ?? '').trim().isEmpty ? existing.referenceNumber : referenceNumber!.trim();
    final client = _client!;
    if (cleanRef.isNotEmpty && cleanRef != '-' && cleanRef.toUpperCase() != 'ADV-REF') {
      final dup = await client
          .from('sub_vendor_account_ledger')
          .select('id')
          .eq('vendor_id', existing.vendorId)
          .eq('status', 'Active')
          .ilike('reference_number', cleanRef)
          .neq('id', existing.id);
      if ((dup as List<dynamic>).isNotEmpty) {
        throw ArgumentError('Duplicate Reference / UTR "$cleanRef" already exists.');
      }
    }
    final dateStr = SubVendorFinancialEngine.normalizeDate(transactionDate).toIso8601String().split('T').first;
    final particulars = normType == 'ADVANCE_GIVEN'
        ? 'Advance / Deposit Given to Sub-Vendor'
        : 'Advance / Deposit Refund Received from Sub-Vendor';
    await client.rpc('update_sub_vendor_ledger_entry', params: {
      'p_entry_id': existing.id,
      'p_transaction_date': dateStr,
      'p_transaction_type': normType,
      'p_amount': normAmt,
      'p_reference_number': cleanRef,
      'p_payment_mode': paymentMode,
      'p_particulars': particulars,
      'p_remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
      'p_edit_reason': editReason.trim(),
      'p_updated_by': SupabaseService.currentUser?.id,
    });
  }

  static Future<void> softCancelAdvanceEntry({
    required SubVendorAccountLedgerEntry existing,
    required String reason,
  }) async {
    await requireAdminRole();
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Cancellation reason is required.');
    }
    if (existing.isCancelled) {
      throw StateError('Advance entry is already cancelled.');
    }
    final client = _client!;
    await client.rpc('cancel_sub_vendor_ledger_entry', params: {
      'p_entry_id': existing.id,
      'p_reason': trimmed,
      'p_cancelled_by': SupabaseService.currentUser?.id,
    });
  }

  // ============================================================================
  // SHARED AUDIT HELPER
  // ============================================================================

  static Future<void> _insertAuditLog({
    required String vendorId,
    required String entityType,
    required String entityId,
    String? referenceNumber,
    required String action,
    required String reason,
    Map<String, dynamic>? previousValues,
    required Map<String, dynamic> newValues,
  }) async {
    final client = _client;
    if (client == null || entityId.trim().isEmpty) return;
    try {
      await client.from('sub_vendor_transaction_audit').insert({
        'vendor_id': vendorId,
        'entity_type': entityType,
        'entity_id': entityId,
        if (referenceNumber != null && referenceNumber.trim().isNotEmpty) 'reference_number': referenceNumber.trim(),
        'action': action,
        'reason': reason,
        if (previousValues != null) 'previous_values': previousValues,
        'new_values': newValues,
        'performed_by': SupabaseService.currentUser?.id,
      });
    } catch (e) {
      debugPrint('Notice: _insertAuditLog($entityType/$action): $e');
    }
  }
}
