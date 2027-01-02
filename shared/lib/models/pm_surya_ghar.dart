import 'package:flutter/material.dart';
import '../utils/consumer_no_utils.dart';

/// Admin-controlled PM Surya Ghar portal availability options.
class PmPortalAvailability {
  static const String portalClosed = 'Portal Closed';
  static const String portalOpen = 'Portal Open';
  static const String temporarilyPaused = 'Registration Temporarily Paused';

  static const List<String> allStatuses = [
    portalClosed,
    portalOpen,
    temporarilyPaused,
  ];

  static Color statusColor(String status) {
    switch (status) {
      case portalOpen:
        return const Color(0xFF059669);
      case temporarilyPaused:
        return const Color(0xFFD97706);
      case portalClosed:
      default:
        return const Color(0xFFDC2626);
    }
  }
}

/// 9-stage PM Surya Ghar registration workflow statuses.
class PmRegistrationStatus {
  static const String documentsPending = 'Documents Pending';
  static const String documentsReceived = 'Documents Received';
  static const String documentsComplete = 'Documents Complete';
  static const String waitingForPortal = 'Waiting for Portal';
  static const String readyForRegistration = 'Ready for Registration';
  static const String registrationInProgress = 'Registration In Progress';
  static const String registeredSuccessfully = 'Registered Successfully';
  static const String registrationFailed = 'Registration Failed';
  static const String correctionRequired = 'Correction Required';
  static const String onHold = 'On Hold';
  static const String registrationRejected = 'Registration Rejected';

  static const List<String> allStatuses = [
    documentsPending,
    documentsReceived,
    documentsComplete,
    waitingForPortal,
    readyForRegistration,
    registrationInProgress,
    registeredSuccessfully,
    registrationFailed,
    correctionRequired,
    onHold,
    registrationRejected,
  ];

  static Color color(String status) {
    switch (status) {
      case documentsPending:
        return const Color(0xFFD97706);
      case documentsReceived:
        return const Color(0xFF0284C7);
      case documentsComplete:
        return const Color(0xFF0D9488);
      case waitingForPortal:
        return const Color(0xFF7C3AED);
      case readyForRegistration:
        return const Color(0xFF2563EB);
      case registrationInProgress:
        return const Color(0xFFEA580C);
      case registeredSuccessfully:
        return const Color(0xFF059669);
      case registrationFailed:
        return const Color(0xFFB91C1C);
      case correctionRequired:
        return const Color(0xFFE11D48);
      case onHold:
        return const Color(0xFFB45309);
      case registrationRejected:
        return const Color(0xFF64748B);
      default:
        return const Color(0xFF6B7280);
    }
  }
}

/// Individual document verification statuses.
class PmDocVerificationStatus {
  static const String pending = 'Pending';
  static const String received = 'Received';
  static const String verified = 'Verified';
  static const String rejected = 'Rejected';
  static const String reuploadRequired = 'Re-upload Required';

  static const List<String> allStatuses = [
    pending,
    received,
    verified,
    rejected,
    reuploadRequired,
  ];

  static Color color(String status) {
    switch (status) {
      case verified:
        return const Color(0xFF059669);
      case received:
        return const Color(0xFF0284C7);
      case rejected:
        return const Color(0xFFDC2626);
      case reuploadRequired:
        return const Color(0xFFEA580C);
      case pending:
      default:
        return const Color(0xFFD97706);
    }
  }
}

/// Standard PM Surya Ghar document types.
class PmDocumentType {
  static const String electricityBill = 'Electricity Bill';
  static const String aadhaarCard = 'Aadhaar Card';
  static const String bankPassbook = 'Bank Passbook';
  static const String customerPhotograph = 'Customer Photograph';
  static const String otherRequired = 'Other Required Documents';
  static const String registrationProof = 'Registration Proof / Screenshot';
  static const String unclassified = 'Unclassified';

  static const List<String> requiredTypes = [
    electricityBill,
    aadhaarCard,
    bankPassbook,
    customerPhotograph,
  ];

  static const List<String> allTypes = [
    electricityBill,
    aadhaarCard,
    bankPassbook,
    customerPhotograph,
    otherRequired,
    registrationProof,
    unclassified,
  ];

  static const List<String> supportedExtensions = ['pdf', 'jpg', 'jpeg', 'png'];
  static const int maxUploadBytes = 15 * 1024 * 1024; // 15 MB

  static String mimeTypeForExtension(String ext) {
    switch (ext.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
      default:
        return 'image/jpeg';
    }
  }
}

/// Lead source classification for PM Surya Ghar customers.
class PmLeadSource {
  static const String office = 'Office';
  static const String salesPerson = 'Sales Person';
  static const String subVendor = 'Sub Vendor';

  static const List<String> allSources = [office, salesPerson, subVendor];
}

