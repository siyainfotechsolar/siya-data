import 'package:flutter/material.dart';
import '../utils/consumer_no_utils.dart';
import '../utils/site_gps_helper.dart';
import '../services/workflow_engine.dart';

enum PriorityLevel {
  critical('CRITICAL', '31+ Days', 1),
  high('HIGH', '16–30 Days', 2),
  medium('MEDIUM', '8–15 Days', 3),
  normal('NORMAL', '0–7 Days', 4),
  processing('PROCESSING', 'Under Process', 5),
  none('NONE', 'Completed', 6);

  final String label;
  final String rangeLabel;
  final int rank;

  const PriorityLevel(this.label, this.rangeLabel, this.rank);

  Color get color {
    switch (this) {
      case PriorityLevel.critical:
        return const Color(0xFFDC2626);
      case PriorityLevel.high:
        return const Color(0xFFEA580C);
      case PriorityLevel.medium:
        return const Color(0xFFD97706);
      case PriorityLevel.normal:
        return const Color(0xFF16A34A);
      case PriorityLevel.processing:
        return const Color(0xFF2563EB);
      case PriorityLevel.none:
        return const Color(0xFF6B7280);
    }
  }

  static PriorityLevel fromDays(int days) {
    if (days >= 31) return PriorityLevel.critical;
    if (days >= 16) return PriorityLevel.high;
    if (days >= 8) return PriorityLevel.medium;
    return PriorityLevel.normal;
  }

  static PriorityLevel fromLabel(String label) {
    switch (label.toUpperCase()) {
      case 'CRITICAL':
        return PriorityLevel.critical;
      case 'HIGH':
        return PriorityLevel.high;
      case 'MEDIUM':
        return PriorityLevel.medium;
      case 'NORMAL':
        return PriorityLevel.normal;
      case 'PROCESSING':
        return PriorityLevel.processing;
      case 'NONE':
      default:
        return PriorityLevel.none;
    }
  }
}

class ConsumerRecord {
  final String? id;
  final String consumerNo;
  final String name;
  final String? mobile;
  final String? address;
  final String? applicationId;
  final String status;
  final String? remarks;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdBy;
  final String? updatedBy;
  final bool deleted;
  final DateTime? deletedAt;
  final String? deletedBy;
  // Smart Merge Metadata
  final bool isMerged;
  final String? mergedIntoId;
  final DateTime? mergedAt;
  final String? mergedBy;

  // --- Step 1: Application ---
  final String applicationStatus;
  final DateTime? applicationDate;
  final DateTime? submitDate;

  // --- Step 2: Agreement ---
  final bool agreementRequired;
  final String agreementStatus; // 'Pending', 'Uploaded', 'Verified', 'Rejected'
  final String? agreementDocUrl;
  final DateTime? agreementDate;

  // --- Step 3: Loan Decision & Smart Loan Re-Apply Workflow ---
  final String loanRequired; // 'Yes', 'No'
  final String loanStatus; // 'Not Required', 'Pending', 'Applied', 'Under Process', 'Approved', 'Rejected'
  final DateTime? loanAppliedDate;
  final DateTime? loanApprovedDate;
  final String loanSubStage; // 'Loan Applied', 'Loan File Ready', 'File at Bank', 'Loan Rejected', 'Correction Required', 'Re-Apply Loan', 'Loan Approved', '1st Installment', '2nd Installment'
  final int loanReapplyCount;
  final String? rejectionReason;
  final String? bankRemarks;
  final String? correctionRequired;
  final DateTime? rejectionDate;
  final DateTime? lastReapplyDate;
  final List<Map<String, dynamic>> loanAttempts;


  // --- Step 4: Installation ---
  final String installationStatus; // 'Not Started', 'Scheduled', 'Installation Pending', 'Structure Pending', 'Panel Pending', 'Wiring Pending', 'Installation Completed'
  final DateTime? installationDate;
  final String? installerTeam;
  final String? installationPhotosUrl;

  // --- Step 5: RTS / Net Meter ---
  final String rtsStatus; // 'Not Started', 'Application Pending', 'Applied', 'Meter Pending', 'Inspection Pending', 'Completed', 'Rejected'
  final String? rtsApplicationId;
  final DateTime? rtsDate;
  final DateTime? rtsCompletionDate;

  // --- Step 6: Subsidy ---
  final String subsidyStatus; // 'Not Applied', 'Applied', 'Under Process', 'Pending', 'Approved', 'Received', 'Rejected'
  final DateTime? subsidyAppliedDate;
  final DateTime? subsidyApprovedDate;
  final DateTime? subsidyReceivedDate;

  final String customerWorkState; // 'ACTIVE', 'ON_HOLD', 'NO_ACTION_REQUIRED', 'COMPLETED'
  final String? noActionReason;
  final DateTime? noActionDate;
  final String? noActionBy;
  final String? noActionByName;
  final String? holdReason;
  final DateTime? holdDate;
  final String? holdRemarks;
  final DateTime? expectedFollowupDate;
  final DateTime? followupDate;
  final String? followupReason;
  final String? followupRemarks;
  final String? lastFollowupResult;
  final bool hasActiveFollowup;
  final String? assignedStaff;

