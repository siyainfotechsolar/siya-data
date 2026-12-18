import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('PM Surya Ghar Registration Manager — Engine & Export Tests', () {
    PmCustomerDocument makeDoc(
      String id,
      String type,
      String status, {
      bool isCurrent = true,
    }) {
      return PmCustomerDocument(
        id: id,
        customerId: 'cust-1',
        consumerNo: '123456789012',
        documentType: type,
        documentName: '$id.pdf',
        fileUrl: 'https://example.com/$id.pdf',
        verificationStatus: status,
        isCurrent: isCurrent,
      );
    }

    PmSuryaGharRegistration makeReg({
      required String id,
      required String customerId,
      required String name,
      required String consumerNo,
      String branchId = 'br-1',
      String branchName = 'Betawad',
      String villageId = 'vil-1',
      String villageName = 'Betawad',
      String? staffId = 'st-1',
      String? staffName = 'Ramesh Staff',
      String paymentType = PmPaymentType.notDecided,
      String regStatus = PmRegistrationStatus.documentsPending,
      String docComp = 'Pending',
      double? quotationAmount,
      double? customerAdvance,
      double totalReceived = 0,
      String cashStatus = 'Pending',
      String loanAppStatus = 'Pending',
      double? appliedLoan,
      String loanSanctionStatus = 'Pending',
      double? sanctionedAmt,
      String disbStatus = 'Pending',
      double? disbursedAmt,
      String? portalRegId,
      DateTime? regDate,
      DateTime? docRecDate,
    }) {
      return PmSuryaGharRegistration(
        id: id,
        customerId: customerId,
        customerName: name,
        mobile: '9876543210',
        consumerNo: consumerNo,
        branchId: branchId,
        branchName: branchName,
        villageId: villageId,
        villageName: villageName,
        fullAddress: '$villageName Main Road',
        systemCapacity: '3kW',
        documentReceivedDate: docRecDate,
        assignedStaffId: staffId,
        assignedStaffName: staffName,
        paymentType: paymentType,
        registrationStatus: regStatus,
        documentCompletionStatus: docComp,
        quotationAmount: quotationAmount,
        customerAdvance: customerAdvance,
        totalAmountReceived: totalReceived,
        cashPaymentStatus: cashStatus,
        loanApplicationStatus: loanAppStatus,
        appliedLoanAmount: appliedLoan,
        loanSanctionStatus: loanSanctionStatus,
        sanctionedAmount: sanctionedAmt,
        disbursementStatus: disbStatus,
        disbursedAmount: disbursedAmt,
        portalRegistrationId: portalRegId,
        registrationDate: regDate,
      );
    }

    test('1. Validates supported document formats (PDF/JPG/JPEG/PNG) and 15MB limit', () {
      expect(
        PmSuryaGharEngine.validateDocumentFile(fileName: 'bill.pdf', byteLength: 1024),
        isNull,
      );
      expect(
        PmSuryaGharEngine.validateDocumentFile(fileName: 'aadhaar.JPG', byteLength: 2048),
        isNull,
      );
      expect(
        PmSuryaGharEngine.validateDocumentFile(fileName: 'photo.jpeg', byteLength: 2048),
        isNull,
      );
      expect(
        PmSuryaGharEngine.validateDocumentFile(fileName: 'passbook.png', byteLength: 2048),
        isNull,
      );
      expect(
        PmSuryaGharEngine.validateDocumentFile(fileName: 'script.exe', byteLength: 2048),
        isNotNull,
      );
      expect(
        PmSuryaGharEngine.validateDocumentFile(
          fileName: 'huge.pdf',
          byteLength: PmDocumentType.maxUploadBytes + 1,
        ),
        isNotNull,
      );
    });

    test('2. Evaluates bulk document completion and portal availability transitions', () {
      // Partial docs (unclassified / missing required)
      final partialDocs = [
        makeDoc('d1', PmDocumentType.electricityBill, PmDocVerificationStatus.verified),
        makeDoc('d2', PmDocumentType.unclassified, PmDocVerificationStatus.received),
      ];
      expect(PmSuryaGharEngine.evaluateDocumentCompletion(partialDocs), 'Partial');

      // Rejection triggers Correction Required
      final rejectedDocs = [
        makeDoc('d1', PmDocumentType.electricityBill, PmDocVerificationStatus.verified),
        makeDoc('d2', PmDocumentType.aadhaarCard, PmDocVerificationStatus.reuploadRequired),
      ];
      expect(
        PmSuryaGharEngine.evaluateDocumentCompletion(rejectedDocs),
        PmDocVerificationStatus.reuploadRequired,
      );
      expect(
        PmSuryaGharEngine.resolveWorkflowStatus(
          currentRegistrationStatus: PmRegistrationStatus.documentsReceived,
          documentCompletionStatus: PmDocVerificationStatus.reuploadRequired,
          portalStatus: PmPortalAvailability.portalClosed,
          totalCurrentDocuments: 2,
        ),
        PmRegistrationStatus.correctionRequired,
      );

      // All 4 required docs verified + Portal Closed -> Waiting for Portal
      final completeDocs = [
        makeDoc('d1', PmDocumentType.electricityBill, PmDocVerificationStatus.verified),
        makeDoc('d2', PmDocumentType.aadhaarCard, PmDocVerificationStatus.verified),
        makeDoc('d3', PmDocumentType.bankPassbook, PmDocVerificationStatus.verified),
        makeDoc('d4', PmDocumentType.customerPhotograph, PmDocVerificationStatus.verified),
      ];
      expect(PmSuryaGharEngine.evaluateDocumentCompletion(completeDocs), 'Complete');

      expect(
        PmSuryaGharEngine.resolveWorkflowStatus(
          currentRegistrationStatus: PmRegistrationStatus.documentsReceived,
          documentCompletionStatus: 'Complete',
          portalStatus: PmPortalAvailability.portalClosed,
          totalCurrentDocuments: 4,
        ),
        PmRegistrationStatus.waitingForPortal,
      );

      // Admin opens portal -> Ready for Registration
      expect(
        PmSuryaGharEngine.resolveWorkflowStatus(
          currentRegistrationStatus: PmRegistrationStatus.waitingForPortal,
          documentCompletionStatus: 'Complete',
          portalStatus: PmPortalAvailability.portalOpen,
          totalCurrentDocuments: 4,
        ),
        PmRegistrationStatus.readyForRegistration,
      );
    });

    test('3. Prevents marking Registered Successfully without Portal Open, ID, Date & Proof', () {
      expect(
        PmSuryaGharEngine.validateRegistrationCompletion(
          portalStatus: PmPortalAvailability.portalClosed,
          portalRegistrationId: 'PMSG-1',
          registrationDate: DateTime(2026, 12, 15),
          registrationProofUrl: 'https://example.com/proof.png',
        ),
        isNotNull,
      );
      expect(
        PmSuryaGharEngine.validateRegistrationCompletion(
          portalStatus: PmPortalAvailability.portalOpen,
          portalRegistrationId: '',
          registrationDate: DateTime(2026, 12, 15),
          registrationProofUrl: 'https://example.com/proof.png',
        ),
        isNotNull,
      );
      expect(
        PmSuryaGharEngine.validateRegistrationCompletion(
          portalStatus: PmPortalAvailability.portalOpen,
          portalRegistrationId: 'PMSG-2026-009',
          registrationDate: DateTime(2026, 12, 15),
          registrationProofUrl: null,
        ),
        isNotNull,
      );
      expect(
        PmSuryaGharEngine.validateRegistrationCompletion(
          portalStatus: PmPortalAvailability.portalOpen,
          portalRegistrationId: 'PMSG-2026-009',
          registrationDate: DateTime(2026, 12, 15),
          registrationProofUrl: 'https://example.com/proof.png',
        ),
        isNull,
      );
    });

    test('4. Cash & Loan separation: Sanction != Disbursed, Expected Loan != Received', () {
      final cashReg = makeReg(
        id: 'r1',
        customerId: 'c1',
        name: 'Cash Customer',
        consumerNo: '10001',
        paymentType: PmPaymentType.cash,
        quotationAmount: 185000,
        customerAdvance: 50000,
        totalReceived: 80000,
        cashStatus: 'Partially Paid',
      );
      expect(cashReg.cashBalanceAmount, 105000);
      expect(cashReg.pendingLoanAmount, 0);
      expect(cashReg.isCashPaymentPending, isTrue);

      final loanSanctionedNotDisbursed = makeReg(
        id: 'r2',
        customerId: 'c2',
        name: 'Loan Customer',
        consumerNo: '10002',
        paymentType: PmPaymentType.loan,
        loanAppStatus: 'Applied',
        appliedLoan: 160000,
        loanSanctionStatus: 'Sanctioned',
        sanctionedAmt: 150000,
        disbStatus: 'Pending',
        disbursedAmt: 0,
        totalReceived: 0, // Expected/sanctioned loan is NOT received cash
      );
      expect(loanSanctionedNotDisbursed.cashBalanceAmount, 0);
      expect(loanSanctionedNotDisbursed.pendingLoanAmount, 150000);
      expect(loanSanctionedNotDisbursed.isLoanSanctionPending, isFalse);
      expect(loanSanctionedNotDisbursed.isLoanDisbursementPending, isTrue);
    });

    test('5. Normalized Consumer Number duplicate detection', () {
      final records = [
        makeReg(id: 'r1', customerId: 'c1', name: 'Asha Patil', consumerNo: ' 1234-5678 9012.0 '),
      ];
      final dup = PmSuryaGharEngine.findDuplicateByConsumerNo(records, '123456789012');
      expect(dup, isNotNull);
      expect(dup!.id, 'r1');
      expect(PmSuryaGharEngine.findDuplicateByConsumerNo(records, '999999999999'), isNull);
    });

    test('6. Dashboard & Village-wise summaries deduplicate customers & compute exact counts', () {
      final r1 = makeReg(
        id: 'r1',
        customerId: 'c1',
        name: 'Customer One',
        consumerNo: '111111',
        villageId: 'v1',
        villageName: 'Betawad',
        paymentType: PmPaymentType.cash,
        regStatus: PmRegistrationStatus.waitingForPortal,
        docComp: 'Complete',
        quotationAmount: 180000,
        totalReceived: 50000,
        cashStatus: 'Partially Paid',
        docRecDate: DateTime(2026, 12, 10),
      );
      final r1Duplicate = makeReg(
        id: 'r1-dup',
        customerId: 'c1', // same customerId must NOT be double counted!
        name: 'Customer One',
        consumerNo: '111111',
        villageId: 'v1',
        villageName: 'Betawad',
        paymentType: PmPaymentType.cash,
        regStatus: PmRegistrationStatus.waitingForPortal,
        docComp: 'Complete',
      );
      final r2 = makeReg(
        id: 'r2',
        customerId: 'c2',
        name: 'Customer Two',
        consumerNo: '222222',
        villageId: 'v2',
        villageName: 'Dondaicha',
        paymentType: PmPaymentType.loan,
        regStatus: PmRegistrationStatus.registeredSuccessfully,
        docComp: 'Complete',
        loanAppStatus: 'Applied',
        appliedLoan: 150000,
        loanSanctionStatus: 'Sanctioned',
        sanctionedAmt: 150000,
        disbStatus: 'Disbursed',
        disbursedAmt: 150000,
        portalRegId: 'PM-2026-01',
        regDate: DateTime(2026, 12, 14),
      );

      final dash = PmSuryaGharEngine.computeDashboardSummary([r1, r1Duplicate, r2]);
      expect(dash.totalCustomers, 2);
      expect(dash.waitingForPortal, 1);
      expect(dash.registeredSuccessfully, 1);
      expect(dash.documentsComplete, 2);
      expect(dash.totalCashCustomers, 1);
      expect(dash.totalLoanCustomers, 1);
      expect(dash.cashPaymentPending, 1);
      expect(dash.loanDisbursementPending, 0);

      final villages = PmSuryaGharEngine.computeVillageSummary([r1, r1Duplicate, r2]);
      expect(villages.length, 2);
      final betawad = villages.firstWhere((v) => v.villageName == 'Betawad');
      expect(betawad.totalCustomers, 1);
      expect(betawad.waitingForPortal, 1);
      expect(betawad.cashCustomers, 1);
      expect(betawad.cashPaymentPending, 1);
    });

    test('7. Generates valid PDF and Excel bytes for all 13 reports & Village Summary', () async {
      final records = [
        makeReg(
          id: 'r1',
          customerId: 'c1',
          name: 'Suresh Mali',
          consumerNo: '333333',
          villageName: 'Betawad',
          paymentType: PmPaymentType.cash,
          regStatus: PmRegistrationStatus.readyForRegistration,
          docComp: 'Complete',
          quotationAmount: 190000,
          totalReceived: 100000,
          docRecDate: DateTime(2026, 12, 11),
        ),
      ];

      for (final rType in PmReportType.values) {
        final xlsx = PmSuryaGharExportService.buildReportExcel(
          reportType: rType,
          records: records,
          filters: const PmSearchFilters(),
        );
        expect(xlsx.isNotEmpty, isTrue, reason: '${rType.title} Excel should not be empty');

        final pdfBytes = await PmSuryaGharExportService.buildReportPdf(
          reportType: rType,
          records: records,
          filters: const PmSearchFilters(),
        );
        expect(pdfBytes.isNotEmpty, isTrue, reason: '${rType.title} PDF should not be empty');
      }

      final vRows = PmSuryaGharEngine.computeVillageSummary(records);
      final vXlsx = PmSuryaGharExportService.buildVillageSummaryExcel(rows: vRows);
      final vPdf = await PmSuryaGharExportService.buildVillageSummaryPdf(rows: vRows);
      expect(vXlsx, isA<Uint8List>());
      expect(vXlsx.isNotEmpty, isTrue);
      expect(vPdf.isNotEmpty, isTrue);
    });

    test('8. Tracks Registration Failed, Village Pending/Completed, and Sub-Vendor lead isolation', () {
      final records = [
        PmSuryaGharRegistration(
          id: 'reg-sv-1',
          customerId: 'c-sv-1',
          customerName: 'Sub Lead 1',
          mobile: '9800000001',
          consumerNo: '1001001001',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.cash,
          registrationStatus: PmRegistrationStatus.documentsPending,
          subVendorId: 'sv-1',
          subVendorName: 'Dhanshree solar',
          sourceType: 'Sub Vendor',
        ),
        PmSuryaGharRegistration(
          id: 'reg-sv-2',
          customerId: 'c-sv-2',
          customerName: 'Sub Lead 2',
          mobile: '9800000002',
          consumerNo: '1001001002',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.loan,
          registrationStatus: PmRegistrationStatus.registrationInProgress,
          subVendorId: 'sv-1',
          subVendorName: 'Dhanshree solar',
          sourceType: 'Sub Vendor',
        ),
        PmSuryaGharRegistration(
          id: 'reg-sv-3',
          customerId: 'c-sv-3',
          customerName: 'Sub Lead 3',
          mobile: '9800000003',
          consumerNo: '1001001003',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.cash,
          registrationStatus: PmRegistrationStatus.registeredSuccessfully,
          subVendorId: 'sv-1',
          subVendorName: 'Dhanshree solar',
          sourceType: 'Sub Vendor',
        ),
        PmSuryaGharRegistration(
          id: 'reg-sv-4',
          customerId: 'c-sv-4',
          customerName: 'Sub Lead 4',
          mobile: '9800000004',
          consumerNo: '1001001004',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.loan,
          registrationStatus: PmRegistrationStatus.registrationFailed,
          subVendorId: 'sv-1',
          subVendorName: 'Dhanshree solar',
          sourceType: 'Sub Vendor',
        ),
        PmSuryaGharRegistration(
          id: 'reg-off-1',
          customerId: 'c-off-1',
          customerName: 'Office Customer',
          mobile: '9800000005',
          consumerNo: '1001001005',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.loan,
          registrationStatus: PmRegistrationStatus.waitingForPortal,
          sourceType: 'Office',
        ),
      ];

      final svOnly = PmSuryaGharEngine.applyFilters(
        records,
        const PmSearchFilters(subVendorId: 'sv-1', sourceType: 'Sub Vendor'),
      );
      expect(svOnly.length, 4);

      final summary = PmSuryaGharEngine.computeDashboardSummary(svOnly);
      expect(summary.totalCustomers, 4);
      expect(summary.documentsPending, 1);
      expect(summary.registrationPending, 0);
      expect(summary.registrationInProgress, 1);
      expect(summary.registeredSuccessfully, 1);
      expect(summary.registrationFailed, 1);

      final villages = PmSuryaGharEngine.computeVillageSummary(records);
      expect(villages.length, 1);
      final v = villages.single;
      expect(v.totalCustomers, 5);
      expect(v.cashCustomers, 2);
      expect(v.loanCustomers, 3);
      expect(v.registeredSuccessfully, 1);
      expect(v.registrationFailed, 1);
      expect(v.registrationPending, 3); // 5 - 1 completed - 1 failed = 3 pending
    });

    test('9. Sales Person status mapping & 4-card summary counts', () {
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.documentsPending), PmSalesLeadStatus.notRegistered);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.documentsComplete), PmSalesLeadStatus.notRegistered);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.waitingForPortal), PmSalesLeadStatus.registrationPending);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.readyForRegistration), PmSalesLeadStatus.registrationPending);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.onHold), PmSalesLeadStatus.registrationPending);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.registrationInProgress), PmSalesLeadStatus.registrationInProgress);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.registeredSuccessfully), PmSalesLeadStatus.registeredSuccessfully);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.correctionRequired), PmSalesLeadStatus.correctionRequired);
      expect(PmSalesLeadStatus.labelFor(PmRegistrationStatus.registrationFailed), PmSalesLeadStatus.registrationFailed);

      final leads = [
        makeReg(id: 'l1', customerId: 'c1', name: 'A', consumerNo: '101', regStatus: PmRegistrationStatus.documentsPending),
        makeReg(id: 'l2', customerId: 'c2', name: 'B', consumerNo: '102', regStatus: PmRegistrationStatus.waitingForPortal),
        makeReg(id: 'l3', customerId: 'c3', name: 'C', consumerNo: '103', regStatus: PmRegistrationStatus.onHold),
        makeReg(id: 'l4', customerId: 'c4', name: 'D', consumerNo: '104', regStatus: PmRegistrationStatus.registeredSuccessfully),
        makeReg(id: 'l5', customerId: 'c5', name: 'E', consumerNo: '105', regStatus: PmRegistrationStatus.correctionRequired),
      ];
      final sp = PmSuryaGharEngine.computeSalesPersonDashboardSummary(leads);
      expect(sp.totalLeads, 5);
      expect(sp.notRegistered, 1);
      expect(sp.registrationPending, 2);
      expect(sp.registeredSuccessfully, 1);
      expect(sp.correctionRequired, 1);
      expect(sp.registrationInProgress, 0);
      expect(sp.registrationFailed, 0);
    });
  });
}