/// Payment classification for PM Surya Ghar customers.
class PmPaymentType {
  static const String cash = 'Cash';
  static const String loan = 'Loan';
  static const String notDecided = 'Not Decided';

  static const List<String> allTypes = [cash, loan, notDecided];
}

class PmLoanStatuses {
  static const List<String> applicationStatuses = [
    'Not Applied',
    'Pending',
    'Applied',
    'Under Process',
    'Correction Required',
    'Rejected',
  ];

  static const List<String> sanctionStatuses = [
    'Pending',
    'Under Review',
    'Sanctioned',
    'Rejected',
  ];

  static const List<String> disbursementStatuses = [
    'Pending',
    'Partially Disbursed',
    'Disbursed',
    'On Hold',
  ];

  static const List<String> cashPaymentStatuses = [
    'Pending',
    'Partially Paid',
    'Paid',
    'Overdue',
  ];
}

class PmSystemCapacityOptions {
  static const List<String> defaults = ['1kW', '2kW', '3kW', 'Other'];
}

class PmBranch {
  final String id;
  final String name;
  final String? code;
  final String discomName;
  final String? district;
  final String state;
  final bool isActive;

  const PmBranch({
    required this.id,
    required this.name,
    this.code,
    this.discomName = 'MSEDCL',
    this.district,
    this.state = 'Maharashtra',
    this.isActive = true,
  });