  // --- Step 7: Payment Tracking (Simple & Clean Payment Module) ---
  final double totalAmount;
  final double paidAmount;
  final double pendingAmount;
  final double additionalPaidAmount;
  final double firstPaymentAmount;
  final double secondPaymentAmount;
  final double firstPaymentReceived;
  final double secondPaymentReceived;
  final double loanSanctionedAmount; // Loan Approved Amount from bank
  final String paymentStatus; // 'Pending', 'Partially Paid', 'Paid', 'Overdue', 'Refunded', 'Cancelled'
  final DateTime? paymentDueDate;
  final String siteType; // 'Subsidy', 'Non-Subsidy'
  final String? systemCapacity; // e.g. '3 kW', '5 kW'
  final String? systemType; // e.g. 'On-Grid', 'Off-Grid', 'Hybrid', 'Solar Pump'
  final String? villageCity;

  // --- Site GPS Location ---
  final double? siteLatitude;
  final double? siteLongitude;
  final double? siteGpsAccuracyMeters;
  final String? siteGpsSource; // 'gps' | 'manual'
  final DateTime? siteGpsCapturedAt;
  final String? siteGpsCapturedBy;
  final String? siteGpsCapturedByName;

  // --- Data Collector Site Attribution ---
  final DateTime? dataCollectedAt;
  final String? dataCollectorId;
  final String? dataCollectorName;
  final bool inverterCollectionRequired;

  bool get isDeleted => deleted;
  bool get hasSiteGps =>
      siteLatitude != null &&
      siteLongitude != null &&
      !(siteLatitude == 0 && siteLongitude == 0);
  bool get isDataCollected => dataCollectedAt != null || hasSiteGps;
  String? get googleMapsViewUrl =>
      hasSiteGps ? SiteGpsHelper.buildGoogleMapsViewUrl(siteLatitude!, siteLongitude!) : null;
  String? get googleMapsNavigateUrl =>
      hasSiteGps ? SiteGpsHelper.buildGoogleMapsNavigateUrl(siteLatitude!, siteLongitude!) : null;
  String get displayVillage =>
      SiteGpsHelper.resolveVillage(villageCity: villageCity, address: address);
  bool get isLoanCustomer => loanRequired.trim().toLowerCase() == 'yes';
  bool get isNonSubsidy => siteType.trim().toLowerCase() == 'non-subsidy';
  bool get isSubsidy => !isNonSubsidy;
  double get firstPaymentPending => (firstPaymentAmount - firstPaymentReceived).clamp(0.0, double.infinity);
  double get secondPaymentPending => (secondPaymentAmount - secondPaymentReceived).clamp(0.0, double.infinity);

  /// Numerical capacity in kW extracted from systemCapacity or remarks
  double get capacityKw {
    if (systemCapacity != null && systemCapacity!.trim().isNotEmpty) {
      final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(systemCapacity!);
      if (m != null) {
        final val = double.tryParse(m.group(1)!);
        if (val != null) return val;
      }
    }
    if (remarks != null && remarks!.trim().isNotEmpty) {
      final m = RegExp(r'(\d+(?:\.\d+)?)\s*(?:kw|kW|KW|Kw)').firstMatch(remarks!);
      if (m != null) {
        final val = double.tryParse(m.group(1)!);
        if (val != null) return val;
      }
    }
    return 3.0;
  }

  /// Above 6 kW requires 3-Phase (415V, 50Hz) connection
  bool get isThreePhase => capacityKw > 6.0;

  /// Electrical phase label: '3-Phase' if capacity > 6 kW, otherwise '1-Phase'
  String get electricalPhase => isThreePhase ? '3-Phase' : '1-Phase';

  /// Complete electrical rating string
  String get phaseVoltage => isThreePhase ? '3-Phase 415V, 50Hz' : '1-Phase 230V, 50Hz';

  /// DCR (Domestic Content Requirement) fulfillment is required ONLY for Subsidy sites.
  /// Non-subsidy sites (including > 6 kW non-subsidy) do NOT require DCR panels or undertaking.
  bool get isDcrRequired => !isNonSubsidy;

