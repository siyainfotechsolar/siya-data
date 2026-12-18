import 'package:intl/intl.dart';
import '../models/pm_surya_ghar.dart';
import '../utils/consumer_no_utils.dart';

class PmSuryaGharEngine {
  /// Deduplicate registrations by customerId/id so summaries never double-count.
  static List<PmSuryaGharRegistration> deduplicate(List<PmSuryaGharRegistration> records) {
    final seen = <String>{};
    final result = <PmSuryaGharRegistration>[];
    for (final r in records) {
      if (!r.isActive) continue;
      final key = r.customerId.isNotEmpty ? r.customerId : r.id;
      if (seen.add(key)) {
        result.add(r);
      }
    }
    return result;
  }

  /// Evaluate overall document completion status for a customer.
  static String evaluateDocumentCompletion(
    List<PmCustomerDocument> documents, {
    List<String> requiredDocTypes = PmDocumentType.requiredTypes,
  }) {
    final currentDocs = documents.where((d) => d.isCurrent).toList();
    if (currentDocs.isEmpty) return PmDocVerificationStatus.pending;

    final hasReupload = currentDocs.any(
      (d) => d.verificationStatus == PmDocVerificationStatus.reuploadRequired,
    );
    if (hasReupload) return PmDocVerificationStatus.reuploadRequired;

    int verifiedReqCount = 0;
    for (final reqType in requiredDocTypes) {
      final hasVerified = currentDocs.any(
        (d) =>
            d.documentType.trim().toLowerCase() == reqType.trim().toLowerCase() &&
            d.verificationStatus == PmDocVerificationStatus.verified,
      );
      if (hasVerified) verifiedReqCount++;
    }

    final hasRejected = currentDocs.any(
      (d) => d.verificationStatus == PmDocVerificationStatus.rejected,
    );
    if (hasRejected && verifiedReqCount < requiredDocTypes.length) {
      return PmDocVerificationStatus.rejected;
    }

    if (requiredDocTypes.isNotEmpty && verifiedReqCount >= requiredDocTypes.length) {
      return 'Complete';
    }
    return 'Partial';
  }

  /// Resolve the workflow registration status when documents or portal availability change.
  static String resolveWorkflowStatus({
    required String currentRegistrationStatus,
    required String documentCompletionStatus,
    required String portalStatus,
    required int totalCurrentDocuments,
  }) {
    if (currentRegistrationStatus == PmRegistrationStatus.registeredSuccessfully ||
        currentRegistrationStatus == PmRegistrationStatus.registrationInProgress ||
        currentRegistrationStatus == PmRegistrationStatus.registrationFailed ||
        currentRegistrationStatus == PmRegistrationStatus.onHold ||
        currentRegistrationStatus == PmRegistrationStatus.registrationRejected) {
      return currentRegistrationStatus;
    }

    if (documentCompletionStatus == PmDocVerificationStatus.rejected ||
        documentCompletionStatus == PmDocVerificationStatus.reuploadRequired) {
      return PmRegistrationStatus.correctionRequired;
    }

    if (documentCompletionStatus == 'Complete') {
      return portalStatus == PmPortalAvailability.portalOpen
          ? PmRegistrationStatus.readyForRegistration
          : PmRegistrationStatus.waitingForPortal;
    }

    if (totalCurrentDocuments > 0) {
      return PmRegistrationStatus.documentsReceived;
    }
    return PmRegistrationStatus.documentsPending;
  }

  /// Validate whether a customer can be marked as Registered Successfully.
  static String? validateRegistrationCompletion({
    required String portalStatus,
    required String? portalRegistrationId,
    required DateTime? registrationDate,
    required String? registrationProofUrl,
  }) {
    if (portalStatus == PmPortalAvailability.portalClosed) {
      return 'Cannot mark Registered Successfully while the PM Surya Ghar portal is Closed.';
    }
    if (portalRegistrationId == null || portalRegistrationId.trim().isEmpty) {
      return 'Portal Registration ID is required.';
    }
    if (registrationDate == null) {
      return 'Registration Date is required.';
    }
    if (registrationProofUrl == null || registrationProofUrl.trim().isEmpty) {
      return 'Registration Proof / Screenshot must be uploaded before confirming registration.';
    }
    return null;
  }

