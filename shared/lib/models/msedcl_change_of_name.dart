import 'dart:convert';
import 'dart:typed_data';

/// Application workflow status constants
class MsedclApplicationStatus {
  static const String newEntry = 'New Entry';
  static const String docsPending = 'Documents Pending';
  static const String docsCompleted = 'Documents Completed';
  static const String correctionRequired = 'Correction Required';
  static const String submitted = 'Application Submitted';
  static const String msedclProcessing = 'MSEDCL Processing';
  static const String objectionRaised = 'Objection Raised';
  static const String approved = 'Approved';
  static const String rejected = 'Rejected';
  static const String nameChanged = 'Name Changed Successfully';

  static const List<String> all = [
    newEntry,
    docsPending,
    docsCompleted,
    correctionRequired,
    submitted,
    msedclProcessing,
    objectionRaised,
    approved,
    rejected,
    nameChanged,
  ];
}

/// Simplified status buckets shown in Sub Vendor & Office summary filters.
class MsedclSimplifiedStatus {
  static const String pending = 'Pending';
  static const String inProgress = 'In Progress';
  static const String completed = 'Completed';
  static const String rejected = 'Rejected';

  static const List<String> all = [
    pending,
    inProgress,
    completed,
    rejected,
  ];

  static String fromStatus(String status) {
    final s = status.trim().toLowerCase();
    if (s == 'approved' ||
        s == 'name changed' ||
        s == 'name changed successfully' ||
        s == 'completed') {
      return completed;
    }
    if (s == 'rejected') {
      return rejected;
    }
    if (s == 'application submitted' ||
        s == 'submitted to msedcl' ||
        s == 'msedcl processing' ||
        s == 'in progress') {
      return inProgress;
    }
    return pending;
  }

  static bool needsCorrection(String status) {
    final s = status.trim().toLowerCase();
    return s == 'correction required' ||
        s == 'objection raised' ||
        s == 'documents pending';
  }
}

/// Legal Reason for Change of Name options
class MsedclReasonForChange {
  static const String purchaseOfProperty = 'Purchase of Property / Flat / Land';
  static const String inheritance = 'Inheritance / Succession / Legal Heir';
  static const String legalHeir = inheritance;
  static const String giftDeed = 'Gift Deed';
  static const String personalNameChange = 'Personal Name Change / Gazette / Marriage';
  static const String tenantTransfer = 'Transfer to Tenant / Lease (With Owner NOC)';
  static const String tenancyTransfer = tenantTransfer;
  static const String familySettlement = 'Partition Deed / Family Settlement';
  static const String familyPartition = familySettlement;
  static const String companyConversion = 'Firm / Company Merger or Name Change';
  static const String spellingCorrection = 'Typographical / Spelling Correction';
  static const String other = 'Other';

  static const List<String> all = [
    purchaseOfProperty,
    inheritance,
    giftDeed,
    personalNameChange,
    tenantTransfer,
    familySettlement,
    other,
  ];
}

/// Supporting document types for MSEDCL Change of Name (Annexure A)
class MsedclDocumentType {
  static const String electricityBill = 'Latest Electricity Bill';
  static const String occupancyCertificate = 'Occupancy Certificate';
  static const String ownershipProof = 'Ownership Proof (Sale Deed / Index II)';
  static const String extract712 = '7/12 Extract (७/१२ उतारा)';
  static const String form8 = 'Form 8 (ग्रामपंचायत नमुना ८-अ)';
  static const String propertyTaxReceipt = 'Property Tax Receipt (घरपट्टी पावती)';
  static const String leaseAgreement = 'Lease / Rent Agreement (भाडेकरार)';
  static const String successionOrWill = 'Inheritance / Succession / Will / Gift Deed';
  static const String affidavitGazette = 'Affidavit / Gazette Notification';
  static const String ownerNoc = 'Owner NOC (जागा मालकाचे संमतीपत्र)';
  static const String other = 'Other Supporting Documents';
  static const String otherSupportingDocs = other;

