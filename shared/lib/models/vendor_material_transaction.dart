import '../services/sub_vendor_financial_engine.dart';

/// Represents an actual material issue or return for a sub-vendor site.
class VendorMaterialTransaction {
  final String id;
  final String assignmentId;
  final String vendorId;
  final String customerId;
  final String transactionType; // 'ISSUE', 'RETURN'
  final DateTime transactionDate;
  final String itemName;
  final String itemCategory; // 'SOLAR_PANEL', 'INVERTER', 'BOS', 'OTHER'
  final double gstRate; // 5.0% for Panels & Inverters, 18.0% for BOS
  final double quantity;
  final String unit; // 'Nos', 'Sets', 'Mtrs', 'Kg'
  final double unitRate; // Actual purchase rate per unit (excl. GST)
  final double taxableAmount; // quantity * unitRate
  final double gstAmount; // taxableAmount * (gstRate / 100)
  final double totalAmount; // taxableAmount + gstAmount
  final String? challanNumber;
  final String? serialNumbers;
  final String? remarks;
  final String? supplierName;
  final String? invoiceNumber;
  final bool isItcEligible;
  final String? customerName;
  final String? consumerNo;
  final String? outwardId;
  final String? outwardNumber;
  final String entryKind; // 'ISSUE', 'RECEIPT_ACK', 'PHYSICAL_RETURN'
  final String materialCondition; // 'Good', 'Partially Damaged', 'Damaged / Scrap', 'Short Received'
  final String status; // 'Active', 'Cancelled'
  final String? editReason;
  final DateTime? editedAt;
  final String? editedBy;
  final String? cancellationReason;
  final DateTime? cancelledAt;
  final String? cancelledBy;
  final DateTime? createdAt;
  final String? createdBy;

  const VendorMaterialTransaction({
    required this.id,
    required this.assignmentId,
    required this.vendorId,
    required this.customerId,
    required this.transactionType,
    required this.transactionDate,
    required this.itemName,
    required this.itemCategory,
    this.gstRate = 5.0,
    required this.quantity,
    this.unit = 'Nos',
    required this.unitRate,
    required this.taxableAmount,
    required this.gstAmount,
    required this.totalAmount,
    this.challanNumber,
    this.serialNumbers,
    this.remarks,
    this.supplierName,
    this.invoiceNumber,
    this.isItcEligible = true,
    this.customerName,
    this.consumerNo,
    this.outwardId,
    this.outwardNumber,
    this.entryKind = 'ISSUE',
    this.materialCondition = 'Good',
    this.status = 'Active',
    this.editReason,
    this.editedAt,
    this.editedBy,
    this.cancellationReason,
    this.cancelledAt,
    this.cancelledBy,
    this.createdAt,
    this.createdBy,
  });

  bool get isIssue => transactionType.toUpperCase() == 'ISSUE' && entryKind.toUpperCase() != 'RECEIPT_ACK';
  bool get isReturn => transactionType.toUpperCase() == 'RETURN' || entryKind.toUpperCase() == 'PHYSICAL_RETURN';
  bool get isReceiptAck => entryKind.toUpperCase() == 'RECEIPT_ACK' || transactionType.toUpperCase() == 'RECEIPT';
  bool get isActive => status.toUpperCase() != 'CANCELLED';
  bool get isCancelled => status.toUpperCase() == 'CANCELLED';

  double get signedTaxable => !isActive || isReceiptAck ? 0.0 : (isReturn ? -taxableAmount : taxableAmount);
  double get signedGst => !isActive || isReceiptAck ? 0.0 : (isReturn ? -gstAmount : gstAmount);
  double get signedTotal => !isActive || isReceiptAck ? 0.0 : (isReturn ? -totalAmount : totalAmount);
  double get signedItcEligible => isItcEligible && isActive && !isReceiptAck ? (isReturn ? -gstAmount : gstAmount) : 0.0;
  double get signedItcIneligible => !isItcEligible && isActive && !isReceiptAck ? (isReturn ? -gstAmount : gstAmount) : 0.0;