  /// Validate file format and upload size limit (PDF, JPG, JPEG, PNG up to 15 MB).
  static String? validateDocumentFile({
    required String fileName,
    required int byteLength,
  }) {
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
    if (!PmDocumentType.supportedExtensions.contains(ext)) {
      return 'Unsupported file "$fileName". Allowed: PDF, JPG, JPEG, PNG.';
    }
    if (byteLength <= 0) {
      return 'File "$fileName" is empty.';
    }
    if (byteLength > PmDocumentType.maxUploadBytes) {
      return 'File "$fileName" exceeds the 15 MB limit.';
    }
    return null;
  }

  /// Find potential duplicate registration by normalized Consumer Number.
  static PmSuryaGharRegistration? findDuplicateByConsumerNo(
    List<PmSuryaGharRegistration> existing,
    String rawConsumerNo, {
    String? excludeRegistrationId,
  }) {
    final target = ConsumerNoNormalizer.normalize(rawConsumerNo);
    if (target.isEmpty) return null;
    for (final r in existing) {
      if (!r.isActive) continue;
      if (excludeRegistrationId != null && r.id == excludeRegistrationId) continue;
      if (r.normalizedConsumerNo == target) return r;
    }
    return null;
  }

  /// Apply combined search & multi-attribute filters.
  static List<PmSuryaGharRegistration> applyFilters(
    List<PmSuryaGharRegistration> records,
    PmSearchFilters filters,
  ) {
    final unique = deduplicate(records);
    final q = filters.searchQuery.trim().toLowerCase();
    final qNorm = ConsumerNoNormalizer.normalize(filters.searchQuery);

    return unique.where((r) {
      if (filters.branchId != null && filters.branchId!.isNotEmpty) {
        if (r.branchId != filters.branchId) return false;
      }
      if (filters.villageId != null && filters.villageId!.isNotEmpty) {
        if (r.villageId != filters.villageId) return false;
      } else if (filters.villageName != null && filters.villageName!.isNotEmpty) {
        if (r.villageName.trim().toLowerCase() != filters.villageName!.trim().toLowerCase()) {
          return false;
        }
      }
      if (filters.assignedStaffId != null && filters.assignedStaffId!.isNotEmpty) {
        if (r.assignedStaffId != filters.assignedStaffId) return false;
      }
      if (filters.salesPersonId != null && filters.salesPersonId!.isNotEmpty) {
        if (r.salesPersonId != filters.salesPersonId) return false;
      }
      if (filters.subVendorId != null && filters.subVendorId!.isNotEmpty) {
        if (r.subVendorId != filters.subVendorId) return false;
      }
      if (filters.sourceType != null && filters.sourceType!.isNotEmpty) {
        if (r.sourceType.trim().toLowerCase() != filters.sourceType!.trim().toLowerCase()) {
          return false;
        }
      }
      if (filters.paymentType != null && filters.paymentType!.isNotEmpty) {
        if (r.paymentType != filters.paymentType) return false;
      }
      if (filters.documentStatus != null && filters.documentStatus!.isNotEmpty) {
        if (r.documentCompletionStatus != filters.documentStatus) return false;
      }
      if (filters.registrationStatus != null && filters.registrationStatus!.isNotEmpty) {
        if (r.registrationStatus != filters.registrationStatus) return false;
      }
      if (filters.registrationDateFrom != null) {
        if (r.registrationDate == null ||
            _dateOnly(r.registrationDate!).isBefore(_dateOnly(filters.registrationDateFrom!))) {
          return false;
        }
      }
      if (filters.registrationDateTo != null) {
        if (r.registrationDate == null ||
            _dateOnly(r.registrationDate!).isAfter(_dateOnly(filters.registrationDateTo!))) {
          return false;
        }
      }
      if (filters.docReceivedDateFrom != null) {
        if (r.documentReceivedDate == null ||
            _dateOnly(r.documentReceivedDate!).isBefore(_dateOnly(filters.docReceivedDateFrom!))) {
          return false;
        }
      }
      if (filters.docReceivedDateTo != null) {
        if (r.documentReceivedDate == null ||
            _dateOnly(r.documentReceivedDate!).isAfter(_dateOnly(filters.docReceivedDateTo!))) {
          return false;
        }
      }
      if (q.isNotEmpty) {
        final matchName = r.customerName.toLowerCase().contains(q);
        final matchMobile = r.mobile.toLowerCase().contains(q);
        final matchConsumer = r.consumerNo.toLowerCase().contains(q) ||
            (qNorm.isNotEmpty && r.normalizedConsumerNo.contains(qNorm));
        final matchVillage = r.villageName.toLowerCase().contains(q);
        if (!matchName && !matchMobile && !matchConsumer && !matchVillage) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Compute main dashboard summary strictly from actual records.
  static PmDashboardSummary computeDashboardSummary(List<PmSuryaGharRegistration> records) {
    final unique = deduplicate(records);

    int docsPending = 0;
    int docsComplete = 0;
    int waitingPortal = 0;
    int readyForReg = 0;
    int inProgress = 0;
    int registered = 0;
    int failed = 0;
    int correction = 0;
    int onHoldCount = 0;

    int cashCount = 0;
    int loanCount = 0;
    int notDecided = 0;
    int cashPending = 0;
    int loanAppPending = 0;
    int loanSanctionPending = 0;
    int loanDisbPending = 0;

    for (final r in unique) {
      switch (r.registrationStatus) {
        case PmRegistrationStatus.documentsPending:
        case PmRegistrationStatus.documentsReceived:
          docsPending++;
          break;
        case PmRegistrationStatus.documentsComplete:
          docsComplete++;
          break;
        case PmRegistrationStatus.waitingForPortal:
          waitingPortal++;
          break;
        case PmRegistrationStatus.readyForRegistration:
          readyForReg++;
          break;
        case PmRegistrationStatus.registrationInProgress:
          inProgress++;
          break;
        case PmRegistrationStatus.registeredSuccessfully:
          registered++;
          break;
        case PmRegistrationStatus.registrationFailed:
        case PmRegistrationStatus.registrationRejected:
          failed++;
          break;
        case PmRegistrationStatus.correctionRequired:
          correction++;
          break;
        case PmRegistrationStatus.onHold:
          onHoldCount++;
          break;
      }

      if (r.documentCompletionStatus == 'Complete' &&
          r.registrationStatus != PmRegistrationStatus.documentsComplete) {
        docsComplete++;
      }

      if (r.paymentType == PmPaymentType.cash) {
        cashCount++;
        if (r.isCashPaymentPending) cashPending++;
      } else if (r.paymentType == PmPaymentType.loan) {
        loanCount++;
        if (r.isLoanApplicationPending) loanAppPending++;
        if (r.isLoanSanctionPending) loanSanctionPending++;
        if (r.isLoanDisbursementPending) loanDisbPending++;
      } else {
        notDecided++;
      }
    }

    return PmDashboardSummary(
      totalCustomers: unique.length,
      documentsPending: docsPending,
      documentsComplete: docsComplete,
      waitingForPortal: waitingPortal,
      readyForRegistration: readyForReg,
      registrationInProgress: inProgress,
      registeredSuccessfully: registered,
      registrationFailed: failed,
      correctionRequired: correction,
      onHold: onHoldCount,
      totalCashCustomers: cashCount,
      totalLoanCustomers: loanCount,
      paymentNotDecided: notDecided,
      cashPaymentPending: cashPending,
      loanApplicationPending: loanAppPending,
      loanSanctionPending: loanSanctionPending,
      loanDisbursementPending: loanDisbPending,
    );
  }

  /// Compute the 4-metric Simple Sales Person Dashboard summary strictly from scoped leads.
  static PmSalesPersonSummary computeSalesPersonDashboardSummary(List<PmSuryaGharRegistration> records) {
    final unique = deduplicate(records);
    int notReg = 0;
    int pending = 0;
    int inProg = 0;
    int registered = 0;
    int correction = 0;
    int failed = 0;

    for (final r in unique) {
      switch (PmSalesLeadStatus.labelFor(r.registrationStatus)) {
        case PmSalesLeadStatus.registeredSuccessfully:
          registered++;
          break;
        case PmSalesLeadStatus.registrationInProgress:
          inProg++;
          break;
        case PmSalesLeadStatus.registrationPending:
          pending++;
          break;
        case PmSalesLeadStatus.correctionRequired:
          correction++;
          break;
        case PmSalesLeadStatus.registrationFailed:
          failed++;
          break;
        case PmSalesLeadStatus.notRegistered:
        default:
          notReg++;
          break;
      }
    }

    return PmSalesPersonSummary(
      totalLeads: unique.length,
      notRegistered: notReg,
      registrationPending: pending,
      registrationInProgress: inProg,
      registeredSuccessfully: registered,
      correctionRequired: correction,
      registrationFailed: failed,
    );
  }

  /// Compute dynamic Village-wise Summary rows (zero hardcoded villages, zero duplicate counts).
  static List<PmVillageSummaryRow> computeVillageSummary(
    List<PmSuryaGharRegistration> records, {
    String villageQuery = '',
    String? staffId,
    String? branchId,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) {
    final filtered = applyFilters(
      records,
      PmSearchFilters(
        branchId: branchId,
        assignedStaffId: staffId,
        docReceivedDateFrom: dateFrom,
        docReceivedDateTo: dateTo,
      ),
    );

    final Map<String, List<PmSuryaGharRegistration>> groups = {};
    for (final r in filtered) {
      final vName = r.villageName.trim().isEmpty ? 'Unspecified Village' : r.villageName.trim();
      final key = '${r.branchId ?? ''}::${vName.toLowerCase()}';
      groups.putIfAbsent(key, () => []).add(r);
    }

    final vq = villageQuery.trim().toLowerCase();
    final rows = <PmVillageSummaryRow>[];

    groups.forEach((key, list) {
      final first = list.first;
      final vName = first.villageName.trim().isEmpty ? 'Unspecified Village' : first.villageName.trim();
      if (vq.isNotEmpty && !vName.toLowerCase().contains(vq)) return;

      final summary = computeDashboardSummary(list);
      rows.add(
        PmVillageSummaryRow(
          villageKey: key,
          villageId: first.villageId,
          villageName: vName,
          branchName: first.branchName,
          totalCustomers: summary.totalCustomers,
          documentsPending: summary.documentsPending,
          documentsComplete: summary.documentsComplete,
          waitingForPortal: summary.waitingForPortal,
          readyForRegistration: summary.readyForRegistration,
          registeredSuccessfully: summary.registeredSuccessfully,
          registrationFailed: summary.registrationFailed,
          correctionRequired: summary.correctionRequired,
          cashCustomers: summary.totalCashCustomers,
          loanCustomers: summary.totalLoanCustomers,
          notDecidedCustomers: summary.paymentNotDecided,
          cashPaymentPending: summary.cashPaymentPending,
          loanApplicationPending: summary.loanApplicationPending,
          loanDisbursementPending: summary.loanDisbursementPending,
        ),
      );
    });

    rows.sort((a, b) => b.totalCustomers.compareTo(a.totalCustomers));
    return rows;
  }

  /// Compute Sales Person-wise lead summary counts from active registrations.
  static List<PmSalesPersonSummaryRow> computeSalesPersonSummary(
    List<PmSuryaGharRegistration> records,
  ) {
    final unique = deduplicate(records).where((r) => r.isSalesPersonLead);
    final groups = <String, List<PmSuryaGharRegistration>>{};
    for (final r in unique) {
      final spId = r.salesPersonId?.trim() ?? '';
      final spName = (r.salesPersonName ?? '').trim();
      final key = spId.isNotEmpty
          ? spId
          : (spName.isNotEmpty ? 'name:${spName.toLowerCase()}' : 'unassigned');
      groups.putIfAbsent(key, () => []).add(r);
    }

    final rows = <PmSalesPersonSummaryRow>[];
    groups.forEach((key, list) {
      final first = list.first;
      final s = computeDashboardSummary(list);
      final name = (first.salesPersonName ?? '').trim().isNotEmpty
          ? first.salesPersonName!.trim()
          : 'Sales Person Lead';
      rows.add(
        PmSalesPersonSummaryRow(
          salesPersonKey: key,
          salesPersonId: first.salesPersonId,
          salesPersonName: name,
          totalLeads: s.totalCustomers,
          documentsPending: s.documentsPending,
          correctionRequired: s.correctionRequired,
          registeredSuccessfully: s.registeredSuccessfully,
          onHold: s.onHold,
        ),
      );
    });
    rows.sort((a, b) => b.totalLeads.compareTo(a.totalLeads));
    return rows;
  }

  /// Filter records for one of the 13 standard reports.
  static List<PmSuryaGharRegistration> filterForReport(
    PmReportType type,
    List<PmSuryaGharRegistration> records,
    PmSearchFilters filters,
  ) {
    final base = applyFilters(records, filters);
    switch (type) {
      case PmReportType.allCustomers:
        return base;
      case PmReportType.villageWise:
        return List.of(base)
          ..sort((a, b) => a.villageName.toLowerCase().compareTo(b.villageName.toLowerCase()));
      case PmReportType.branchWise:
        return List.of(base)
          ..sort((a, b) => a.branchName.toLowerCase().compareTo(b.branchName.toLowerCase()));
      case PmReportType.staffWise:
        return List.of(base)
          ..sort((a, b) => (a.assignedStaffName ?? '').toLowerCase().compareTo((b.assignedStaffName ?? '').toLowerCase()));
      case PmReportType.documentsPending:
        return base
            .where((r) =>
                r.registrationStatus == PmRegistrationStatus.documentsPending ||
                r.registrationStatus == PmRegistrationStatus.documentsReceived ||
                r.documentCompletionStatus != 'Complete')
            .toList();
      case PmReportType.documentsComplete:
        return base.where((r) => r.documentCompletionStatus == 'Complete').toList();
      case PmReportType.portalWaitingList:
        return base
            .where((r) => r.registrationStatus == PmRegistrationStatus.waitingForPortal)
            .toList();
      case PmReportType.readyForRegistration:
        return base
            .where((r) => r.registrationStatus == PmRegistrationStatus.readyForRegistration)
            .toList();
      case PmReportType.registeredCustomers:
        return base
            .where((r) => r.registrationStatus == PmRegistrationStatus.registeredSuccessfully)
            .toList();
      case PmReportType.cashCustomers:
        return base.where((r) => r.paymentType == PmPaymentType.cash).toList();
      case PmReportType.loanCustomers:
        return base.where((r) => r.paymentType == PmPaymentType.loan).toList();
      case PmReportType.loanPending:
        return base
            .where((r) =>
                r.paymentType == PmPaymentType.loan &&
                (r.isLoanApplicationPending || r.isLoanSanctionPending || r.isLoanDisbursementPending))
            .toList();
      case PmReportType.dateWiseRegistration:
        return List.of(base.where((r) => r.registrationDate != null || r.documentReceivedDate != null))
          ..sort((a, b) {
            final da = a.registrationDate ?? a.documentReceivedDate ?? a.createdAt ?? DateTime(2000);
            final db = b.registrationDate ?? b.documentReceivedDate ?? b.createdAt ?? DateTime(2000);
            return db.compareTo(da);
          });
    }
  }

  static String describeFilters(PmSearchFilters filters) {
    final parts = <String>[];
    final df = DateFormat('dd/MM/yyyy');
    if (filters.branchId != null && filters.branchId!.isNotEmpty) parts.add('Branch filtered');
    if (filters.villageName != null && filters.villageName!.isNotEmpty) {
      parts.add('Village: ${filters.villageName}');
    }
    if (filters.paymentType != null && filters.paymentType!.isNotEmpty) {
      parts.add('Payment: ${filters.paymentType}');
    }
    if (filters.documentStatus != null && filters.documentStatus!.isNotEmpty) {
      parts.add('Docs: ${filters.documentStatus}');
    }
    if (filters.registrationStatus != null && filters.registrationStatus!.isNotEmpty) {
      parts.add('Status: ${filters.registrationStatus}');
    }
    if (filters.docReceivedDateFrom != null || filters.docReceivedDateTo != null) {
      parts.add(
        'Doc Date: ${filters.docReceivedDateFrom != null ? df.format(filters.docReceivedDateFrom!) : 'Start'} - ${filters.docReceivedDateTo != null ? df.format(filters.docReceivedDateTo!) : 'End'}',
      );
    }
    if (filters.registrationDateFrom != null || filters.registrationDateTo != null) {
      parts.add(
        'Reg Date: ${filters.registrationDateFrom != null ? df.format(filters.registrationDateFrom!) : 'Start'} - ${filters.registrationDateTo != null ? df.format(filters.registrationDateTo!) : 'End'}',
      );
    }
    if (filters.searchQuery.trim().isNotEmpty) {
      parts.add('Search: "${filters.searchQuery.trim()}"');
    }
    return parts.isEmpty ? 'All Records (No Filters)' : parts.join(' | ');
  }

  /// Suggests a default PM Surya Ghar document type from a file name without blocking manual override.
  static String suggestDocumentTypeFromName(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.contains('aadhar') || lower.contains('aadhaar') || lower.contains('uid')) {
      return PmDocumentType.aadhaarCard;
    }
    if (lower.contains('bill') || lower.contains('mseb') || lower.contains('msedcl') || lower.contains('light')) {
      return PmDocumentType.electricityBill;
    }
    if (lower.contains('passbook') || lower.contains('bank') || lower.contains('cheque')) {
      return PmDocumentType.bankPassbook;
    }
    if (lower.contains('photo') || lower.contains('selfie') || lower.contains('passport')) {
      return PmDocumentType.customerPhotograph;
    }
    if (lower.contains('proof') || lower.contains('portal') || lower.contains('acknowledg')) {
      return PmDocumentType.registrationProof;
    }
    return PmDocumentType.unclassified;
  }
}