  static const List<String> all = [
    electricityBill,
    ownershipProof,
    extract712,
    form8,
    propertyTaxReceipt,
    occupancyCertificate,
    leaseAgreement,
    successionOrWill,
    affidavitGazette,
    ownerNoc,
    other,
  ];
}

/// Supporting document upload / status item
class MsedclDocumentItem {
  final String docType;
  final String status; // Pending, Received, Verified, Correction Required, Not Applicable
  final String? fileName;
  final String? fileUrl;
  final String? fileBytesBase64;
  final String? notes;
  final DateTime? uploadedAt;

  const MsedclDocumentItem({
    required this.docType,
    this.status = 'Pending',
    this.fileName,
    this.fileUrl,
    this.fileBytesBase64,
    this.notes,
    this.uploadedAt,
  });

  Uint8List? get fileBytes {
    if (fileBytesBase64 == null || fileBytesBase64!.trim().isEmpty) return null;
    try {
      return base64Decode(fileBytesBase64!.trim());
    } catch (_) {
      return null;
    }
  }

  bool get isReceived =>
      status == 'Received' || status == 'Verified' || hasFile;
  bool get isPending => status == 'Pending' && !hasFile;
  bool get isNotApplicable => status == 'Not Applicable';
  bool get hasFile =>
      (fileUrl != null && fileUrl!.trim().isNotEmpty) ||
      (fileBytesBase64 != null && fileBytesBase64!.trim().isNotEmpty);

  MsedclDocumentItem copyWith({
    String? docType,
    String? status,
    String? fileName,
    String? fileUrl,
    String? fileBytesBase64,
    String? notes,
    DateTime? uploadedAt,
  }) {
    return MsedclDocumentItem(
      docType: docType ?? this.docType,
      status: status ?? this.status,
      fileName: fileName ?? this.fileName,
      fileUrl: fileUrl ?? this.fileUrl,
      fileBytesBase64: fileBytesBase64 ?? this.fileBytesBase64,
      notes: notes ?? this.notes,
      uploadedAt: uploadedAt ?? this.uploadedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'doc_type': docType,
      'status': status,
      'file_name': fileName,
      if (fileUrl != null) 'file_url': fileUrl,
      'file_bytes_base64': fileBytesBase64,
      'notes': notes,
      'uploaded_at': uploadedAt?.toIso8601String(),
    };
  }

  factory MsedclDocumentItem.fromJson(Map<String, dynamic> json) {
    return MsedclDocumentItem(
      docType: json['doc_type'] as String? ??
          json['docType'] as String? ??
          MsedclDocumentType.otherSupportingDocs,
      status: json['status'] as String? ?? 'Pending',
      fileName: json['file_name'] as String? ?? json['fileName'] as String?,
      fileUrl: json['file_url'] as String? ?? json['fileUrl'] as String?,
      fileBytesBase64:
          json['file_bytes_base64'] as String? ?? json['fileBytesBase64'] as String?,
      notes: json['notes'] as String?,
      uploadedAt: json['uploaded_at'] != null
          ? DateTime.tryParse(json['uploaded_at'].toString())
          : (json['uploadedAt'] != null
              ? DateTime.tryParse(json['uploadedAt'].toString())
              : null),
    );
  }
}

/// Status transition history entry
class MsedclStatusHistoryEntry {
  final String status;
  final DateTime timestamp;
  final String updatedBy;
  final String remarks;

  const MsedclStatusHistoryEntry({
    required this.status,
    required this.timestamp,
    required this.updatedBy,
    this.remarks = '',
  });

  Map<String, dynamic> toJson() {
    return {
      'status': status,
      'timestamp': timestamp.toIso8601String(),
      'updated_by': updatedBy,
      'remarks': remarks,
    };
  }