  factory PmBranch.fromJson(Map<String, dynamic> json) {
    return PmBranch(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      code: json['code']?.toString(),
      discomName: json['discom_name']?.toString() ?? 'MSEDCL',
      district: json['district']?.toString(),
      state: json['state']?.toString() ?? 'Maharashtra',
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

class PmVillage {
  final String id;
  final String branchId;
  final String name;
  final String? taluka;
  final String? district;
  final String? pincode;
  final int? expectedTotalSites;
  final bool isActive;

  const PmVillage({
    required this.id,
    required this.branchId,
    required this.name,
    this.taluka,
    this.district,
    this.pincode,
    this.expectedTotalSites,
    this.isActive = true,
  });

  factory PmVillage.fromJson(Map<String, dynamic> json) {
    final rawTotal = json['expected_total_sites'];
    return PmVillage(
      id: json['id']?.toString() ?? '',
      branchId: json['branch_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      taluka: json['taluka']?.toString(),
      district: json['district']?.toString(),
      pincode: json['pincode']?.toString(),
      expectedTotalSites: rawTotal is int
          ? rawTotal
          : int.tryParse(rawTotal?.toString() ?? ''),
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

class DataCollectorVillageAccess {
  final String id;
  final String userId;
  final String villageId;
  final DateTime? createdAt;

  const DataCollectorVillageAccess({
    required this.id,
    required this.userId,
    required this.villageId,
    this.createdAt,
  });

  factory DataCollectorVillageAccess.fromJson(Map<String, dynamic> json) {
    return DataCollectorVillageAccess(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      villageId: json['village_id']?.toString() ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

class PmStaffBranchAccess {
  final String id;
  final String userId;
  final String branchId;
  final bool canView;
  final bool canEdit;

  const PmStaffBranchAccess({
    required this.id,
    required this.userId,
    required this.branchId,
    this.canView = true,
    this.canEdit = true,
  });

  factory PmStaffBranchAccess.fromJson(Map<String, dynamic> json) {
    return PmStaffBranchAccess(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      branchId: json['branch_id']?.toString() ?? '',
      canView: json['can_view'] as bool? ?? true,
      canEdit: json['can_edit'] as bool? ?? true,
    );
  }
}

class PmPortalSettings {
  final String portalStatus;
  final List<String> requiredDocTypes;
  final String? statusRemarks;
  final String? updatedByName;
  final DateTime? updatedAt;

  const PmPortalSettings({
    this.portalStatus = PmPortalAvailability.portalClosed,
    this.requiredDocTypes = PmDocumentType.requiredTypes,
    this.statusRemarks,
    this.updatedByName,
    this.updatedAt,
  });

  bool get isPortalOpen => portalStatus == PmPortalAvailability.portalOpen;

  factory PmPortalSettings.fromJson(Map<String, dynamic> json) {
    List<String> reqDocs = List<String>.from(PmDocumentType.requiredTypes);
    final rawReq = json['required_doc_types'];
    if (rawReq is List && rawReq.isNotEmpty) {
      reqDocs = rawReq.map((e) => e.toString()).toList();
    }
    return PmPortalSettings(
      portalStatus: json['portal_status']?.toString() ?? PmPortalAvailability.portalClosed,
      requiredDocTypes: reqDocs,
      statusRemarks: json['status_remarks']?.toString(),
      updatedByName: json['updated_by_name']?.toString(),
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString()) : null,
    );
  }
}

class PmCustomerDocument {
  final String id;
  final String customerId;
  final String consumerNo;
  final String documentType;
  final String documentName;
  final String fileUrl;
  final String? storagePath;
  final String? mimeType;
  final int fileSize;
  final String verificationStatus;
  final String? verificationRemarks;
  final String? uploadedBy;
  final String? uploadedByName;
  final String? verifiedByName;
  final DateTime? verifiedAt;
  final bool isCurrent;
  final int versionNumber;
  final DateTime? createdAt;

  const PmCustomerDocument({
    required this.id,
    required this.customerId,
    required this.consumerNo,
    required this.documentType,
    required this.documentName,
    required this.fileUrl,
    this.storagePath,
    this.mimeType,
    this.fileSize = 0,
    this.verificationStatus = PmDocVerificationStatus.pending,
    this.verificationRemarks,
    this.uploadedBy,
    this.uploadedByName,
    this.verifiedByName,
    this.verifiedAt,
    this.isCurrent = true,
    this.versionNumber = 1,
    this.createdAt,
  });

  bool get isPdf =>
      documentName.toLowerCase().endsWith('.pdf') ||
      (mimeType?.toLowerCase().contains('pdf') ?? false);

  factory PmCustomerDocument.fromJson(Map<String, dynamic> json) {
    return PmCustomerDocument(
      id: json['id']?.toString() ?? '',
      customerId: json['customer_id']?.toString() ?? '',
      consumerNo: json['consumer_no']?.toString() ?? '',
      documentType: json['document_type']?.toString() ?? PmDocumentType.unclassified,
      documentName: json['document_name']?.toString() ?? 'Document',
      fileUrl: json['file_url']?.toString() ?? '',
      storagePath: json['storage_path']?.toString(),
      mimeType: json['mime_type']?.toString(),
      fileSize: (json['file_size'] is num) ? (json['file_size'] as num).toInt() : 0,
      verificationStatus: json['verification_status']?.toString() ?? PmDocVerificationStatus.pending,
      verificationRemarks: json['verification_remarks']?.toString(),
      uploadedBy: json['uploaded_by']?.toString(),
      uploadedByName: json['uploaded_by_name']?.toString(),
      verifiedByName: json['verified_by_name']?.toString(),
      verifiedAt: json['verified_at'] != null ? DateTime.tryParse(json['verified_at'].toString()) : null,
      isCurrent: json['is_current'] as bool? ?? true,
      versionNumber: (json['version_number'] is num) ? (json['version_number'] as num).toInt() : 1,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
    );
  }
}

class PmDocumentHistoryEntry {
  final String id;
  final String documentId;
  final String customerId;
  final String action;
  final String? previousDocumentType;
  final String? newDocumentType;
  final String? previousStatus;
  final String? newStatus;
  final String? fileName;
  final String? remarks;
  final String? actedByName;
  final DateTime? actedAt;

  const PmDocumentHistoryEntry({
    required this.id,
    required this.documentId,
    required this.customerId,
    required this.action,
    this.previousDocumentType,
    this.newDocumentType,
    this.previousStatus,
    this.newStatus,
    this.fileName,
    this.remarks,
    this.actedByName,
    this.actedAt,
  });

  factory PmDocumentHistoryEntry.fromJson(Map<String, dynamic> json) {
    return PmDocumentHistoryEntry(
      id: json['id']?.toString() ?? '',
      documentId: json['document_id']?.toString() ?? '',
      customerId: json['customer_id']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
      previousDocumentType: json['previous_document_type']?.toString(),
      newDocumentType: json['new_document_type']?.toString(),
      previousStatus: json['previous_status']?.toString(),
      newStatus: json['new_status']?.toString(),
      fileName: json['file_name']?.toString(),
      remarks: json['remarks']?.toString(),
      actedByName: json['acted_by_name']?.toString(),
      actedAt: json['acted_at'] != null ? DateTime.tryParse(json['acted_at'].toString()) : null,
    );
  }
}

class PmSuryaGharRegistration {
  final String id;
  final String customerId;
  final String customerName;
  final String mobile;
  final String consumerNo;
  final String discomName;
  final String? branchId;
  final String branchName;
  final String? villageId;
  final String villageName;
  final String fullAddress;
  final String systemCapacity;
  final DateTime? documentReceivedDate;
  final String? assignedStaffId;
  final String? assignedStaffName;
  final String? salesPersonId;
  final String? salesPersonName;
  final DateTime? leadDate;
  final String? subVendorId;
  final String? subVendorName;
  final String? createdBy;
  final String? createdByName;
  final String sourceType; // 'Office' | 'Sales Person' | 'Sub Vendor'
  final String paymentType; // Cash, Loan, Not Decided
  final String registrationStatus;
  final String documentCompletionStatus;

  // Registration Completion Details
  final String? portalRegistrationId;
  final DateTime? registrationDate;
  final String? registeredBy;
  final String? registeredByName;
  final String? registrationProofUrl;
  final String? finalRemarks;

  // Cash Customer Fields (synced with customer_payment_transactions for totalReceived)
  final double? quotationAmount;
  final double? customerAdvance;
  final double totalAmountReceived; // Actual received payments from payment ledger
  final String cashPaymentStatus;
  final String? cashPaymentRemarks;

  // Loan Customer Fields (strictly separate from Cash; Sanctioned != Disbursed)
  final String? bankName;
  final DateTime? loanApplicationDate;
  final String loanApplicationStatus;
  final double? appliedLoanAmount;
  final String loanSanctionStatus;
  final double? sanctionedAmount;
  final String disbursementStatus;
  final double? disbursedAmount;
  final String? loanRemarks;

  final String? remarks;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const PmSuryaGharRegistration({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.mobile,
    required this.consumerNo,
    this.discomName = 'MSEDCL',
    this.branchId,
    this.branchName = '',
    this.villageId,
    this.villageName = '',
    this.fullAddress = '',
    this.systemCapacity = '3kW',
    this.documentReceivedDate,
    this.assignedStaffId,
    this.assignedStaffName,
    this.salesPersonId,
    this.salesPersonName,
    this.leadDate,
    this.subVendorId,
    this.subVendorName,
    this.createdBy,
    this.createdByName,
    this.sourceType = PmLeadSource.office,
    this.paymentType = PmPaymentType.notDecided,
    this.registrationStatus = PmRegistrationStatus.documentsPending,
    this.documentCompletionStatus = 'Pending',
    this.portalRegistrationId,
    this.registrationDate,
    this.registeredBy,
    this.registeredByName,
    this.registrationProofUrl,
    this.finalRemarks,
    this.quotationAmount,
    this.customerAdvance,
    this.totalAmountReceived = 0.0,
    this.cashPaymentStatus = 'Pending',
    this.cashPaymentRemarks,
    this.bankName,
    this.loanApplicationDate,
    this.loanApplicationStatus = 'Pending',
    this.appliedLoanAmount,
    this.loanSanctionStatus = 'Pending',
    this.sanctionedAmount,
    this.disbursementStatus = 'Pending',
    this.disbursedAmount,
    this.loanRemarks,
    this.remarks,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  String get normalizedConsumerNo => ConsumerNoNormalizer.normalize(consumerNo);

  bool get isSubVendorLead =>
      sourceType.trim().toLowerCase() == 'sub vendor' ||
      (subVendorId != null && subVendorId!.isNotEmpty);

  bool get isSalesPersonLead =>
      sourceType.trim().toLowerCase() == 'sales person' ||
      (salesPersonId != null && salesPersonId!.isNotEmpty);

  /// Cash Balance = Quotation Amount - Total Actual Received (never includes loan estimates).
  double get cashBalanceAmount {
    if (paymentType != PmPaymentType.cash) return 0.0;
    final quote = quotationAmount ?? 0.0;
    return (quote - totalAmountReceived).clamp(0.0, double.infinity);
  }

  /// Pending Loan Amount = (Sanctioned Amount if > 0 else Applied Amount) - Disbursed Amount.
  /// Sanction is NEVER counted as disbursement.
  double get pendingLoanAmount {
    if (paymentType != PmPaymentType.loan) return 0.0;
    final base = (sanctionedAmount != null && sanctionedAmount! > 0)
        ? sanctionedAmount!
        : (appliedLoanAmount ?? 0.0);
    final disbursed = disbursedAmount ?? 0.0;
    return (base - disbursed).clamp(0.0, double.infinity);
  }

  bool get isCashPaymentPending {
    if (paymentType != PmPaymentType.cash) return false;
    if (cashPaymentStatus == 'Paid') return false;
    if (quotationAmount != null && quotationAmount! > 0) {
      return cashBalanceAmount > 0;
    }
    return cashPaymentStatus == 'Pending' || cashPaymentStatus == 'Partially Paid' || cashPaymentStatus == 'Overdue';
  }

  bool get isLoanApplicationPending {
    if (paymentType != PmPaymentType.loan) return false;
    return loanApplicationStatus == 'Not Applied' || loanApplicationStatus == 'Pending';
  }

  bool get isLoanSanctionPending {
    if (paymentType != PmPaymentType.loan) return false;
    return loanSanctionStatus != 'Sanctioned' && loanSanctionStatus != 'Rejected';
  }

  bool get isLoanDisbursementPending {
    if (paymentType != PmPaymentType.loan) return false;
    return disbursementStatus != 'Disbursed';
  }

  static double? _toNullableDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  factory PmSuryaGharRegistration.fromJson(Map<String, dynamic> json) {
    final customerMap = json['consumer_records'] is Map
        ? Map<String, dynamic>.from(json['consumer_records'] as Map)
        : <String, dynamic>{};

    final double paidFromCustomer = _toNullableDouble(customerMap['paid_amount']) ?? 0.0;
    final double advanceVal = _toNullableDouble(json['customer_advance']) ?? 0.0;
    final double received = paidFromCustomer > 0 ? paidFromCustomer : advanceVal;

    return PmSuryaGharRegistration(
      id: json['id']?.toString() ?? '',
      customerId: json['customer_id']?.toString() ?? '',
      customerName: (json['customer_name'] ?? customerMap['name'] ?? '').toString(),
      mobile: (json['mobile'] ?? customerMap['mobile'] ?? '').toString(),
      consumerNo: (json['consumer_no'] ?? customerMap['consumer_no'] ?? '').toString(),
      discomName: json['discom_name']?.toString() ?? 'MSEDCL',
      branchId: json['branch_id']?.toString(),
      branchName: json['branch_name']?.toString() ?? '',
      villageId: json['village_id']?.toString(),
      villageName: json['village_name']?.toString() ?? customerMap['village_city']?.toString() ?? '',
      fullAddress: json['full_address']?.toString() ?? customerMap['address']?.toString() ?? '',
      systemCapacity: json['system_capacity']?.toString() ?? customerMap['system_capacity']?.toString() ?? '3kW',
      documentReceivedDate: json['document_received_date'] != null
          ? DateTime.tryParse(json['document_received_date'].toString())
          : null,
      assignedStaffId: json['assigned_staff_id']?.toString(),
      assignedStaffName: json['assigned_staff_name']?.toString() ?? customerMap['assigned_staff']?.toString(),
      salesPersonId: json['sales_person_id']?.toString(),
      salesPersonName: json['sales_person_name']?.toString(),
      leadDate: json['lead_date'] != null
          ? DateTime.tryParse(json['lead_date'].toString())
          : (json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null),
      subVendorId: json['sub_vendor_id']?.toString(),
      subVendorName: json['sub_vendor_name']?.toString(),
      createdBy: json['created_by']?.toString(),
      createdByName: json['created_by_name']?.toString(),
      sourceType: json['source_type']?.toString() ??
          (json['sub_vendor_id'] != null
              ? PmLeadSource.subVendor
              : (json['sales_person_id'] != null ? PmLeadSource.salesPerson : PmLeadSource.office)),
      paymentType: json['payment_type']?.toString() ?? PmPaymentType.notDecided,
      registrationStatus: json['registration_status']?.toString() ?? PmRegistrationStatus.documentsPending,
      documentCompletionStatus: json['document_completion_status']?.toString() ?? 'Pending',
      portalRegistrationId: json['portal_registration_id']?.toString(),
      registrationDate: json['registration_date'] != null
          ? DateTime.tryParse(json['registration_date'].toString())
          : null,
      registeredBy: json['registered_by']?.toString(),
      registeredByName: json['registered_by_name']?.toString(),
      registrationProofUrl: json['registration_proof_url']?.toString(),
      finalRemarks: json['final_remarks']?.toString(),
      quotationAmount: _toNullableDouble(json['quotation_amount']),
      customerAdvance: _toNullableDouble(json['customer_advance']),
      totalAmountReceived: received,
      cashPaymentStatus: json['cash_payment_status']?.toString() ?? 'Pending',
      cashPaymentRemarks: json['cash_payment_remarks']?.toString(),
      bankName: json['bank_name']?.toString(),
      loanApplicationDate: json['loan_application_date'] != null
          ? DateTime.tryParse(json['loan_application_date'].toString())
          : null,
      loanApplicationStatus: json['loan_application_status']?.toString() ?? 'Pending',
      appliedLoanAmount: _toNullableDouble(json['applied_loan_amount']),
      loanSanctionStatus: json['loan_sanction_status']?.toString() ?? 'Pending',
      sanctionedAmount: _toNullableDouble(json['sanctioned_amount']),
      disbursementStatus: json['disbursement_status']?.toString() ?? 'Pending',
      disbursedAmount: _toNullableDouble(json['disbursed_amount']),
      loanRemarks: json['loan_remarks']?.toString(),
      remarks: json['remarks']?.toString(),
      isActive: json['is_active'] as bool? ?? true,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString()) : null,
    );
  }
}

class PmStatusHistoryEntry {
  final String id;
  final String registrationId;
  final String? previousStatus;
  final String newStatus;
  final String? updatedByName;
  final String? remarks;
  final DateTime? changedAt;

  const PmStatusHistoryEntry({
    required this.id,
    required this.registrationId,
    this.previousStatus,
    required this.newStatus,
    this.updatedByName,
    this.remarks,
    this.changedAt,
  });

  factory PmStatusHistoryEntry.fromJson(Map<String, dynamic> json) {
    return PmStatusHistoryEntry(
      id: json['id']?.toString() ?? '',
      registrationId: json['registration_id']?.toString() ?? '',
      previousStatus: json['previous_status']?.toString(),
      newStatus: json['new_status']?.toString() ?? '',
      updatedByName: json['updated_by_name']?.toString(),
      remarks: json['remarks']?.toString(),
      changedAt: json['changed_at'] != null ? DateTime.tryParse(json['changed_at'].toString()) : null,
    );
  }
}

class PmPaymentTypeHistoryEntry {
  final String id;
  final String registrationId;
  final String? previousPaymentType;
  final String newPaymentType;
  final String? changedByName;
  final String? remarks;
  final DateTime? changedAt;

  const PmPaymentTypeHistoryEntry({
    required this.id,
    required this.registrationId,
    this.previousPaymentType,
    required this.newPaymentType,
    this.changedByName,
    this.remarks,
    this.changedAt,
  });

  factory PmPaymentTypeHistoryEntry.fromJson(Map<String, dynamic> json) {
    return PmPaymentTypeHistoryEntry(
      id: json['id']?.toString() ?? '',
      registrationId: json['registration_id']?.toString() ?? '',
      previousPaymentType: json['previous_payment_type']?.toString(),
      newPaymentType: json['new_payment_type']?.toString() ?? '',
      changedByName: json['changed_by_name']?.toString(),
      remarks: json['remarks']?.toString(),
      changedAt: json['changed_at'] != null ? DateTime.tryParse(json['changed_at'].toString()) : null,
    );
  }
}

class PmDuplicateCase {
  final String id;
  final String? existingCustomerId;
  final String? existingRegistrationId;
  final String consumerNo;
  final String proposedCustomerName;
  final String? proposedMobile;
  final String? reason;
  final String status;
  final String? submittedByName;
  final String? reviewedByName;
  final String? resolutionNotes;
  final Map<String, dynamic> proposedPayload;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  const PmDuplicateCase({
    required this.id,
    this.existingCustomerId,
    this.existingRegistrationId,
    required this.consumerNo,
    required this.proposedCustomerName,
    this.proposedMobile,
    this.reason,
    this.status = 'Pending Review',
    this.submittedByName,
    this.reviewedByName,
    this.resolutionNotes,
    this.proposedPayload = const {},
    this.createdAt,
    this.resolvedAt,
  });

  factory PmDuplicateCase.fromJson(Map<String, dynamic> json) {
    return PmDuplicateCase(
      id: json['id']?.toString() ?? '',
      existingCustomerId: json['existing_customer_id']?.toString(),
      existingRegistrationId: json['existing_registration_id']?.toString(),
      consumerNo: json['consumer_no']?.toString() ?? '',
      proposedCustomerName: json['proposed_customer_name']?.toString() ?? '',
      proposedMobile: json['proposed_mobile']?.toString(),
      reason: json['reason']?.toString(),
      status: json['status']?.toString() ?? 'Pending Review',
      submittedByName: json['submitted_by_name']?.toString(),
      reviewedByName: json['reviewed_by_name']?.toString(),
      resolutionNotes: json['resolution_notes']?.toString(),
      proposedPayload: json['proposed_payload'] is Map
          ? Map<String, dynamic>.from(json['proposed_payload'] as Map)
          : const {},
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
      resolvedAt: json['resolved_at'] != null ? DateTime.tryParse(json['resolved_at'].toString()) : null,
    );
  }
}

class PmSearchFilters {
  final String? branchId;
  final String? villageId;
  final String? villageName;
  final String searchQuery; // Customer Name, Consumer Number, Mobile Number
  final String? assignedStaffId;
  final String? salesPersonId;
  final String? subVendorId;
  final String? sourceType; // 'Office' | 'Sales Person' | 'Sub Vendor'
  final String? paymentType;
  final String? documentStatus;
  final String? registrationStatus;
  final DateTime? registrationDateFrom;
  final DateTime? registrationDateTo;
  final DateTime? docReceivedDateFrom;
  final DateTime? docReceivedDateTo;

  const PmSearchFilters({
    this.branchId,
    this.villageId,
    this.villageName,
    this.searchQuery = '',
    this.assignedStaffId,
    this.salesPersonId,
    this.subVendorId,
    this.sourceType,
    this.paymentType,
    this.documentStatus,
    this.registrationStatus,
    this.registrationDateFrom,
    this.registrationDateTo,
    this.docReceivedDateFrom,
    this.docReceivedDateTo,
  });

  bool get hasActiveFilters =>
      (branchId != null && branchId!.isNotEmpty) ||
      (villageId != null && villageId!.isNotEmpty) ||
      (villageName != null && villageName!.isNotEmpty) ||
      searchQuery.trim().isNotEmpty ||
      (assignedStaffId != null && assignedStaffId!.isNotEmpty) ||
      (salesPersonId != null && salesPersonId!.isNotEmpty) ||
      (subVendorId != null && subVendorId!.isNotEmpty) ||
      (sourceType != null && sourceType!.isNotEmpty) ||
      (paymentType != null && paymentType!.isNotEmpty) ||
      (documentStatus != null && documentStatus!.isNotEmpty) ||
      (registrationStatus != null && registrationStatus!.isNotEmpty) ||
      registrationDateFrom != null ||
      registrationDateTo != null ||
      docReceivedDateFrom != null ||
      docReceivedDateTo != null;

  PmSearchFilters copyWith({
    String? branchId,
    String? villageId,
    String? villageName,
    String? searchQuery,
    String? assignedStaffId,
    String? salesPersonId,
    String? subVendorId,
    String? sourceType,
    String? paymentType,
    String? documentStatus,
    String? registrationStatus,
    DateTime? registrationDateFrom,
    DateTime? registrationDateTo,
    DateTime? docReceivedDateFrom,
    DateTime? docReceivedDateTo,
    bool clearBranch = false,
    bool clearVillage = false,
    bool clearStaff = false,
    bool clearSalesPerson = false,
    bool clearSubVendor = false,
    bool clearSourceType = false,
    bool clearPaymentType = false,
    bool clearDocStatus = false,
    bool clearRegStatus = false,
    bool clearRegDates = false,
    bool clearDocDates = false,
  }) {
    return PmSearchFilters(
      branchId: clearBranch ? null : (branchId ?? this.branchId),
      villageId: clearVillage ? null : (villageId ?? this.villageId),
      villageName: clearVillage ? null : (villageName ?? this.villageName),
      searchQuery: searchQuery ?? this.searchQuery,
      assignedStaffId: clearStaff ? null : (assignedStaffId ?? this.assignedStaffId),
      salesPersonId: clearSalesPerson ? null : (salesPersonId ?? this.salesPersonId),
      subVendorId: clearSubVendor ? null : (subVendorId ?? this.subVendorId),
      sourceType: clearSourceType ? null : (sourceType ?? this.sourceType),
      paymentType: clearPaymentType ? null : (paymentType ?? this.paymentType),
      documentStatus: clearDocStatus ? null : (documentStatus ?? this.documentStatus),
      registrationStatus: clearRegStatus ? null : (registrationStatus ?? this.registrationStatus),
      registrationDateFrom: clearRegDates ? null : (registrationDateFrom ?? this.registrationDateFrom),
      registrationDateTo: clearRegDates ? null : (registrationDateTo ?? this.registrationDateTo),
      docReceivedDateFrom: clearDocDates ? null : (docReceivedDateFrom ?? this.docReceivedDateFrom),
      docReceivedDateTo: clearDocDates ? null : (docReceivedDateTo ?? this.docReceivedDateTo),
    );
  }
}

class PmDashboardSummary {
  final int totalCustomers;
  final int documentsPending;
  final int documentsComplete;
  final int waitingForPortal;
  final int readyForRegistration;
  final int registrationInProgress;
  final int registeredSuccessfully;
  final int registrationFailed;
  final int correctionRequired;
  final int onHold;

  // Payment Summary Cards
  final int totalCashCustomers;
  final int totalLoanCustomers;
  final int paymentNotDecided;
  final int cashPaymentPending;
  final int loanApplicationPending;
  final int loanSanctionPending;
  final int loanDisbursementPending;

  const PmDashboardSummary({
    this.totalCustomers = 0,
    this.documentsPending = 0,
    this.documentsComplete = 0,
    this.waitingForPortal = 0,
    this.readyForRegistration = 0,
    this.registrationInProgress = 0,
    this.registeredSuccessfully = 0,
    this.registrationFailed = 0,
    this.correctionRequired = 0,
    this.onHold = 0,
    this.totalCashCustomers = 0,
    this.totalLoanCustomers = 0,
    this.paymentNotDecided = 0,
    this.cashPaymentPending = 0,
    this.loanApplicationPending = 0,
    this.loanSanctionPending = 0,
    this.loanDisbursementPending = 0,
  });

  /// Registrations awaiting portal completion (excluding Docs Pending, In Progress, Registered & Failed).
  int get registrationPending => (totalCustomers -
          documentsPending -
          registrationInProgress -
          registeredSuccessfully -
          registrationFailed)
      .clamp(0, totalCustomers);
}

class PmVillageSummaryRow {
  final String villageKey;
  final String? villageId;
  final String villageName;
  final String branchName;
  final int totalCustomers;
  final int documentsPending;
  final int documentsComplete;
  final int waitingForPortal;
  final int readyForRegistration;
  final int registeredSuccessfully;
  final int registrationFailed;
  final int correctionRequired;
  final int onHold;
  final int cashCustomers;
  final int loanCustomers;
  final int notDecidedCustomers;
  final int cashPaymentPending;
  final int loanApplicationPending;
  final int loanDisbursementPending;

  const PmVillageSummaryRow({
    required this.villageKey,
    this.villageId,
    required this.villageName,
    this.branchName = '',
    this.totalCustomers = 0,
    this.documentsPending = 0,
    this.documentsComplete = 0,
    this.waitingForPortal = 0,
    this.readyForRegistration = 0,
    this.registeredSuccessfully = 0,
    this.registrationFailed = 0,
    this.correctionRequired = 0,
    this.onHold = 0,
    this.cashCustomers = 0,
    this.loanCustomers = 0,
    this.notDecidedCustomers = 0,
    this.cashPaymentPending = 0,
    this.loanApplicationPending = 0,
    this.loanDisbursementPending = 0,
  });

  /// Customers whose registration is not yet completed or failed.
  int get registrationPending =>
      (totalCustomers - registeredSuccessfully - registrationFailed).clamp(0, totalCustomers);

  double get registrationProgressPercent =>
      totalCustomers == 0 ? 0.0 : (registeredSuccessfully / totalCustomers) * 100.0;
}

class PmSalesPersonSummaryRow {
  final String salesPersonKey;
  final String? salesPersonId;
  final String salesPersonName;
  final int totalLeads;
  final int documentsPending;
  final int correctionRequired;
  final int registeredSuccessfully;
  final int onHold;

  const PmSalesPersonSummaryRow({
    required this.salesPersonKey,
    this.salesPersonId,
    required this.salesPersonName,
    this.totalLeads = 0,
    this.documentsPending = 0,
    this.correctionRequired = 0,
    this.registeredSuccessfully = 0,
    this.onHold = 0,
  });

  int get pendingCount => (totalLeads - registeredSuccessfully).clamp(0, totalLeads);
}

/// Simplified, unified registration status view for Sales Person Dashboard.
class PmSalesLeadStatus {
  static const String notRegistered = 'Not Registered';
  static const String registrationPending = 'Registration Pending';
  static const String registrationInProgress = 'Registration In Progress';
  static const String registeredSuccessfully = 'Registered Successfully';
  static const String correctionRequired = 'Correction Required';
  static const String registrationFailed = 'Registration Failed';

  static const List<String> allStatuses = [
    notRegistered,
    registrationPending,
    registrationInProgress,
    registeredSuccessfully,
    correctionRequired,
    registrationFailed,
  ];

  /// Maps internal Office workflow statuses to the 6 clear Sales Person statuses.
  static String labelFor(String dbStatus) {
    switch (dbStatus) {
      case PmRegistrationStatus.registeredSuccessfully:
      case 'Registered':
        return registeredSuccessfully;
      case PmRegistrationStatus.registrationInProgress:
        return registrationInProgress;
      case PmRegistrationStatus.correctionRequired:
        return correctionRequired;
      case PmRegistrationStatus.registrationFailed:
      case PmRegistrationStatus.registrationRejected:
        return registrationFailed;
      case PmRegistrationStatus.waitingForPortal:
      case PmRegistrationStatus.readyForRegistration:
      case PmRegistrationStatus.onHold:
        return registrationPending;
      case PmRegistrationStatus.documentsPending:
      case PmRegistrationStatus.documentsReceived:
      case PmRegistrationStatus.documentsComplete:
      default:
        return notRegistered;
    }
  }

  static Color colorFor(String salesStatus) {
    switch (salesStatus) {
      case registeredSuccessfully:
        return const Color(0xFF059669);
      case registrationInProgress:
        return const Color(0xFFEA580C);
      case registrationPending:
        return const Color(0xFF2563EB);
      case correctionRequired:
        return const Color(0xFFE11D48);
      case registrationFailed:
        return const Color(0xFFB91C1C);
      case notRegistered:
      default:
        return const Color(0xFFD97706);
    }
  }
}

class PmSalesPersonSummary {
  final int totalLeads;
  final int notRegistered;
  final int registrationPending;
  final int registrationInProgress;
  final int registeredSuccessfully;
  final int correctionRequired;
  final int registrationFailed;

  const PmSalesPersonSummary({
    this.totalLeads = 0,
    this.notRegistered = 0,
    this.registrationPending = 0,
    this.registrationInProgress = 0,
    this.registeredSuccessfully = 0,
    this.correctionRequired = 0,
    this.registrationFailed = 0,
  });
}

enum PmReportType {
  allCustomers('All Customer List'),
  villageWise('Village-wise Customer Report'),
  branchWise('Branch-wise Registration Report'),
  staffWise('Staff-wise Customer Report'),
  documentsPending('Documents Pending Report'),
  documentsComplete('Documents Complete Report'),
  portalWaitingList('Portal Waiting List'),
  readyForRegistration('Ready for Registration List'),
  registeredCustomers('Registered Customer Report'),
  cashCustomers('Cash Customer Report'),
  loanCustomers('Loan Customer Report'),
  loanPending('Loan Pending Report'),
  dateWiseRegistration('Date-wise Registration Report');

  final String title;
  const PmReportType(this.title);
}