  factory VendorMaterialTransaction.create({
    required String assignmentId,
    required String vendorId,
    required String customerId,
    required String transactionType,
    DateTime? transactionDate,
    required String itemName,
    required String itemCategory,
    double? gstRate,
    required double quantity,
    String unit = 'Nos',
    required double unitRate,
    String? challanNumber,
    String? serialNumbers,
    String? remarks,
    String? supplierName,
    String? invoiceNumber,
    bool isItcEligible = true,
    String? outwardId,
    String? outwardNumber,
    String? entryKind,
    String materialCondition = 'Good',
    String status = 'Active',
    String? createdBy,
  }) {
    final effectiveGst = gstRate ??
        ((itemCategory == 'SOLAR_PANEL' || itemCategory == 'INVERTER') ? 5.0 : 18.0);
    final normKind = (entryKind ??
            (transactionType.toUpperCase() == 'RETURN'
                ? 'PHYSICAL_RETURN'
                : (transactionType.toUpperCase() == 'RECEIPT' ? 'RECEIPT_ACK' : 'ISSUE')))
        .toUpperCase();
    final taxable = normKind == 'RECEIPT_ACK' ? 0.0 : SubVendorFinancialEngine.round2(quantity * unitRate);
    final gst = normKind == 'RECEIPT_ACK' ? 0.0 : SubVendorFinancialEngine.round2(taxable * (effectiveGst / 100.0));
    final total = normKind == 'RECEIPT_ACK' ? 0.0 : SubVendorFinancialEngine.round2(taxable + gst);

    return VendorMaterialTransaction(
      id: '',
      assignmentId: assignmentId,
      vendorId: vendorId,
      customerId: customerId,
      transactionType: transactionType.toUpperCase(),
      transactionDate: transactionDate ?? DateTime.now(),
      itemName: itemName,
      itemCategory: itemCategory,
      gstRate: effectiveGst,
      quantity: quantity,
      unit: unit,
      unitRate: unitRate,
      taxableAmount: taxable,
      gstAmount: gst,
      totalAmount: total,
      challanNumber: challanNumber,
      serialNumbers: serialNumbers,
      remarks: remarks,
      supplierName: supplierName?.trim(),
      invoiceNumber: invoiceNumber?.trim(),
      isItcEligible: isItcEligible,
      outwardId: outwardId,
      outwardNumber: outwardNumber,
      entryKind: normKind,
      materialCondition: materialCondition,
      status: status,
      createdBy: createdBy,
    );
  }