  ConsumerRecord({
    this.id,
    required this.consumerNo,
    required this.name,
    this.mobile,
    this.address,
    this.applicationId,
    this.status = 'Pending',
    this.remarks,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
    this.updatedBy,
    this.deleted = false,
    this.deletedAt,
    this.deletedBy,
    this.customerWorkState = 'ACTIVE',
    this.noActionReason,
    this.noActionDate,
    this.noActionBy,
    this.noActionByName,
    this.holdReason,
    this.holdDate,
    this.holdRemarks,
    this.expectedFollowupDate,
    this.followupDate,
    this.followupReason,
    this.followupRemarks,
    this.lastFollowupResult,
    this.hasActiveFollowup = false,
    this.assignedStaff,
    // Smart Merge
    this.isMerged = false,
    this.mergedIntoId,
    this.mergedAt,
    this.mergedBy,
    // Step 1
    this.applicationStatus = 'Submitted',
    this.applicationDate,
    this.submitDate,
    // Step 2
    this.agreementRequired = true,
    this.agreementStatus = 'Pending',
    this.agreementDocUrl,
    this.agreementDate,
    // Step 3
    this.loanRequired = 'No',
    this.loanStatus = 'Not Required',
    this.loanAppliedDate,
    this.loanApprovedDate,
    this.loanSubStage = 'Loan Applied',
    this.loanReapplyCount = 0,
    this.rejectionReason,
    this.bankRemarks,
    this.correctionRequired,
    this.rejectionDate,
    this.lastReapplyDate,
    this.loanAttempts = const [],
    // Step 4
    this.installationStatus = 'Not Started',
    this.installationDate,
    this.installerTeam,
    this.installationPhotosUrl,
    // Step 5
    this.rtsStatus = 'Not Started',
    this.rtsApplicationId,
    this.rtsDate,
    this.rtsCompletionDate,
    // Step 6
    this.subsidyStatus = 'Not Applied',
    this.subsidyAppliedDate,
    this.subsidyApprovedDate,
    this.subsidyReceivedDate,
    // Step 7: Payment Tracking
    this.totalAmount = 0.0,
    this.paidAmount = 0.0,
    this.pendingAmount = 0.0,
    this.additionalPaidAmount = 0.0,
    this.firstPaymentAmount = 0.0,
    this.secondPaymentAmount = 0.0,
    this.firstPaymentReceived = 0.0,
    this.secondPaymentReceived = 0.0,
    this.loanSanctionedAmount = 0.0,
    this.paymentStatus = 'Pending',
    this.paymentDueDate,
    this.siteType = 'Subsidy',
    this.systemCapacity,
    this.systemType,
    this.villageCity,
    this.siteLatitude,
    this.siteLongitude,
    this.siteGpsAccuracyMeters,
    this.siteGpsSource,
    this.siteGpsCapturedAt,
    this.siteGpsCapturedBy,
    this.siteGpsCapturedByName,
    this.dataCollectedAt,
    this.dataCollectorId,
    this.dataCollectorName,
    this.inverterCollectionRequired = false,
  });

  // --- Computed Normalized Keys & Priority Engine ---

  /// Normalized Consumer Number for duplicate matching and deduplication
  String get normalizedConsumerNo => ConsumerNoNormalizer.normalize(consumerNo);

  /// Calendar-date difference between current date and submit date
  int get applicationDays {
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final start = submitDate ?? createdAt ?? now;
    final startDate = DateTime(start.year, start.month, start.day);

    if (startDate.isAfter(todayDate)) {
      return 0;
    }
    return todayDate.difference(startDate).inDays;
  }

  /// Intelligent Action Required step
  String get actionRequired => WorkflowEngine.getActionRequired(this);

  /// Useful Next Action for staff
  String get nextAction => WorkflowEngine.getNextAction(this);

  /// Days spent in the current work stage
  int get daysInCurrentStage => WorkflowEngine.getDaysInCurrentStage(this);

  /// Intelligent Priority Category
  String get priorityCategory => WorkflowEngine.getPriorityCategory(this);

  /// Compatibility getters for offline caching & search
  String? get village => address;
  String? get assignedStaffId => assignedStaff;
  String? get assignedStaffName => null;

  /// True if submit date is set in the future
  bool get isSubmitDateFuture {
    if (submitDate == null) return false;
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final sDate = DateTime(submitDate!.year, submitDate!.month, submitDate!.day);
    return sDate.isAfter(todayDate);
  }

  /// State helpers for 3 operational states
  bool get isNoActionRequired => customerWorkState.toUpperCase() == 'NO_ACTION_REQUIRED' || customerWorkState.toUpperCase() == 'ON_HOLD';
  bool get isHold => isNoActionRequired;
  bool get isCompletedState => customerWorkState.toUpperCase() == 'COMPLETED' || overallStage == 'Completed';
  bool get isActiveWorkState => !isHold && !isCompletedState;

  /// Explicit Current Sub-Stage (Agreement status, Loan sub-stage, Installation status, RTS status, Subsidy status, or Completed)
  String get currentSubStage {
    final stage = overallStage;
    switch (stage) {
      case 'Agreement':
        return agreementStatus;
      case 'Loan':
        return loanSubStage.isNotEmpty ? loanSubStage : loanStatus;
      case 'Installation':
        return installationStatus;
      case 'RTS':
        return rtsStatus;
      case 'Subsidy':
        return subsidyStatus;
      case 'Completed':
      default:
        return 'Completed';
    }
  }

  /// Follow-up timing classification helpers
  bool get isFollowupToday {
    if (followupDate == null || !hasActiveFollowup) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fDate = DateTime(followupDate!.year, followupDate!.month, followupDate!.day);
    return fDate.isAtSameMomentAs(today);
  }

  bool get isFollowupOverdue {
    if (followupDate == null || !hasActiveFollowup) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fDate = DateTime(followupDate!.year, followupDate!.month, followupDate!.day);
    return fDate.isBefore(today);
  }

  bool get isFollowupUpcoming {
    if (followupDate == null || !hasActiveFollowup) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fDate = DateTime(followupDate!.year, followupDate!.month, followupDate!.day);
    return fDate.isAfter(today);
  }

  // --- Payment status helpers ---
  bool get isPaymentOverdue {
    if (paymentDueDate == null || pendingAmount <= 0) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(paymentDueDate!.year, paymentDueDate!.month, paymentDueDate!.day);
    return due.isBefore(today);
  }

  bool get isPaymentPending => pendingAmount > 0;