  factory MsedclStatusHistoryEntry.fromJson(Map<String, dynamic> json) {
    return MsedclStatusHistoryEntry(
      status: json['status'] as String? ?? MsedclApplicationStatus.newEntry,
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedBy:
          json['updated_by'] as String? ?? json['updatedBy'] as String? ?? 'Admin',
      remarks: json['remarks'] as String? ?? '',
    );
  }
}

/// Main Model: MSEDCL Change of Name Application
class MsedclChangeOfNameApplication {
  final String id;
  final String applicationNo;
  final DateTime applicationDate;
  final String subDivisionOffice;
  final String circleOffice;
  final String village;
  final String reasonForChange;
  final String assignedEmployee;
  final String remarks;
  final String officeRemarks;
  final String status;
  final List<MsedclStatusHistoryEntry> statusHistory;

  // Sub Vendor / Submitter ownership tracking
  final String? subVendorId;
  final String subVendorName;
  final String? submittedBy;
  final String submittedRole;

  // Old Consumer (Transferor) Details
  final String oldFirstName;
  final String oldFatherOrHusbandName;
  final String oldSurname;
  final String oldConsumerFullName;
  final String consumerNo;
  final String oldMobileNo;
  final String oldMeterNo;

  // New Consumer (Transferee) Details
  final String newFirstName;
  final String newFatherOrHusbandName;
  final String newSurname;
  final String newConsumerFullName;
  final int newAge;
  final String newMobileNo;
  final String newPhoneNo;
  final String newEmail;
  final String newAadhaarNo;
  final String propertyAddress;

  // Stamp Paper Affidavit Configuration
  final double stampPaperValue;
  final String stampPaperState;
  final String stampPaperLanguage;
  final bool isPhysicalStampPaper;
  final double stampTopMarginMm;
  final String? affidavitCustomText;
  final String affidavitPlace;

  // Form X Configuration (Security Deposit)
  final String formXOption;
  final bool oldConsumerConsent;
  final String refundAccountHolderName;
  final String refundBankName;
  final String refundBranch;
  final String refundAccountNumber;
  final String refundIfscCode;
  final String originalReceiptNo;
  final String receiptStatus;
  final String indemnityBondDetails;

  // Annexure A Supporting Documents
  final List<MsedclDocumentItem> documents;

  // Signatures
  final String? newConsumerSignatureBase64;
  final String? oldConsumerSignatureBase64;

  final DateTime createdAt;
  final DateTime updatedAt;

  const MsedclChangeOfNameApplication({
    required this.id,
    required this.applicationNo,
    required this.applicationDate,
    this.subDivisionOffice = 'Nardana Sub-Division',
    this.circleOffice = 'Dhule Circle',
    this.village = '',
    this.reasonForChange = MsedclReasonForChange.purchaseOfProperty,
    this.assignedEmployee = 'Rahul',
    this.remarks = '',
    this.officeRemarks = '',
    this.status = MsedclApplicationStatus.newEntry,
    this.statusHistory = const [],
    this.subVendorId,
    this.subVendorName = '',
    this.submittedBy,
    this.submittedRole = 'office',
    // Old Consumer
    required this.oldFirstName,
    this.oldFatherOrHusbandName = '',
    this.oldSurname = '',
    required this.oldConsumerFullName,
    required this.consumerNo,
    this.oldMobileNo = '',
    this.oldMeterNo = '',
    // New Consumer
    required this.newFirstName,
    this.newFatherOrHusbandName = '',
    this.newSurname = '',
    required this.newConsumerFullName,
    this.newAge = 35,
    required this.newMobileNo,
    this.newPhoneNo = '',
    this.newEmail = '',
    this.newAadhaarNo = '',
    required this.propertyAddress,
    // Stamp Paper Configuration
    this.stampPaperValue = 100.0,
    this.stampPaperState = 'Maharashtra',
    this.stampPaperLanguage = 'English',
    this.isPhysicalStampPaper = false,
    this.stampTopMarginMm = 0.0,
    this.affidavitCustomText,
    this.affidavitPlace = 'Dhule',
    // Form X Configuration
    this.formXOption = 'transfer',
    this.oldConsumerConsent = true,
    this.refundAccountHolderName = '',
    this.refundBankName = '',
    this.refundBranch = '',
    this.refundAccountNumber = '',
    this.refundIfscCode = '',
    this.originalReceiptNo = '',
    this.receiptStatus = 'Available',
    this.indemnityBondDetails = '',
    // Documents
    this.documents = const [],
    // Signatures
    this.newConsumerSignatureBase64,
    this.oldConsumerSignatureBase64,
    required this.createdAt,
    required this.updatedAt,
  });