  factory VendorMaterialTransaction.fromJson(Map<String, dynamic> json) {
    final cust = json['customer'] is Map ? Map<String, dynamic>.from(json['customer'] as Map) : null;
    final rawType = (json['transaction_type'] as String? ?? 'ISSUE').toUpperCase();
    final remarksStr = json['remarks'] as String?;
    final inferredKind = (json['entry_kind'] as String?)?.toUpperCase() ??
        (rawType == 'RETURN'
            ? 'PHYSICAL_RETURN'
            : ((rawType == 'RECEIPT' || (remarksStr != null && remarksStr.contains('[RECEIPT_ACK]')))
                ? 'RECEIPT_ACK'
                : 'ISSUE'));
    return VendorMaterialTransaction(
      id: json['id'] as String? ?? '',
      assignmentId: json['assignment_id'] as String? ?? '',
      vendorId: json['vendor_id'] as String? ?? '',
      customerId: json['customer_id'] as String? ?? '',
      transactionType: rawType,
      transactionDate: json['transaction_date'] != null
          ? DateTime.tryParse(json['transaction_date'] as String) ?? DateTime.now()
          : DateTime.now(),
      itemName: json['item_name'] as String? ?? '',
      itemCategory: json['item_category'] as String? ?? 'BOS',
      gstRate: (json['gst_rate'] as num?)?.toDouble() ?? 5.0,
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0.0,
      unit: json['unit'] as String? ?? 'Nos',
      unitRate: (json['unit_rate'] as num?)?.toDouble() ?? 0.0,
      taxableAmount: (json['taxable_amount'] as num?)?.toDouble() ?? 0.0,
      gstAmount: (json['gst_amount'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
      challanNumber: json['challan_number'] as String?,
      serialNumbers: json['serial_numbers'] as String?,
      remarks: remarksStr,
      supplierName: json['supplier_name'] as String?,
      invoiceNumber: json['invoice_number'] as String?,
      isItcEligible: json['is_itc_eligible'] as bool? ?? true,
      customerName: (json['customer_name'] ?? cust?['name'] ?? cust?['customer_name'])?.toString(),
      consumerNo: (json['consumer_no'] ?? json['consumer_number'] ?? cust?['consumer_no'] ?? cust?['consumer_number'])?.toString(),
      outwardId: json['outward_id'] as String?,
      outwardNumber: json['outward_number'] as String?,
      entryKind: inferredKind,
      materialCondition: json['material_condition'] as String? ?? 'Good',
      status: json['status'] as String? ?? 'Active',
      editReason: json['edit_reason'] as String?,
      editedAt: json['edited_at'] != null ? DateTime.tryParse(json['edited_at'] as String) : null,
      editedBy: json['edited_by'] as String?,
      cancellationReason: json['cancellation_reason'] as String?,
      cancelledAt: json['cancelled_at'] != null ? DateTime.tryParse(json['cancelled_at'] as String) : null,
      cancelledBy: json['cancelled_by'] as String?,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'] as String) : null,
      createdBy: json['created_by'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id.isNotEmpty) 'id': id,
      'assignment_id': assignmentId,
      'vendor_id': vendorId,
      'customer_id': customerId,
      'transaction_type': transactionType,
      'transaction_date': transactionDate.toIso8601String().split('T').first,
      'item_name': itemName,
      'item_category': itemCategory,
      'gst_rate': gstRate,
      'quantity': quantity,
      'unit': unit,
      'unit_rate': unitRate,
      'taxable_amount': taxableAmount,
      'gst_amount': gstAmount,
      'total_amount': totalAmount,
      if (challanNumber != null) 'challan_number': challanNumber,
      if (serialNumbers != null) 'serial_numbers': serialNumbers,
      if (remarks != null) 'remarks': remarks,
      if (supplierName != null && supplierName!.isNotEmpty) 'supplier_name': supplierName,
      if (invoiceNumber != null && invoiceNumber!.isNotEmpty) 'invoice_number': invoiceNumber,
      'is_itc_eligible': isItcEligible,
      if (outwardId != null) 'outward_id': outwardId,
      if (outwardNumber != null) 'outward_number': outwardNumber,
      'entry_kind': entryKind,
      'material_condition': materialCondition,
      'status': status,
      if (editReason != null) 'edit_reason': editReason,
      if (editedAt != null) 'edited_at': editedAt!.toIso8601String(),
      if (editedBy != null) 'edited_by': editedBy,
      if (cancellationReason != null) 'cancellation_reason': cancellationReason,
      if (cancelledAt != null) 'cancelled_at': cancelledAt!.toIso8601String(),
      if (cancelledBy != null) 'cancelled_by': cancelledBy,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (createdBy != null) 'created_by': createdBy,
    };
  }

  VendorMaterialTransaction copyWith({
    String? id,
    String? assignmentId,
    String? vendorId,
    String? customerId,
    String? transactionType,
    DateTime? transactionDate,
    String? itemName,
    String? itemCategory,
    double? gstRate,
    double? quantity,
    String? unit,
    double? unitRate,
    double? taxableAmount,
    double? gstAmount,
    double? totalAmount,
    String? challanNumber,
    String? serialNumbers,
    String? remarks,
    String? supplierName,
    String? invoiceNumber,
    bool? isItcEligible,
    String? customerName,
    String? consumerNo,
    String? outwardId,
    String? outwardNumber,
    String? entryKind,
    String? materialCondition,
    String? status,
    String? editReason,
    DateTime? editedAt,
    String? editedBy,
    String? cancellationReason,
    DateTime? cancelledAt,
    String? cancelledBy,
  }) {
    return VendorMaterialTransaction(
      id: id ?? this.id,
      assignmentId: assignmentId ?? this.assignmentId,
      vendorId: vendorId ?? this.vendorId,
      customerId: customerId ?? this.customerId,
      transactionType: transactionType ?? this.transactionType,
      transactionDate: transactionDate ?? this.transactionDate,
      itemName: itemName ?? this.itemName,
      itemCategory: itemCategory ?? this.itemCategory,
      gstRate: gstRate ?? this.gstRate,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      unitRate: unitRate ?? this.unitRate,
      taxableAmount: taxableAmount ?? this.taxableAmount,
      gstAmount: gstAmount ?? this.gstAmount,
      totalAmount: totalAmount ?? this.totalAmount,
      challanNumber: challanNumber ?? this.challanNumber,
      serialNumbers: serialNumbers ?? this.serialNumbers,
      remarks: remarks ?? this.remarks,
      supplierName: supplierName ?? this.supplierName,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      isItcEligible: isItcEligible ?? this.isItcEligible,
      customerName: customerName ?? this.customerName,
      consumerNo: consumerNo ?? this.consumerNo,
      outwardId: outwardId ?? this.outwardId,
      outwardNumber: outwardNumber ?? this.outwardNumber,
      entryKind: entryKind ?? this.entryKind,
      materialCondition: materialCondition ?? this.materialCondition,
      status: status ?? this.status,
      editReason: editReason ?? this.editReason,
      editedAt: editedAt ?? this.editedAt,
      editedBy: editedBy ?? this.editedBy,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      cancelledBy: cancelledBy ?? this.cancelledBy,
      createdAt: createdAt,
      createdBy: createdBy,
    );
  }
}

