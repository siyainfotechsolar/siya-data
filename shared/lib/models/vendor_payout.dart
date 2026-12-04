/// Represents a payment or payout disbursement made to a Sub-Vendor.
class VendorPayout {
  final String id;
  final String vendorId;
  final String? assignmentId;
  final DateTime payoutDate;
  final double amount;
  final String paymentMode; // 'Bank Transfer', 'NEFT/RTGS', 'UPI', 'Cheque', 'Cash'
  final String? referenceNumber;
  final String? bankName;
  final String? remarks;
  final String status; // 'Pending', 'Approved', 'Paid', 'Rejected', 'Cancelled'
  final String? paymentPurpose;
  final String? editReason;
  final DateTime? editedAt;
  final String? editedBy;
  final String? cancellationReason;
  final DateTime? cancelledAt;
  final String? cancelledBy;
  final DateTime? createdAt;
  final String? createdBy;

  // Joined metadata for UI convenience
  final String? siteConsumerNo;
  final String? customerName;
  final String? vendorName;

  const VendorPayout({
    required this.id,
    required this.vendorId,
    this.assignmentId,
    required this.payoutDate,
    required this.amount,
    this.paymentMode = 'Bank Transfer',
    this.referenceNumber,
    this.bankName,
    this.remarks,
    this.status = 'Paid',
    this.paymentPurpose,
    this.editReason,
    this.editedAt,
    this.editedBy,
    this.cancellationReason,
    this.cancelledAt,
    this.cancelledBy,
    this.createdAt,
    this.createdBy,
    this.siteConsumerNo,
    this.customerName,
    this.vendorName,
  });

  bool get isCancelled =>
      status.toUpperCase() == 'CANCELLED' || status.toUpperCase() == 'REJECTED';

  factory VendorPayout.fromJson(Map<String, dynamic> json) {
    final vendorMap = json['sub_vendors'] is Map ? Map<String, dynamic>.from(json['sub_vendors'] as Map) : null;
    return VendorPayout(
      id: json['id'] as String? ?? '',
      vendorId: json['vendor_id'] as String? ?? '',
      assignmentId: json['assignment_id'] as String?,
      payoutDate: json['payout_date'] != null
          ? DateTime.tryParse(json['payout_date'] as String) ?? DateTime.now()
          : DateTime.now(),
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMode: json['payment_mode'] as String? ?? 'Bank Transfer',
      referenceNumber: json['reference_number'] as String?,
      bankName: json['bank_name'] as String?,
      remarks: json['remarks'] as String?,
      status: json['status'] as String? ?? 'Paid',
      paymentPurpose: json['payment_purpose'] as String?,
      editReason: json['edit_reason'] as String?,
      editedAt: json['edited_at'] != null ? DateTime.tryParse(json['edited_at'] as String) : null,
      editedBy: json['edited_by'] as String?,
      cancellationReason: json['cancellation_reason'] as String?,
      cancelledAt: json['cancelled_at'] != null ? DateTime.tryParse(json['cancelled_at'] as String) : null,
      cancelledBy: json['cancelled_by'] as String?,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'] as String) : null,
      createdBy: json['created_by'] as String?,
      siteConsumerNo: json['consumer_no'] as String?,
      customerName: json['customer_name'] as String?,
      vendorName: (json['vendor_name'] ?? vendorMap?['name'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id.isNotEmpty) 'id': id,
      'vendor_id': vendorId,
      if (assignmentId != null) 'assignment_id': assignmentId,
      'payout_date': payoutDate.toIso8601String().split('T').first,
      'amount': amount,
      'payment_mode': paymentMode,
      if (referenceNumber != null) 'reference_number': referenceNumber,
      if (bankName != null) 'bank_name': bankName,
      if (remarks != null) 'remarks': remarks,
      'status': status,
      if (paymentPurpose != null && paymentPurpose!.trim().isNotEmpty) 'payment_purpose': paymentPurpose!.trim(),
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

  VendorPayout copyWith({
    String? id,
    String? vendorId,
    String? assignmentId,
    DateTime? payoutDate,
    double? amount,
    String? paymentMode,
    String? referenceNumber,
    String? bankName,
    String? remarks,
    String? status,
    String? paymentPurpose,
    String? editReason,
    DateTime? editedAt,
    String? editedBy,
    String? cancellationReason,
    DateTime? cancelledAt,
    String? cancelledBy,
    String? siteConsumerNo,
    String? customerName,
    String? vendorName,
  }) {
    return VendorPayout(
      id: id ?? this.id,
      vendorId: vendorId ?? this.vendorId,
      assignmentId: assignmentId ?? this.assignmentId,
      payoutDate: payoutDate ?? this.payoutDate,
      amount: amount ?? this.amount,
      paymentMode: paymentMode ?? this.paymentMode,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      bankName: bankName ?? this.bankName,
      remarks: remarks ?? this.remarks,
      status: status ?? this.status,
      paymentPurpose: paymentPurpose ?? this.paymentPurpose,
      editReason: editReason ?? this.editReason,
      editedAt: editedAt ?? this.editedAt,
      editedBy: editedBy ?? this.editedBy,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      cancelledBy: cancelledBy ?? this.cancelledBy,
      createdAt: createdAt,
      createdBy: createdBy,
      siteConsumerNo: siteConsumerNo ?? this.siteConsumerNo,
      customerName: customerName ?? this.customerName,
      vendorName: vendorName ?? this.vendorName,
    );
  }
}