  String get simplifiedStatus => MsedclSimplifiedStatus.fromStatus(status);
  bool get needsCorrection => MsedclSimplifiedStatus.needsCorrection(status);
  bool get isSubmittedBySubVendor =>
      submittedRole.toLowerCase() == 'sub_vendor' || (subVendorId != null && subVendorId!.isNotEmpty);

  bool get isFormXTransfer => formXOption.toLowerCase() == 'transfer';
  bool get isFormXRefund => formXOption.toLowerCase() == 'refund';

  int get receivedDocCount => documents.where((d) => d.isReceived).length;
  int get applicableDocCount => documents.where((d) => !d.isNotApplicable).length;
  List<MsedclDocumentItem> get uploadedDocuments =>
      documents.where((d) => d.hasFile).toList();

  Uint8List? get newConsumerSignatureBytes {
    if (newConsumerSignatureBase64 == null || newConsumerSignatureBase64!.trim().isEmpty) return null;
    try {
      return base64Decode(newConsumerSignatureBase64!.trim());
    } catch (_) {
      return null;
    }
  }

  Uint8List? get oldConsumerSignatureBytes {
    if (oldConsumerSignatureBase64 == null || oldConsumerSignatureBase64!.trim().isEmpty) return null;
    try {
      return base64Decode(oldConsumerSignatureBase64!.trim());
    } catch (_) {
      return null;
    }
  }

  bool get hasNewConsumerSignature => newConsumerSignatureBytes != null;
  bool get hasOldConsumerSignature => oldConsumerSignatureBytes != null;

  String get computedNewFullName {
    if (newConsumerFullName.trim().isNotEmpty) return newConsumerFullName.trim();
    final parts = [newFirstName, newFatherOrHusbandName, newSurname]
        .where((p) => p.trim().isNotEmpty)
        .toList();
    return parts.join(' ');
  }

  String get computedOldFullName {
    if (oldConsumerFullName.trim().isNotEmpty) return oldConsumerFullName.trim();
    final parts = [oldFirstName, oldFatherOrHusbandName, oldSurname]
        .where((p) => p.trim().isNotEmpty)
        .toList();
    return parts.join(' ');
  }