  /// Dynamic priority level derived from Workflow Stage/Status first, Application Days second
  PriorityLevel get priorityLevel {
    if (isCompletedState || isNoActionRequired || WorkflowEngine.isWorkCompleted(this) || overallStage == 'Completed') {
      return PriorityLevel.none;
    }
    final subSt = subsidyStatus.trim().toLowerCase();
    if (WorkflowEngine.isRtsCompleted(this) &&
        (subSt == 'applied' ||
         subSt == 'under process' ||
         subSt == 'approved' ||
         subSt == 'subsidy request' ||
         subSt == 'pending' ||
         subSt == 'dcr created' ||
         subSt == 'pm surya ghar updated' ||
         subSt == 'pm suryghar updated' ||
         subSt == 'install ack' ||
         subSt == 'installation ack') &&
        subSt != 'received' &&
        subSt != 'done') {
      return PriorityLevel.processing;
    }
    return PriorityLevel.fromDays(applicationDays);
  }

  /// Priority string label ('None', 'Processing', 'CRITICAL', 'HIGH', 'MEDIUM', 'NORMAL')
  String get priority {
    if (isCompletedState || isNoActionRequired || priorityLevel == PriorityLevel.none) return 'None';
    if (priorityLevel == PriorityLevel.processing) return 'Processing';
    return priorityLevel.label;
  }

  /// Returns true if record requires active operational work (excluding Completed, Subsidy Received, Cancelled, and Merged records)
  bool get isActiveApplication {
    if (deleted || isMerged) return false;
    if (isCompletedState || isNoActionRequired || WorkflowEngine.isWorkCompleted(this) || overallStage == 'Completed') return false;
    final st = status.trim().toLowerCase();
    final appSt = applicationStatus.trim().toLowerCase();
    final subSt = subsidyStatus.trim().toLowerCase();
    return st != 'completed' &&
        st != 'cancelled' &&
        appSt != 'completed' &&
        appSt != 'cancelled' &&
        subSt != 'received' &&
        subSt != 'completed' &&
        subSt != 'done';
  }

  bool get isActiveWork => isActiveApplication;

  // --- Computed Business Logic & Workflow Rules ---

  bool get isLoanSatisfied => WorkflowEngine.isLoanCompleted(this);

  bool get canCompleteInstallation => WorkflowEngine.isAgreementCompleted(this) && isLoanSatisfied;

  bool get canStartRts => WorkflowEngine.isInstallationCompleted(this);

  bool get canStartSubsidy => WorkflowEngine.isRtsCompleted(this);

  bool get isFullyCompleted => WorkflowEngine.isSubsidyCompleted(this);

  String get overallStage => WorkflowEngine.getCurrentWorkStage(this);

  /// Human-readable current status derived from workflow stage and status
  String get currentStatus => WorkflowEngine.getCurrentWorkStatus(this);