  MsedclChangeOfNameApplication copyWith({
    String? id,
    String? applicationNo,
    DateTime? applicationDate,
    String? subDivisionOffice,
    String? circleOffice,
    String? village,
    String? reasonForChange,
    String? assignedEmployee,
    String? remarks,
    String? officeRemarks,
    String? status,
    List<MsedclStatusHistoryEntry>? statusHistory,
    String? subVendorId,
    String? subVendorName,
    String? submittedBy,
    String? submittedRole,
    String? oldFirstName,
    String? oldFatherOrHusbandName,
    String? oldSurname,
    String? oldConsumerFullName,
    String? consumerNo,
    String? oldMobileNo,
    String? oldMeterNo,
    String? newFirstName,
    String? newFatherOrHusbandName,
    String? newSurname,
    String? newConsumerFullName,
    int? newAge,
    String? newMobileNo,
    String? newPhoneNo,
    String? newEmail,
    String? newAadhaarNo,
    String? propertyAddress,
    double? stampPaperValue,
    String? stampPaperState,
    String? stampPaperLanguage,
    bool? isPhysicalStampPaper,
    double? stampTopMarginMm,
    String? affidavitCustomText,
    String? affidavitPlace,
    String? formXOption,
    bool? oldConsumerConsent,
    String? refundAccountHolderName,
    String? refundBankName,
    String? refundBranch,
    String? refundAccountNumber,
    String? refundIfscCode,
    String? originalReceiptNo,
    String? receiptStatus,
    String? indemnityBondDetails,
    List<MsedclDocumentItem>? documents,
    String? newConsumerSignatureBase64,
    String? oldConsumerSignatureBase64,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MsedclChangeOfNameApplication(
      id: id ?? this.id,
      applicationNo: applicationNo ?? this.applicationNo,
      applicationDate: applicationDate ?? this.applicationDate,
      subDivisionOffice: subDivisionOffice ?? this.subDivisionOffice,
      circleOffice: circleOffice ?? this.circleOffice,
      village: village ?? this.village,
      reasonForChange: reasonForChange ?? this.reasonForChange,
      assignedEmployee: assignedEmployee ?? this.assignedEmployee,
      remarks: remarks ?? this.remarks,
      officeRemarks: officeRemarks ?? this.officeRemarks,
      status: status ?? this.status,
      statusHistory: statusHistory ?? this.statusHistory,
      subVendorId: subVendorId ?? this.subVendorId,
      subVendorName: subVendorName ?? this.subVendorName,
      submittedBy: submittedBy ?? this.submittedBy,
      submittedRole: submittedRole ?? this.submittedRole,
      oldFirstName: oldFirstName ?? this.oldFirstName,
      oldFatherOrHusbandName: oldFatherOrHusbandName ?? this.oldFatherOrHusbandName,
      oldSurname: oldSurname ?? this.oldSurname,
      oldConsumerFullName: oldConsumerFullName ?? this.oldConsumerFullName,
      consumerNo: consumerNo ?? this.consumerNo,
      oldMobileNo: oldMobileNo ?? this.oldMobileNo,
      oldMeterNo: oldMeterNo ?? this.oldMeterNo,
      newFirstName: newFirstName ?? this.newFirstName,
      newFatherOrHusbandName: newFatherOrHusbandName ?? this.newFatherOrHusbandName,
      newSurname: newSurname ?? this.newSurname,
      newConsumerFullName: newConsumerFullName ?? this.newConsumerFullName,
      newAge: newAge ?? this.newAge,
      newMobileNo: newMobileNo ?? this.newMobileNo,
      newPhoneNo: newPhoneNo ?? this.newPhoneNo,
      newEmail: newEmail ?? this.newEmail,
      newAadhaarNo: newAadhaarNo ?? this.newAadhaarNo,
      propertyAddress: propertyAddress ?? this.propertyAddress,
      stampPaperValue: stampPaperValue ?? this.stampPaperValue,
      stampPaperState: stampPaperState ?? this.stampPaperState,
      stampPaperLanguage: stampPaperLanguage ?? this.stampPaperLanguage,
      isPhysicalStampPaper: isPhysicalStampPaper ?? this.isPhysicalStampPaper,
      stampTopMarginMm: stampTopMarginMm ?? this.stampTopMarginMm,
      affidavitCustomText: affidavitCustomText ?? this.affidavitCustomText,
      affidavitPlace: affidavitPlace ?? this.affidavitPlace,
      formXOption: formXOption ?? this.formXOption,
      oldConsumerConsent: oldConsumerConsent ?? this.oldConsumerConsent,
      refundAccountHolderName: refundAccountHolderName ?? this.refundAccountHolderName,
      refundBankName: refundBankName ?? this.refundBankName,
      refundBranch: refundBranch ?? this.refundBranch,
      refundAccountNumber: refundAccountNumber ?? this.refundAccountNumber,
      refundIfscCode: refundIfscCode ?? this.refundIfscCode,
      originalReceiptNo: originalReceiptNo ?? this.originalReceiptNo,
      receiptStatus: receiptStatus ?? this.receiptStatus,
      indemnityBondDetails: indemnityBondDetails ?? this.indemnityBondDetails,
      documents: documents ?? this.documents,
      newConsumerSignatureBase64: newConsumerSignatureBase64 ?? this.newConsumerSignatureBase64,
      oldConsumerSignatureBase64: oldConsumerSignatureBase64 ?? this.oldConsumerSignatureBase64,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'application_no': applicationNo,
      'application_date': applicationDate.toIso8601String(),
      'sub_division_office': subDivisionOffice,
      'circle_office': circleOffice,
      'village': village,
      'reason_for_change': reasonForChange,
      'assigned_employee': assignedEmployee,
      'remarks': remarks,
      'office_remarks': officeRemarks,
      'status': status,
      'status_history': statusHistory.map((s) => s.toJson()).toList(),
      'sub_vendor_id': subVendorId,
      'sub_vendor_name': subVendorName,
      'submitted_by': submittedBy,
      'submitted_role': submittedRole,
      'old_first_name': oldFirstName,
      'old_father_or_husband_name': oldFatherOrHusbandName,
      'old_surname': oldSurname,
      'old_consumer_full_name': oldConsumerFullName,
      'consumer_no': consumerNo,
      'old_mobile_no': oldMobileNo,
      'old_meter_no': oldMeterNo,
      'new_first_name': newFirstName,
      'new_father_or_husband_name': newFatherOrHusbandName,
      'new_surname': newSurname,
      'new_consumer_full_name': newConsumerFullName,
      'new_age': newAge,
      'new_mobile_no': newMobileNo,
      'new_phone_no': newPhoneNo,
      'new_email': newEmail,
      'new_aadhaar_no': newAadhaarNo,
      'property_address': propertyAddress,
      'stamp_paper_value': stampPaperValue,
      'stamp_paper_state': stampPaperState,
      'stamp_paper_language': stampPaperLanguage,
      'is_physical_stamp_paper': isPhysicalStampPaper,
      'stamp_top_margin_mm': stampTopMarginMm,
      'affidavit_custom_text': affidavitCustomText,
      'affidavit_place': affidavitPlace,
      'form_x_option': formXOption,
      'old_consumer_consent': oldConsumerConsent,
      'refund_account_holder_name': refundAccountHolderName,
      'refund_bank_name': refundBankName,
      'refund_branch': refundBranch,
      'refund_account_number': refundAccountNumber,
      'refund_ifsc_code': refundIfscCode,
      'original_receipt_no': originalReceiptNo,
      'receipt_status': receiptStatus,
      'indemnity_bond_details': indemnityBondDetails,
      'documents': documents.map((d) => d.toJson()).toList(),
      'new_consumer_signature_base64': newConsumerSignatureBase64,
      'old_consumer_signature_base64': oldConsumerSignatureBase64,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory MsedclChangeOfNameApplication.fromJson(Map<String, dynamic> json) {
    List<MsedclStatusHistoryEntry> history = [];
    if (json['status_history'] != null && json['status_history'] is List) {
      history = (json['status_history'] as List)
          .whereType<Map>()
          .map((item) => MsedclStatusHistoryEntry.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }

    List<MsedclDocumentItem> docs = [];
    if (json['documents'] != null && json['documents'] is List) {
      docs = (json['documents'] as List)
          .whereType<Map>()
          .map((item) => MsedclDocumentItem.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    } else {
      docs = MsedclDocumentType.all.map((t) => MsedclDocumentItem(docType: t)).toList();
    }

    return MsedclChangeOfNameApplication(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      applicationNo: json['application_no']?.toString() ?? 'MSEDCL-CN-${DateTime.now().millisecondsSinceEpoch}',
      applicationDate: json['application_date'] != null
          ? DateTime.tryParse(json['application_date'].toString()) ?? DateTime.now()
          : DateTime.now(),
      subDivisionOffice: json['sub_division_office']?.toString() ?? 'Nardana Sub-Division',
      circleOffice: json['circle_office']?.toString() ?? 'Dhule Circle',
      village: json['village']?.toString() ?? '',
      reasonForChange: json['reason_for_change']?.toString() ?? MsedclReasonForChange.purchaseOfProperty,
      assignedEmployee: json['assigned_employee']?.toString() ?? 'Office Team',
      remarks: json['remarks']?.toString() ?? '',
      officeRemarks: json['office_remarks']?.toString() ?? '',
      status: json['status']?.toString() ?? MsedclApplicationStatus.newEntry,
      statusHistory: history,
      subVendorId: json['sub_vendor_id']?.toString(),
      subVendorName: json['sub_vendor_name']?.toString() ?? '',
      submittedBy: json['submitted_by']?.toString(),
      submittedRole: json['submitted_role']?.toString() ?? 'office',
      oldFirstName: json['old_first_name']?.toString() ?? '',
      oldFatherOrHusbandName: json['old_father_or_husband_name']?.toString() ?? '',
      oldSurname: json['old_surname']?.toString() ?? '',
      oldConsumerFullName: json['old_consumer_full_name']?.toString() ?? '',
      consumerNo: json['consumer_no']?.toString() ?? '',
      oldMobileNo: json['old_mobile_no']?.toString() ?? '',
      oldMeterNo: json['old_meter_no']?.toString() ?? '',
      newFirstName: json['new_first_name']?.toString() ?? '',
      newFatherOrHusbandName: json['new_father_or_husband_name']?.toString() ?? '',
      newSurname: json['new_surname']?.toString() ?? '',
      newConsumerFullName: json['new_consumer_full_name']?.toString() ?? '',
      newAge: (json['new_age'] as num?)?.toInt() ?? 35,
      newMobileNo: json['new_mobile_no']?.toString() ?? '',
      newPhoneNo: json['new_phone_no']?.toString() ?? '',
      newEmail: json['new_email']?.toString() ?? '',
      newAadhaarNo: json['new_aadhaar_no']?.toString() ?? '',
      propertyAddress: json['property_address']?.toString() ?? '',
      stampPaperValue: (json['stamp_paper_value'] as num?)?.toDouble() ?? 100.0,
      stampPaperState: json['stamp_paper_state']?.toString() ?? 'Maharashtra',
      stampPaperLanguage: json['stamp_paper_language']?.toString() ?? 'English',
      isPhysicalStampPaper: json['is_physical_stamp_paper'] as bool? ?? false,
      stampTopMarginMm: (json['stamp_top_margin_mm'] as num?)?.toDouble() ?? 0.0,
      affidavitCustomText: json['affidavit_custom_text']?.toString(),
      affidavitPlace: json['affidavit_place']?.toString() ?? 'Dhule',
      formXOption: json['form_x_option']?.toString() ?? 'transfer',
      oldConsumerConsent: json['old_consumer_consent'] as bool? ?? true,
      refundAccountHolderName: json['refund_account_holder_name']?.toString() ?? '',
      refundBankName: json['refund_bank_name']?.toString() ?? '',
      refundBranch: json['refund_branch']?.toString() ?? '',
      refundAccountNumber: json['refund_account_number']?.toString() ?? '',
      refundIfscCode: json['refund_ifsc_code']?.toString() ?? '',
      originalReceiptNo: json['original_receipt_no']?.toString() ?? '',
      receiptStatus: json['receipt_status']?.toString() ?? 'Available',
      indemnityBondDetails: json['indemnity_bond_details']?.toString() ?? '',
      documents: docs,
      newConsumerSignatureBase64: json['new_consumer_signature_base64']?.toString(),
      oldConsumerSignatureBase64: json['old_consumer_signature_base64']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