  factory ConsumerRecord.fromJson(Map<String, dynamic> json) {
    return ConsumerRecord(
      id: json['id'] as String?,
      consumerNo: json['consumer_no'] as String? ?? '',
      name: json['name'] as String? ?? '',
      mobile: json['mobile'] as String?,
      address: json['address'] as String?,
      applicationId: json['application_id'] as String?,
      status: json['status'] as String? ?? 'Pending',
      remarks: json['remarks'] as String?,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at']) : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at']) : null,
      createdBy: json['created_by'] as String?,
      updatedBy: json['updated_by'] as String?,
      deleted: json['deleted'] as bool? ?? false,
      deletedAt: json['deleted_at'] != null ? DateTime.tryParse(json['deleted_at']) : null,
      deletedBy: json['deleted_by'] as String?,
      // Smart Merge
      isMerged: json['is_merged'] as bool? ?? false,
      mergedIntoId: json['merged_into_id'] as String?,
      mergedAt: json['merged_at'] != null ? DateTime.tryParse(json['merged_at']) : null,
      mergedBy: json['merged_by'] as String?,
      // Step 1
      applicationStatus: json['application_status'] as String? ?? 'Submitted',
      applicationDate: json['application_date'] != null ? DateTime.tryParse(json['application_date']) : null,
      submitDate: json['submit_date'] != null ? DateTime.tryParse(json['submit_date']) : null,
      // Step 2
      agreementRequired: json['agreement_required'] as bool? ?? true,
      agreementStatus: json['agreement_status'] as String? ?? 'Pending',
      agreementDocUrl: json['agreement_doc_url'] as String?,
      agreementDate: json['agreement_date'] != null ? DateTime.tryParse(json['agreement_date']) : null,
      // Step 3
      loanRequired: json['loan_required'] as String? ?? 'No',
      loanStatus: json['loan_status'] as String? ?? 'Not Required',
      loanAppliedDate: json['loan_applied_date'] != null ? DateTime.tryParse(json['loan_applied_date']) : null,
      loanApprovedDate: json['loan_approved_date'] != null ? DateTime.tryParse(json['loan_approved_date']) : null,
      loanSubStage: json['loan_sub_stage'] as String? ?? 'Loan Applied',
      loanReapplyCount: json['loan_reapply_count'] as int? ?? 0,
      rejectionReason: json['rejection_reason'] as String?,
      bankRemarks: json['bank_remarks'] as String?,
      correctionRequired: json['correction_required'] as String?,
      rejectionDate: json['rejection_date'] != null ? DateTime.tryParse(json['rejection_date']) : null,
      lastReapplyDate: json['last_reapply_date'] != null ? DateTime.tryParse(json['last_reapply_date']) : null,
      loanAttempts: json['loan_attempts'] != null ? List<Map<String, dynamic>>.from(json['loan_attempts'] as List) : const [],
      // Step 4
      installationStatus: json['installation_status'] as String? ?? 'Not Started',
      installationDate: json['installation_date'] != null ? DateTime.tryParse(json['installation_date']) : null,
      installerTeam: json['installer_team'] as String?,
      installationPhotosUrl: json['installation_photos_url'] as String?,
      // Step 5
      rtsStatus: json['rts_status'] as String? ?? 'Not Started',
      rtsApplicationId: json['rts_application_id'] as String?,
      rtsDate: json['rts_date'] != null ? DateTime.tryParse(json['rts_date']) : null,
      rtsCompletionDate: json['rts_completion_date'] != null ? DateTime.tryParse(json['rts_completion_date']) : null,
      // Step 6
      subsidyStatus: json['subsidy_status'] as String? ?? 'Not Applied',
      subsidyAppliedDate: json['subsidy_applied_date'] != null ? DateTime.tryParse(json['subsidy_applied_date']) : null,
      subsidyApprovedDate: json['subsidy_approved_date'] != null ? DateTime.tryParse(json['subsidy_approved_date']) : null,
      subsidyReceivedDate: json['subsidy_received_date'] != null ? DateTime.tryParse(json['subsidy_received_date']) : null,
      customerWorkState: json['customer_work_state'] as String? ?? 'ACTIVE',
      noActionReason: json['no_action_reason'] as String? ?? json['hold_reason'] as String?,
      noActionDate: json['no_action_date'] != null
          ? DateTime.tryParse(json['no_action_date'])
          : (json['hold_date'] != null ? DateTime.tryParse(json['hold_date']) : null),
      noActionBy: json['no_action_by'] as String?,
      noActionByName: json['no_action_by_name'] as String?,
      holdReason: json['hold_reason'] as String? ?? json['no_action_reason'] as String?,
      holdDate: json['hold_date'] != null
          ? DateTime.tryParse(json['hold_date'])
          : (json['no_action_date'] != null ? DateTime.tryParse(json['no_action_date']) : null),
      holdRemarks: json['hold_remarks'] as String?,
      expectedFollowupDate: json['expected_followup_date'] != null ? DateTime.tryParse(json['expected_followup_date']) : null,
      followupDate: json['followup_date'] != null ? DateTime.tryParse(json['followup_date']) : null,
      followupReason: json['followup_reason'] as String?,
      followupRemarks: json['followup_remarks'] as String?,
      lastFollowupResult: json['last_followup_result'] as String?,
      hasActiveFollowup: json['has_active_followup'] as bool? ?? (json['followup_date'] != null),
      assignedStaff: json['assigned_staff'] as String? ?? json['installer_team'] as String?,
      // Step 7: Payment Tracking
      totalAmount: (json['total_amount'] is num)
          ? (json['total_amount'] as num).toDouble()
          : double.tryParse(json['total_amount']?.toString() ?? '0') ?? 0.0,
      paidAmount: (json['paid_amount'] is num)
          ? (json['paid_amount'] as num).toDouble()
          : double.tryParse(json['paid_amount']?.toString() ?? '0') ?? 0.0,
      pendingAmount: (json['pending_amount'] is num)
          ? (json['pending_amount'] as num).toDouble()
          : double.tryParse(json['pending_amount']?.toString() ?? '0') ?? 0.0,
      additionalPaidAmount: (json['additional_paid_amount'] is num)
          ? (json['additional_paid_amount'] as num).toDouble()
          : double.tryParse(json['additional_paid_amount']?.toString() ?? '0') ?? 0.0,
      firstPaymentAmount: (json['first_payment_amount'] is num)
          ? (json['first_payment_amount'] as num).toDouble()
          : double.tryParse(json['first_payment_amount']?.toString() ?? '0') ?? 0.0,
      secondPaymentAmount: (json['second_payment_amount'] is num)
          ? (json['second_payment_amount'] as num).toDouble()
          : double.tryParse(json['second_payment_amount']?.toString() ?? '0') ?? 0.0,
      firstPaymentReceived: (json['first_payment_received'] is num)
          ? (json['first_payment_received'] as num).toDouble()
          : double.tryParse(json['first_payment_received']?.toString() ?? '0') ?? 0.0,
      secondPaymentReceived: (json['second_payment_received'] is num)
          ? (json['second_payment_received'] as num).toDouble()
          : double.tryParse(json['second_payment_received']?.toString() ?? '0') ?? 0.0,
      loanSanctionedAmount: (json['loan_sanctioned_amount'] is num)
          ? (json['loan_sanctioned_amount'] as num).toDouble()
          : double.tryParse(json['loan_sanctioned_amount']?.toString() ?? '0') ?? 0.0,
      paymentStatus: json['payment_status'] as String? ?? 'Pending',
      paymentDueDate: json['payment_due_date'] != null
          ? DateTime.tryParse(json['payment_due_date'].toString())
          : null,
      siteType: json['site_type'] as String? ?? 'Subsidy',
      systemCapacity: json['system_capacity'] as String?,
      systemType: json['system_type'] as String?,
      villageCity: json['village_city'] as String?,
      siteLatitude: (json['site_latitude'] is num)
          ? (json['site_latitude'] as num).toDouble()
          : double.tryParse(json['site_latitude']?.toString() ?? ''),
      siteLongitude: (json['site_longitude'] is num)
          ? (json['site_longitude'] as num).toDouble()
          : double.tryParse(json['site_longitude']?.toString() ?? ''),
      siteGpsAccuracyMeters: (json['site_gps_accuracy_meters'] is num)
          ? (json['site_gps_accuracy_meters'] as num).toDouble()
          : double.tryParse(json['site_gps_accuracy_meters']?.toString() ?? ''),
      siteGpsSource: json['site_gps_source'] as String?,
      siteGpsCapturedAt: json['site_gps_captured_at'] != null
          ? DateTime.tryParse(json['site_gps_captured_at'].toString())
          : null,
      siteGpsCapturedBy: json['site_gps_captured_by'] as String?,
      siteGpsCapturedByName: json['site_gps_captured_by_name'] as String?,
      dataCollectedAt: json['data_collected_at'] != null
          ? DateTime.tryParse(json['data_collected_at'].toString())
          : null,
      dataCollectorId: json['data_collector_id'] as String?,
      dataCollectorName: json['data_collector_name'] as String?,
      inverterCollectionRequired:
          json['inverter_collection_required'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson({bool includeId = false}) {
    final map = <String, dynamic>{
      'consumer_no': consumerNo.trim(),
      'name': name.trim(),
      'mobile': mobile?.trim(),
      'address': address?.trim(),
      'application_id': applicationId?.trim(),
      'status': status,
      'remarks': remarks?.trim(),
      'deleted': deleted,
      'customer_work_state': customerWorkState,
      'no_action_reason': noActionReason?.trim(),
      'no_action_by': noActionBy?.trim(),
      'no_action_by_name': noActionByName?.trim(),
      'hold_reason': (holdReason ?? noActionReason)?.trim(),
      'hold_remarks': holdRemarks?.trim(),
      'followup_reason': followupReason?.trim(),
      'followup_remarks': followupRemarks?.trim(),
      'last_followup_result': lastFollowupResult?.trim(),
      'has_active_followup': hasActiveFollowup,
      'assigned_staff': assignedStaff?.trim(),
      'application_status': applicationStatus,
      'agreement_required': agreementRequired,
      'agreement_status': agreementStatus,
      'agreement_doc_url': agreementDocUrl?.trim(),
      'loan_required': loanRequired,
      'loan_status': loanStatus,
      'loan_sub_stage': loanSubStage,
      'loan_reapply_count': loanReapplyCount,
      'rejection_reason': rejectionReason?.trim(),
      'bank_remarks': bankRemarks?.trim(),
      'correction_required': correctionRequired?.trim(),
      'loan_attempts': loanAttempts,
      'installation_status': installationStatus,
      'installer_team': installerTeam?.trim(),
      'installation_photos_url': installationPhotosUrl?.trim(),
      'rts_status': rtsStatus,
      'rts_application_id': rtsApplicationId?.trim(),
      'subsidy_status': subsidyStatus,
      // Step 7: Payment Tracking
      'loan_sanctioned_amount': loanSanctionedAmount,
      'total_amount': totalAmount,
      'paid_amount': paidAmount,
      'pending_amount': pendingAmount,
      'payment_status': paymentStatus,
      'site_type': siteType,
      'system_capacity': systemCapacity,
      'system_type': systemType,
    };

    if (villageCity != null && villageCity!.trim().isNotEmpty) {
      map['village_city'] = villageCity!.trim();
    }
    if (siteLatitude != null) map['site_latitude'] = siteLatitude;
    if (siteLongitude != null) map['site_longitude'] = siteLongitude;
    if (siteGpsAccuracyMeters != null) map['site_gps_accuracy_meters'] = siteGpsAccuracyMeters;
    if (siteGpsSource != null && siteGpsSource!.trim().isNotEmpty) {
      map['site_gps_source'] = siteGpsSource!.trim();
    }
    if (siteGpsCapturedAt != null) {
      map['site_gps_captured_at'] = siteGpsCapturedAt!.toUtc().toIso8601String();
    }
    if (siteGpsCapturedBy != null && siteGpsCapturedBy!.trim().isNotEmpty) {
      map['site_gps_captured_by'] = siteGpsCapturedBy!.trim();
    }
    if (siteGpsCapturedByName != null && siteGpsCapturedByName!.trim().isNotEmpty) {
      map['site_gps_captured_by_name'] = siteGpsCapturedByName!.trim();
    }

    if (paymentDueDate != null) map['payment_due_date'] = paymentDueDate!.toIso8601String().split('T')[0];

    if (applicationDate != null) map['application_date'] = applicationDate!.toUtc().toIso8601String();
    if (submitDate != null) map['submit_date'] = submitDate!.toUtc().toIso8601String();
    if (agreementDate != null) map['agreement_date'] = agreementDate!.toUtc().toIso8601String();
    if (loanAppliedDate != null) map['loan_applied_date'] = loanAppliedDate!.toUtc().toIso8601String();
    if (loanApprovedDate != null) map['loan_approved_date'] = loanApprovedDate!.toUtc().toIso8601String();
    if (rejectionDate != null) map['rejection_date'] = rejectionDate!.toUtc().toIso8601String();
    if (lastReapplyDate != null) map['last_reapply_date'] = lastReapplyDate!.toUtc().toIso8601String();
    if (installationDate != null) map['installation_date'] = installationDate!.toUtc().toIso8601String();
    if (rtsDate != null) map['rts_date'] = rtsDate!.toUtc().toIso8601String();
    if (rtsCompletionDate != null) map['rts_completion_date'] = rtsCompletionDate!.toUtc().toIso8601String();
    if (subsidyAppliedDate != null) map['subsidy_applied_date'] = subsidyAppliedDate!.toUtc().toIso8601String();
    if (subsidyApprovedDate != null) map['subsidy_approved_date'] = subsidyApprovedDate!.toUtc().toIso8601String();
    if (subsidyReceivedDate != null) map['subsidy_received_date'] = subsidyReceivedDate!.toUtc().toIso8601String();
    if (expectedFollowupDate != null) map['expected_followup_date'] = expectedFollowupDate!.toIso8601String().split('T')[0];
    if (followupDate != null) map['followup_date'] = followupDate!.toIso8601String().split('T')[0];
    if (noActionDate != null) {
      map['no_action_date'] = noActionDate!.toUtc().toIso8601String();
      map['hold_date'] = noActionDate!.toUtc().toIso8601String();
    } else if (holdDate != null) {
      map['no_action_date'] = holdDate!.toUtc().toIso8601String();
      map['hold_date'] = holdDate!.toUtc().toIso8601String();
    }

    map['is_merged'] = isMerged;
    if (mergedIntoId != null) map['merged_into_id'] = mergedIntoId;
    if (mergedAt != null) map['merged_at'] = mergedAt!.toUtc().toIso8601String();
    if (mergedBy != null) map['merged_by'] = mergedBy;

    if (deletedAt != null) map['deleted_at'] = deletedAt!.toUtc().toIso8601String();
    if (deletedBy != null) map['deleted_by'] = deletedBy;
    if (includeId && id != null) map['id'] = id;
    return map;
  }

  ConsumerRecord copyWith({
    String? id,
    String? consumerNo,
    String? name,
    String? mobile,
    String? address,
    String? applicationId,
    String? status,
    String? remarks,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdBy,
    String? updatedBy,
    bool? deleted,
    DateTime? deletedAt,
    String? deletedBy,
    bool clearDeletedMetadata = false,
    String? customerWorkState,
    String? noActionReason,
    DateTime? noActionDate,
    String? noActionBy,
    String? noActionByName,
    String? holdReason,
    DateTime? holdDate,
    String? holdRemarks,
    DateTime? expectedFollowupDate,
    DateTime? followupDate,
    String? followupReason,
    String? followupRemarks,
    String? lastFollowupResult,
    bool? hasActiveFollowup,
    bool clearNoAction = false,
    bool clearFollowup = false,
    String? assignedStaff,
    bool? isMerged,
    String? mergedIntoId,
    DateTime? mergedAt,
    String? mergedBy,
    String? applicationStatus,
    DateTime? applicationDate,
    DateTime? submitDate,
    bool? agreementRequired,
    String? agreementStatus,
    String? agreementDocUrl,
    DateTime? agreementDate,
    String? loanRequired,
    String? loanStatus,
    DateTime? loanAppliedDate,
    DateTime? loanApprovedDate,
    String? loanSubStage,
    int? loanReapplyCount,
    String? rejectionReason,
    String? bankRemarks,
    String? correctionRequired,
    DateTime? rejectionDate,
    DateTime? lastReapplyDate,
    List<Map<String, dynamic>>? loanAttempts,
    String? installationStatus,
    DateTime? installationDate,
    String? installerTeam,
    String? installationPhotosUrl,
    String? rtsStatus,
    String? rtsApplicationId,
    DateTime? rtsDate,
    DateTime? rtsCompletionDate,
    String? subsidyStatus,
    DateTime? subsidyAppliedDate,
    DateTime? subsidyApprovedDate,
    DateTime? subsidyReceivedDate,
    // Step 7: Payment Tracking
    double? totalAmount,
    double? paidAmount,
    double? pendingAmount,
    double? additionalPaidAmount,
    double? firstPaymentAmount,
    double? secondPaymentAmount,
    double? firstPaymentReceived,
    double? secondPaymentReceived,
    double? loanSanctionedAmount,
    String? paymentStatus,
    DateTime? paymentDueDate,
    String? siteType,
    String? systemCapacity,
    String? systemType,
    String? villageCity,
    double? siteLatitude,
    double? siteLongitude,
    double? siteGpsAccuracyMeters,
    String? siteGpsSource,
    DateTime? siteGpsCapturedAt,
    String? siteGpsCapturedBy,
    String? siteGpsCapturedByName,
    DateTime? dataCollectedAt,
    String? dataCollectorId,
    String? dataCollectorName,
  }) {
    return ConsumerRecord(
      id: id ?? this.id,
      consumerNo: consumerNo ?? this.consumerNo,
      name: name ?? this.name,
      mobile: mobile ?? this.mobile,
      address: address ?? this.address,
      applicationId: applicationId ?? this.applicationId,
      status: status ?? this.status,
      remarks: remarks ?? this.remarks,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
      updatedBy: updatedBy ?? this.updatedBy,
      deleted: deleted ?? this.deleted,
      deletedAt: clearDeletedMetadata ? null : (deletedAt ?? this.deletedAt),
      deletedBy: clearDeletedMetadata ? null : (deletedBy ?? this.deletedBy),
      customerWorkState: customerWorkState ?? this.customerWorkState,
      noActionReason: clearNoAction ? null : (noActionReason ?? this.noActionReason),
      noActionDate: clearNoAction ? null : (noActionDate ?? this.noActionDate),
      noActionBy: clearNoAction ? null : (noActionBy ?? this.noActionBy),
      noActionByName: clearNoAction ? null : (noActionByName ?? this.noActionByName),
      holdReason: clearNoAction ? null : (holdReason ?? this.holdReason),
      holdDate: clearNoAction ? null : (holdDate ?? this.holdDate),
      holdRemarks: clearNoAction ? null : (holdRemarks ?? this.holdRemarks),
      expectedFollowupDate: clearNoAction ? null : (expectedFollowupDate ?? this.expectedFollowupDate),
      followupDate: clearFollowup ? null : (followupDate ?? this.followupDate),
      followupReason: clearFollowup ? null : (followupReason ?? this.followupReason),
      followupRemarks: clearFollowup ? null : (followupRemarks ?? this.followupRemarks),
      lastFollowupResult: clearFollowup ? null : (lastFollowupResult ?? this.lastFollowupResult),
      hasActiveFollowup: clearFollowup ? false : (hasActiveFollowup ?? this.hasActiveFollowup),
      assignedStaff: assignedStaff ?? this.assignedStaff,
      isMerged: isMerged ?? this.isMerged,
      mergedIntoId: mergedIntoId ?? this.mergedIntoId,
      mergedAt: mergedAt ?? this.mergedAt,
      mergedBy: mergedBy ?? this.mergedBy,
      applicationStatus: applicationStatus ?? this.applicationStatus,
      applicationDate: applicationDate ?? this.applicationDate,
      submitDate: submitDate ?? this.submitDate,
      agreementRequired: agreementRequired ?? this.agreementRequired,
      agreementStatus: agreementStatus ?? this.agreementStatus,
      agreementDocUrl: agreementDocUrl ?? this.agreementDocUrl,
      agreementDate: agreementDate ?? this.agreementDate,
      loanRequired: loanRequired ?? this.loanRequired,
      loanStatus: loanStatus ?? this.loanStatus,
      loanAppliedDate: loanAppliedDate ?? this.loanAppliedDate,
      loanApprovedDate: loanApprovedDate ?? this.loanApprovedDate,
      loanSubStage: loanSubStage ?? this.loanSubStage,
      loanReapplyCount: loanReapplyCount ?? this.loanReapplyCount,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      bankRemarks: bankRemarks ?? this.bankRemarks,
      correctionRequired: correctionRequired ?? this.correctionRequired,
      rejectionDate: rejectionDate ?? this.rejectionDate,
      lastReapplyDate: lastReapplyDate ?? this.lastReapplyDate,
      loanAttempts: loanAttempts ?? this.loanAttempts,
      installationStatus: installationStatus ?? this.installationStatus,
      installationDate: installationDate ?? this.installationDate,
      installerTeam: installerTeam ?? this.installerTeam,
      installationPhotosUrl: installationPhotosUrl ?? this.installationPhotosUrl,
      rtsStatus: rtsStatus ?? this.rtsStatus,
      rtsApplicationId: rtsApplicationId ?? this.rtsApplicationId,
      rtsDate: rtsDate ?? this.rtsDate,
      rtsCompletionDate: rtsCompletionDate ?? this.rtsCompletionDate,
      subsidyStatus: subsidyStatus ?? this.subsidyStatus,
      subsidyAppliedDate: subsidyAppliedDate ?? this.subsidyAppliedDate,
      subsidyApprovedDate: subsidyApprovedDate ?? this.subsidyApprovedDate,
      subsidyReceivedDate: subsidyReceivedDate ?? this.subsidyReceivedDate,
      // Step 7: Payment Tracking
      totalAmount: totalAmount ?? this.totalAmount,
      paidAmount: paidAmount ?? this.paidAmount,
      pendingAmount: pendingAmount ?? this.pendingAmount,
      additionalPaidAmount: additionalPaidAmount ?? this.additionalPaidAmount,
      firstPaymentAmount: firstPaymentAmount ?? this.firstPaymentAmount,
      secondPaymentAmount: secondPaymentAmount ?? this.secondPaymentAmount,
      firstPaymentReceived: firstPaymentReceived ?? this.firstPaymentReceived,
      secondPaymentReceived: secondPaymentReceived ?? this.secondPaymentReceived,
      loanSanctionedAmount: loanSanctionedAmount ?? this.loanSanctionedAmount,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentDueDate: paymentDueDate ?? this.paymentDueDate,
      siteType: siteType ?? this.siteType,
      systemCapacity: systemCapacity ?? this.systemCapacity,
      systemType: systemType ?? this.systemType,
      villageCity: villageCity ?? this.villageCity,
      siteLatitude: siteLatitude ?? this.siteLatitude,
      siteLongitude: siteLongitude ?? this.siteLongitude,
      siteGpsAccuracyMeters: siteGpsAccuracyMeters ?? this.siteGpsAccuracyMeters,
      siteGpsSource: siteGpsSource ?? this.siteGpsSource,
      siteGpsCapturedAt: siteGpsCapturedAt ?? this.siteGpsCapturedAt,
      siteGpsCapturedBy: siteGpsCapturedBy ?? this.siteGpsCapturedBy,
      siteGpsCapturedByName: siteGpsCapturedByName ?? this.siteGpsCapturedByName,
      dataCollectedAt: dataCollectedAt ?? this.dataCollectedAt,
      dataCollectorId: dataCollectorId ?? this.dataCollectorId,
      dataCollectorName: dataCollectorName ?? this.dataCollectorName,
    );
  }
}
