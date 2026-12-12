import 'package:admin_panel/screens/sub_vendor_calculation_reconciliation_screen.dart';
import 'package:admin_panel/screens/sub_vendor_management_screen.dart';
import 'package:admin_panel/services/sub_vendor_account_ledger_pdf_service.dart';
import 'package:admin_panel/services/sub_vendor_account_ledger_service.dart';
import 'package:admin_panel/services/sub_vendor_material_outward_pdf_service.dart';
import 'package:admin_panel/services/sub_vendor_material_outward_service.dart';
import 'package:admin_panel/services/sub_vendor_pdf_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SubVendorMaterialOutwardService.resetInMemoryDataForTesting();
    SubVendorAccountLedgerService.resetInMemoryDataForTesting();
  });

  group('SIYA ONE — Full Cross-Section Sub-Vendor Reconciliation Audit Suite', () {
    const vId = 'vnd-cross-audit-1';
    const vName = 'Dhanshree Solar Energy';
    const vCode = 'SIYA-VND-99';

    test(
        'Comprehensive 12-rule audit: Opening/Closing, Outward, GST (Inclusive/Exclusive/Exempt), '
        'Partial Customer & Vendor Payments, Advance/Deposit, Returns/Credits, Cancelled, Edited, '
        'Monthly filters, and Paise Rounding reconcile 100% across ALL 10 sections', () async {
      // 1. Sub-Vendor & Assigned Sites (1 Active Loan Site, 1 Cancelled Site)
      const vendor = SubVendor(
        id: vId,
        vendorCode: vCode,
        name: vName,
        mobile: '9876543210',
        email: 'dhanshree@siya.com',
        status: 'Active',
      );
      final activeSite = VendorSiteAssignment(
        id: 'asg-active-1',
        vendorId: vId,
        vendorName: vName,
        customerId: 'cust-1',
        customerName: 'Ramesh Patil',
        consumerNo: 'CA-112233',
        assignedDate: DateTime(2026, 11, 2),
        siteCapacityKw: 3.3,
        ratePerKw: 1000.0,
        vendorCharges: 3300.0,
        otherExpenses: 500.0,
        customerTotalAmount: 200000.0,
        quotationTotalAmount: 200000.0,
        totalCustomerSiteAmount: 200000.0,
        paymentType: 'Bank Loan Customer',
        expectedLoanAmount: 180000.0,
        totalLoanCredited: 140000.0,
        totalCashReceived: 20000.0,
        totalCustomerReceived: 160000.0,
        customerPaidAmount: 160000.0,
        status: 'In_Progress',
      );
      final cancelledSite = VendorSiteAssignment(
        id: 'asg-cancelled-2',
        vendorId: vId,
        vendorName: vName,
        customerId: 'cust-cancel',
        customerName: 'Cancelled Site',
        consumerNo: 'CA-999999',
        assignedDate: DateTime(2026, 11, 3),
        siteCapacityKw: 5.0,
        ratePerKw: 1000.0,
        quotationTotalAmount: 300000.0,
        totalCustomerReceived: 50000.0,
        status: 'Cancelled',
      );

      // 2. Customer Payments (1 Approved Loan + 1 Pending + 1 Cancelled -> only Approved counts)
      final customerPayments = [
        VendorCustomerPayment(
          id: 'cp-loan-ok',
          assignmentId: activeSite.id,
          vendorId: vId,
          customerId: 'cust-1',
          paymentType: 'BANK_LOAN',
          paymentStage: 'LOAN_CREDIT',
          amount: 140000.0,
          paymentDate: DateTime(2026, 11, 5),
          referenceNumber: 'SBI-140K',
          status: 'Approved',
        ),
        VendorCustomerPayment(
          id: 'cp-cash-pending',
          assignmentId: activeSite.id,
          vendorId: vId,
          customerId: 'cust-1',
          paymentType: 'CASH',
          paymentStage: 'ADVANCE',
          amount: 15000.0,
          paymentDate: DateTime(2026, 11, 6),
          referenceNumber: 'PEND-15K',
          status: 'Pending',
        ),
        VendorCustomerPayment(
          id: 'cp-cash-cancelled',
          assignmentId: activeSite.id,
          vendorId: vId,
          customerId: 'cust-1',
          paymentType: 'CASH',
          paymentStage: 'ADVANCE',
          amount: 9999.0,
          paymentDate: DateTime(2026, 11, 6),
          referenceNumber: 'CANC-9K',
          status: 'Cancelled',
        ),
      ];

      // 3. Warehouse Material Outwards:
      //    - Oct Outward (creates Opening Material Receivable for Nov!) with decimal rounding
      //    - Nov Outward (Site-allocated, INCLUSIVE + EXEMPT items!)
      //    - Nov Cancelled Outward (must be excluded everywhere!)
      final octOutward = await SubVendorMaterialOutwardService.recordOutward(
        vendorId: vId,
        vendorName: vName,
        outwardDate: DateTime(2026, 10, 25),
        remarks: 'October opening dispatch',
        items: const [
          SubVendorMaterialOutwardItem(
            id: '',
            outwardId: '',
            materialName: 'Solar Panels 550W',
            unit: 'NOS',
            quantity: 2.5,
            unitRate: 1234.55, // 3086.38 + 5% (154.32) = 3240.70
            gstPercentage: 5.0,
          ),
        ],
      );

      final novInclusiveOut = SubVendorMaterialOutward(
        id: 'mo-nov-site-inc',
        outwardNumber: 'OUT-20261115-0001',
        vendorId: vId,
        vendorName: vName,
        assignmentId: activeSite.id,
        customerId: activeSite.customerId,
        customerName: activeSite.customerName,
        consumerNo: activeSite.consumerNo,
        outwardDate: DateTime(2026, 11, 15),
        gstMode: 'INCLUSIVE',
        taxSupplyType: 'INTER_STATE',
        totalItems: 2,
        totalQuantity: 3.0,
        subtotal: 41666.67,
        totalIgst: 2083.33,
        totalGst: 2083.33,
        totalValue: 43750.0,
        status: 'Active',
        items: const [
          SubVendorMaterialOutwardItem(
            id: 'moi-inc-1',
            outwardId: 'mo-nov-site-inc',
            materialName: 'Inverter Inclusive 3.3kW',
            unit: 'NOS',
            quantity: 1,
            unitRate: 42750.0,
            gstMode: 'INCLUSIVE',
            taxSupplyType: 'INTER_STATE',
            taxCategory: 'TAXABLE',
            baseAmount: 40714.29,
            gstPercentage: 5.0,
            igstPercentage: 5.0,
            igstAmount: 2035.71,
            gstAmount: 2035.71,
            totalPrice: 42750.0,
          ),
          SubVendorMaterialOutwardItem(
            id: 'moi-exempt-2',
            outwardId: 'mo-nov-site-inc',
            materialName: 'Earthing Exemption Kit',
            unit: 'SET',
            quantity: 2,
            unitRate: 500.0,
            gstMode: 'INCLUSIVE',
            taxSupplyType: 'INTER_STATE',
            taxCategory: 'EXEMPT',
            baseAmount: 1000.0,
            gstPercentage: 0.0,
            gstAmount: 0.0,
            totalPrice: 1000.0,
          ),
        ],
      );
      final cancelledOutward = SubVendorMaterialOutward(
        id: 'mo-nov-cancelled',
        outwardNumber: 'OUT-20261116-9999',
        vendorId: vId,
        vendorName: vName,
        outwardDate: DateTime(2026, 11, 16),
        totalValue: 55000.0,
        totalGst: 5000.0,
        status: 'Cancelled',
        cancellationReason: 'Wrong dispatch cancelled',
      );

      // Verify copyWith on header-only outward preserves stored totalValue instead of zeroing!
      final copyPreserved = cancelledOutward.copyWith(status: 'Active');
      expect(copyPreserved.totalValue, equals(55000.0));

      // 4. Site Material Tracking: Direct Issue + Physical Return + Physical RECEIPT_ACK + Cancelled
      final directIssue = VendorMaterialTransaction.create(
        assignmentId: activeSite.id,
        vendorId: vId,
        customerId: activeSite.customerId,
        transactionType: 'ISSUE',
        transactionDate: DateTime(2026, 11, 10),
        itemName: 'ACDB DCDB Kit',
        itemCategory: 'BOS',
        quantity: 2,
        unitRate: 2500.0,
        gstRate: 18.0, // 5000 + 900 = 5900
      );
      final physicalReturn = VendorMaterialTransaction.create(
        assignmentId: activeSite.id,
        vendorId: vId,
        customerId: activeSite.customerId,
        transactionType: 'RETURN',
        entryKind: 'PHYSICAL_RETURN',
        transactionDate: DateTime(2026, 11, 18),
        itemName: 'ACDB DCDB Kit',
        itemCategory: 'BOS',
        quantity: 1,
        unitRate: 2500.0,
        gstRate: 18.0, // -2500 - 450 = -2950
      );
      final receiptAck = VendorMaterialTransaction.create(
        assignmentId: activeSite.id,
        vendorId: vId,
        customerId: activeSite.customerId,
        transactionType: 'RECEIPT',
        entryKind: 'RECEIPT_ACK',
        outwardId: novInclusiveOut.id,
        transactionDate: DateTime(2026, 11, 16),
        itemName: 'Inverter Inclusive 3.3kW',
        itemCategory: 'INVERTER',
        quantity: 1,
        unitRate: 42750.0, // MUST stay ₹0 financial debit!
      );
      final cancelledVmt = directIssue.copyWith(id: 'vmt-cancelled-1', status: 'Cancelled', totalAmount: 99999.0);
      final siteMaterials = [directIssue, physicalReturn, receiptAck, cancelledVmt];

      // 5. Sub-Vendor Payouts (1 Paid + 1 Pending + 1 Rejected)
      final payouts = [
        VendorPayout(
          id: 'vp-paid-1',
          vendorId: vId,
          assignmentId: activeSite.id,
          payoutDate: DateTime(2026, 11, 12),
          amount: 10000.0,
          referenceNumber: 'PAYOUT-10K',
          status: 'Paid',
        ),
        VendorPayout(
          id: 'vp-pending-2',
          vendorId: vId,
          assignmentId: activeSite.id,
          payoutDate: DateTime(2026, 11, 13),
          amount: 5000.0,
          referenceNumber: 'PAYOUT-PEND',
          status: 'Pending',
        ),
        VendorPayout(
          id: 'vp-rej-3',
          vendorId: vId,
          assignmentId: activeSite.id,
          payoutDate: DateTime(2026, 11, 14),
          amount: 8000.0,
          referenceNumber: 'PAYOUT-REJ',
          status: 'Rejected',
        ),
      ];

      // 6. Ledger Entries: Material Payment (edited), Advance Given, Advance Refund, Cancelled Refund
      final matPay = await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vId,
        vendorName: vName,
        transactionDate: DateTime(2026, 11, 8),
        transactionType: 'MATERIAL_PAYMENT',
        amount: 2000.0,
        referenceNumber: 'UTR-MAT-EDIT',
        particulars: 'Partial material payment',
      );
      await SubVendorAccountLedgerService.updateTransaction(
        entryId: matPay.id,
        transactionDate: DateTime(2026, 11, 8),
        transactionType: 'MATERIAL_PAYMENT',
        amount: 2500.0, // Edited from 2,000 -> 2,500
        referenceNumber: 'UTR-MAT-EDIT',
        paymentMode: 'NEFT/RTGS',
        particulars: 'Corrected partial material payment',
        editReason: 'Short NEFT figure corrected',
      );
      await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vId,
        vendorName: vName,
        transactionDate: DateTime(2026, 11, 20),
        transactionType: 'ADVANCE_GIVEN',
        amount: 15000.0,
        referenceNumber: 'ADV-15K',
        particulars: 'Advance paid to vendor',
      );
      await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vId,
        vendorName: vName,
        transactionDate: DateTime(2026, 11, 25),
        transactionType: 'ADVANCE_REFUND',
        amount: 3000.0,
        referenceNumber: 'REF-3K',
        particulars: 'Advance refund received',
      );
      final refundCancelled = await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vId,
        vendorName: vName,
        transactionDate: DateTime(2026, 11, 26),
        transactionType: 'ADVANCE_REFUND',
        amount: 7000.0,
        referenceNumber: 'REF-CANC-7K',
        particulars: 'Wrong refund',
      );
      await SubVendorAccountLedgerService.deleteTransaction(
        refundCancelled.id,
        reason: 'Entered on wrong vendor',
      );

      final allLedger = await SubVendorAccountLedgerService.fetchLedgerEntries(
        vendorId: vId,
        statusFilter: 'All',
      );
      final allOutwards = [octOutward, novInclusiveOut, cancelledOutward];

      // =========================================================================
      // CROSS-SECTION ASSERTIONS
      // =========================================================================

      // A. VendorFinancialSummary vs SiteFinancialDetail vs SubVendorSettlement vs SubVendorLedgerBuilder
      final summary = VendorFinancialSummary.compute(
        vendorId: vId,
        vendorCode: vCode,
        vendorName: vName,
        assignments: [activeSite, cancelledSite],
        allMaterials: siteMaterials,
        allPayouts: payouts,
        customerPayments: customerPayments,
        materialOutwards: allOutwards,
        accountLedgerEntries: allLedger,
        // Intentionally simulate precomputed extras from Central Extras query:
        extraMaterialOutwardCost: octOutward.totalValue, // 3240.70 (only unallocated active!)
        extraDirectVendorPayments: 2500.0,
        extraDirectAdvancesGiven: 15000.0,
        extraDirectAdvanceRefunds: 3000.0,
      );

      // Verify precomputed extras did NOT zero out totalOutwardInputGst!
      expect(summary.totalOutwardInputGst, equals(octOutward.totalGst)); // 154.32
      expect(summary.totalAssignedSites, equals(1)); // Cancelled site excluded

      // Verify RECEIPT_ACK and Cancelled site material are excluded from Site Financial Detail
      final siteDetail = summary.siteDetails.single;
      // Site material cost = (5900 - 2950) direct + 43750 site outward = 46,700.00
      expect(siteDetail.totalMaterialCost, equals(46700.0));
      // Site eligible ITC = (900 - 450) direct + 2035.71 site outward = 2485.71
      expect(siteDetail.totalEligibleInputGst, equals(2485.71));

      // SubVendorSettlement now receives site-allocated materialOutwards too!
      final settlement = SubVendorSettlement.compute(
        assignment: activeSite,
        materials: siteMaterials,
        materialOutwards: allOutwards,
        previousPayouts: payouts,
        customerPayments: customerPayments,
      );
      expect(settlement.materialCost, equals(siteDetail.totalMaterialCost));
      expect(settlement.eligibleInputGstCredit, equals(siteDetail.totalEligibleInputGst));
      expect(settlement.netGstLiability, equals(siteDetail.netGstLiability));

      // Chronological Ledger (and PDF engine) matches VendorFinancialSummary EXACTLY!
      final ledger = SubVendorLedgerBuilder.buildLedger(
        vendorId: vId,
        vendorName: vName,
        vendorCode: vCode,
        assignments: [activeSite, cancelledSite],
        materials: siteMaterials,
        payouts: payouts,
        customerPayments: customerPayments,
        materialOutwards: allOutwards,
        accountLedgerEntries: allLedger,
      );
      expect(ledger.closingBalance, equals(summary.netSettlementPayable));

      // Filter by specific assignment (asg-active-1) STILL includes novInclusiveOut debit & ITC!
      final siteOnlyLedger = SubVendorLedgerBuilder.buildLedger(
        vendorId: vId,
        vendorName: vName,
        vendorCode: vCode,
        assignments: [activeSite, cancelledSite],
        materials: siteMaterials,
        payouts: payouts,
        customerPayments: customerPayments,
        materialOutwards: allOutwards,
        accountLedgerEntries: allLedger,
        filterAssignmentId: activeSite.id,
      );
      expect(siteOnlyLedger.closingBalance, equals(settlement.finalPayoutPayable));

      // B. Monthly Filter (Nov 2026) Opening + Credit - Debit == Closing
      final purePortal = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        allLedger,
        vendorId: vId,
        includeCancelled: true,
      );
      final novStmt = SubVendorFinancialEngine.calculateMonthlyStatement(
        year: 2026,
        month: 11,
        vendorId: vId,
        outwards: allOutwards,
        ledgerEntries: purePortal,
      );
      // Oct outward = 3240.70 unrecovered -> Opening Material Receivable = +3240.70
      expect(novStmt.openingMaterialReceivable, equals(3240.70));
      // Edited Material Payment (2500) reduced Nov Material Receivable; Nov Inclusive Outward = 43,750
      expect(novStmt.totalMaterialValue, equals(43750.0));
      expect(novStmt.totalMaterialPaymentReceived, equals(2500.0));
      expect(novStmt.totalAdvanceGiven, equals(15000.0));
      expect(novStmt.totalAdvanceRefundReceived, equals(3000.0)); // Cancelled 7,000 excluded!
      expect(
        SubVendorFinancialEngine.round2(
          novStmt.openingNetBalance +
              novStmt.totalMaterialPaymentReceived +
              novStmt.totalAdvanceRefundReceived -
              novStmt.totalMaterialValue -
              novStmt.totalAdvanceGiven,
        ),
        equals(novStmt.closingNetBalance),
      );

      // C. Unified Material Builder ignores Cancelled and RECEIPT_ACK
      final unified = UnifiedSubVendorMaterialBuilder.build(
        siteMaterials: siteMaterials,
        materialOutwards: allOutwards,
        accountLedgerEntries: allLedger,
        vendorIdFilter: vId,
      );
      expect(unified.netSiteMaterialTotal, equals(2950.0)); // 5900 - 2950 (ack & cancelled ignored!)
      expect(unified.outwardTotal, equals(46990.70)); // 3240.70 + 43750.00

      // D. Date-wise Outward Report Rows preserve INCLUSIVE / EXEMPT item snapshots
      final dateRows = SubVendorMaterialOutwardService.generateDateWiseReportRows(allOutwards);
      final novIncRow = dateRows.firstWhere((r) => r['material_name'] == 'Inverter Inclusive 3.3kW');
      expect(novIncRow['total_price'], equals(42750.0));
      expect(novIncRow['gst_amount'], equals(2035.71));

      // E. PDF & Excel Export Parity (no exceptions, non-empty valid files)
      final chronPdf = await SubVendorPdfService.generateVendorFullChronologicalLedgerPdfBytes(
        summary: ledger,
        vendor: vendor,
      );
      expect(String.fromCharCodes(chronPdf.take(5)), equals('%PDF-'));
      final passbookPdf = await SubVendorPdfService.generateBankPassbookMasterLedgerPdfBytes(
        summary: ledger,
        vendor: vendor,
      );
      expect(String.fromCharCodes(passbookPdf.take(5)), equals('%PDF-'));
      final outwardPdf = await SubVendorMaterialOutwardPdfService.generateDateWiseReportPdfBytes(allOutwards);
      expect(String.fromCharCodes(outwardPdf.take(5)), equals('%PDF-'));
      final acctPdf = await SubVendorAccountLedgerPdfService.generateAccountStatementPdfBytes(
        vendor: vendor,
        entries: purePortal,
        openingBalance: 0.0,
        totalCredit: 5500.0,
        totalDebit: 61990.70,
        closingBalance: -56490.70,
      );
      expect(String.fromCharCodes(acctPdf.take(5)), equals('%PDF-'));
      final monthlyXlsx = SubVendorStatementBuilder.buildMonthlyStatementExcel(
        vendor: vendor,
        statement: novStmt,
      );
      expect(monthlyXlsx.take(2).toList(), equals([0x50, 0x4B]));

      // F. Admin Reconciliation Engine verifies all 10 sections matched with 0.00 variance
      final auditRows = SubVendorReconciliationEngine.buildAuditReport(
        vendorId: vId,
        vendorName: vName,
        vendorCode: vCode,
        assignments: [activeSite, cancelledSite],
        siteMaterials: siteMaterials,
        materialOutwards: allOutwards,
        payouts: payouts,
        customerPayments: customerPayments,
        gstRecoveries: const [],
        accountLedgerEntries: allLedger,
      );
      expect(auditRows.length, equals(10));
      for (final r in auditRows) {
        expect(r.isMatched, isTrue, reason: '${r.sectionName} had variance ${r.difference}');
      }
    });

    testWidgets('Admin Calculation Reconciliation Screen renders all 10 audit rows & zero variances',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vendor = SubVendor(
        id: vId,
        vendorCode: vCode,
        name: vName,
        mobile: '9876543210',
        email: 'dhanshree@siya.com',
        status: 'Active',
      );
      final outward = SubVendorMaterialOutward(
        id: 'mo-w1',
        outwardNumber: 'OUT-20261120-0001',
        vendorId: vId,
        vendorName: vName,
        outwardDate: DateTime(2026, 11, 20),
        totalItems: 1,
        totalQuantity: 2.0,
        subtotal: 20000.0,
        totalGst: 1000.0,
        totalValue: 21000.0,
        status: 'Active',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorCalculationReconciliationScreen(
            preloadedVendors: const [vendor],
            preloadedOutwards: [outward],
            preloadedAssignments: const [],
            preloadedMaterials: const [],
            preloadedPayouts: const [],
            preloadedCustomerPayments: const [],
            preloadedGstRecoveries: const [],
            preloadedLedgerEntries: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Calculation Reconciliation Tool'), findsOneWidget);
      expect(find.textContaining('ALL SECTIONS RECONCILED'), findsOneWidget);
      expect(find.textContaining('1. Sub Vendor Dashboard'), findsOneWidget);
      expect(find.textContaining('10. Admin Web Panel'), findsOneWidget);
    });

    test('Customer Receivables separate accounts keep Margin, Cash, Loan, Other, Overdue, & Flagged strict', () {
      const v1 = vId;
      const v2 = 'vnd-other-iso';
      final loanSite = VendorSiteAssignment(
        id: 'asg-rec-loan',
        vendorId: v1,
        vendorName: vName,
        customerId: 'cust-rec-1',
        customerName: 'Prakash Kale',
        consumerNo: 'CN-REC-001',
        assignedDate: DateTime(2026, 11, 1),
        paymentType: 'Bank Loan Customer',
        quotationTotalAmount: 200000.0,
        expectedLoanAmount: 180000.0,
        remaining10Percent: 20000.0,
        loanSanctionedAmount: 180000.0, // Sanction MUST NOT count as Disbursed
        totalLoanCredited: 90000.0, // Only 90k disbursed so far
        customerPaymentDueDate: DateTime(2026, 10, 15), // Past due -> Overdue!
        status: 'In Progress',
      );
      final cashSite = VendorSiteAssignment(
        id: 'asg-rec-cash',
        vendorId: v1,
        vendorName: vName,
        customerId: 'cust-rec-2',
        customerName: 'Meena Patil',
        consumerNo: 'CN-REC-002',
        assignedDate: DateTime(2026, 11, 5),
        paymentType: 'Cash Customer',
        quotationTotalAmount: 150000.0,
        totalCashReceived: 100000.0,
        customerPaymentDueDate: DateTime(2099, 1, 1), // Not overdue
        status: 'Assigned',
      );
      final cancelledSite = VendorSiteAssignment(
        id: 'asg-rec-canc',
        vendorId: v1,
        vendorName: vName,
        customerId: 'cust-rec-canc',
        customerName: 'Cancelled Site',
        consumerNo: 'CN-CANC',
        assignedDate: DateTime(2026, 11, 1),
        quotationTotalAmount: 100000.0,
        status: 'Cancelled',
      );
      final otherVendorSite = VendorSiteAssignment(
        id: 'asg-rec-v2',
        vendorId: v2,
        customerId: 'cust-rec-v2',
        customerName: 'Other Vendor Customer',
        assignedDate: DateTime(2026, 11, 1),
        quotationTotalAmount: 500000.0,
        status: 'Assigned',
      );

      final payments = [
        // 1. Margin payment on Loan site (12,000 approved)
        VendorCustomerPayment(
          id: 'vcp-margin-1',
          assignmentId: loanSite.id,
          vendorId: v1,
          customerId: loanSite.customerId,
          customerName: loanSite.customerName,
          consumerNo: loanSite.consumerNo,
          paymentType: 'CASH',
          paymentStage: 'ADVANCE',
          amount: 12000.0,
          paymentDate: DateTime(2026, 11, 2),
          paymentMode: 'UPI',
          referenceNumber: 'UTR-MR-12K',
          receiptNumber: 'MR-2026-01',
          status: 'Approved',
        ),
        // 2. Duplicate/approved loan disbursement matching totalLoanCredited = 90,000
        VendorCustomerPayment(
          id: 'vcp-loan-1',
          assignmentId: loanSite.id,
          vendorId: v1,
          customerId: loanSite.customerId,
          customerName: loanSite.customerName,
          consumerNo: loanSite.consumerNo,
          paymentType: 'BANK_LOAN',
          paymentStage: 'LOAN_CREDIT',
          amount: 90000.0,
          paymentDate: DateTime(2026, 11, 10),
          paymentMode: 'NEFT/RTGS',
          referenceNumber: 'LOAN-DISB-90K',
          status: 'Approved',
        ),
        // 3. Pending Cash payment on Cash site (MUST NOT count as Received)
        VendorCustomerPayment(
          id: 'vcp-cash-pend',
          assignmentId: cashSite.id,
          vendorId: v1,
          customerId: cashSite.customerId,
          customerName: cashSite.customerName,
          consumerNo: cashSite.consumerNo,
          paymentType: 'CASH',
          paymentStage: 'FINAL',
          amount: 50000.0,
          paymentDate: DateTime(2026, 11, 20),
          paymentMode: 'Cheque',
          referenceNumber: 'CHQ-50K-PEND',
          status: 'Pending',
        ),
        // 4. Approved Cash payment on Cash site (100,000)
        VendorCustomerPayment(
          id: 'vcp-cash-1',
          assignmentId: cashSite.id,
          vendorId: v1,
          customerId: cashSite.customerId,
          customerName: cashSite.customerName,
          consumerNo: cashSite.consumerNo,
          paymentType: 'CASH',
          paymentStage: 'PARTIAL',
          amount: 100000.0,
          paymentDate: DateTime(2026, 11, 8),
          paymentMode: 'Bank Transfer',
          referenceNumber: 'UTR-CASH-100K',
          status: 'Approved',
        ),
        // 5. Other Receivable (Extra Material / Transport) - 8,000 approved + 4,000 pending
        VendorCustomerPayment(
          id: 'cpt_other-1',
          assignmentId: cashSite.id,
          vendorId: v1,
          customerId: cashSite.customerId,
          customerName: cashSite.customerName,
          consumerNo: cashSite.consumerNo,
          paymentType: 'CASH',
          paymentStage: 'ADDITIONAL',
          additionalCategory: 'EXTRA_MATERIAL',
          amount: 8000.0,
          paymentDate: DateTime(2026, 11, 12),
          paymentMode: 'Cash',
          referenceNumber: 'ADD-MAT-8K',
          status: 'Approved',
        ),
        VendorCustomerPayment(
          id: 'cpt_other-2',
          assignmentId: cashSite.id,
          vendorId: v1,
          customerId: cashSite.customerId,
          customerName: cashSite.customerName,
          consumerNo: cashSite.consumerNo,
          paymentType: 'CASH',
          paymentStage: 'OTHER',
          additionalCategory: 'TRANSPORT',
          amount: 4000.0,
          paymentDate: DateTime(2026, 11, 15),
          paymentMode: 'UPI',
          referenceNumber: 'ADD-TRN-4K',
          status: 'Pending',
        ),
        // 6. Ambiguous CRM payment on Loan site without category -> Flagged for Admin Review!
        VendorCustomerPayment(
          id: 'cpt_ambig-1',
          assignmentId: loanSite.id,
          vendorId: v1,
          customerId: loanSite.customerId,
          customerName: loanSite.customerName,
          consumerNo: loanSite.consumerNo,
          paymentType: 'CASH',
          rawPaymentType: 'Payment',
          paymentStage: 'PARTIAL',
          amount: 5000.0,
          paymentDate: DateTime(2026, 11, 18),
          paymentMode: 'Online',
          referenceNumber: 'AMBIG-5K',
          status: 'Approved',
        ),
      ];

      // Duplicate Margin Receipt doc matching MR-2026-01 (12,000) MUST NOT double count
      final dupMarginDoc = CustomerMarginReceipt.create(
        customerId: loanSite.customerId,
        consumerNo: loanSite.consumerNo!,
        customerName: loanSite.customerName!,
        address: 'Nashik',
        villageCity: 'Nashik',
        district: 'Nashik',
        mobileNo: '9876543210',
        receiptNo: 'MR-2026-01',
        totalSystemCost: 200000.0,
        bankLoanAmount: 180000.0,
        marginAmount: 12000.0,
        transactionRef: 'UTR-MR-12K',
        paymentDate: DateTime(2026, 11, 2),
      );

      final rec = SubVendorFinancialEngine.computeCustomerReceivables(
        assignments: [loanSite, cashSite, cancelledSite, otherVendorSite],
        customerPayments: payments,
        marginReceipts: [dupMarginDoc],
        vendorId: v1,
        asOfDate: DateTime(2026, 12, 1),
      );

      // Verify strict account separation
      expect(rec.marginReceipt.totalAmount, equals(20000.0));
      expect(rec.marginReceipt.receivedAmount, equals(12000.0)); // Never double counted!
      expect(rec.marginReceipt.pendingAmount, equals(8000.0));

      expect(rec.customerCash.totalAmount, equals(150000.0));
      expect(rec.customerCash.receivedAmount, equals(100000.0)); // Pending 50k excluded
      expect(rec.customerCash.pendingAmount, equals(50000.0));

      expect(rec.loanAccount.totalAmount, equals(180000.0));
      expect(rec.loanAccount.receivedAmount, equals(90000.0)); // Sanction 180k != Disbursed 90k
      expect(rec.loanAccount.pendingAmount, equals(90000.0));

      expect(rec.otherReceivables.totalAmount, equals(12000.0));
      expect(rec.otherReceivables.receivedAmount, equals(8000.0));
      expect(rec.otherReceivables.pendingAmount, equals(4000.0));

      // Total Receivables = 8k + 50k + 90k + 4k = 1,52,000.00
      expect(rec.totalPendingAmount, equals(152000.0));
      expect(rec.totalAmountReceived, equals(210000.0));
      // Overdue only from loanSite (8k margin + 90k loan = 98k), kept separate from Pending!
      expect(rec.totalOverdueAmount, equals(98000.0));
      expect(rec.overdueSitesCount, equals(1));
      // Unclassified flagged for Admin Review (never guessed!)
      expect(rec.flaggedForAdminReviewCount, equals(1));
      expect(rec.flaggedForAdminReview.first.referenceNumber, equals('AMBIG-5K'));

      // Verify Reconciliation Engine agrees 100%
      final recAuditRows = SubVendorReconciliationEngine.buildCustomerReceivablesAuditRows(
        vendorId: v1,
        vendorName: vName,
        assignments: [loanSite, cashSite, cancelledSite],
        customerPayments: payments,
        marginReceipts: [dupMarginDoc],
        asOfDate: DateTime(2026, 12, 1),
      );
      expect(recAuditRows.length, equals(5));
      for (final row in recAuditRows) {
        expect(row.isMatched, isTrue);
      }
      expect(recAuditRows.first.expectedTotal, equals(152000.0));
    });

    testWidgets('Admin Management Customer Payments tab displays 5 separated receivable cards & drilldown',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vendor = SubVendor(
        id: vId,
        vendorCode: vCode,
        name: vName,
        mobile: '9876543210',
        email: 'dhanshree@siya.com',
        status: 'Active',
      );
      final loanSite = VendorSiteAssignment(
        id: 'asg-adm-1',
        vendorId: vId,
        vendorName: vName,
        customerId: 'cust-adm-1',
        customerName: 'Ramesh Jadhav',
        consumerNo: 'CN-ADM-101',
        assignedDate: DateTime(2026, 11, 1),
        paymentType: 'Bank Loan Customer',
        quotationTotalAmount: 200000.0,
        expectedLoanAmount: 180000.0,
        remaining10Percent: 20000.0,
        loanSanctionedAmount: 180000.0,
        totalLoanCredited: 60000.0,
        status: 'Assigned',
      );
      final loanPay = VendorCustomerPayment(
        id: 'vcp-adm-loan-1',
        assignmentId: loanSite.id,
        vendorId: vId,
        customerId: loanSite.customerId,
        customerName: loanSite.customerName,
        consumerNo: loanSite.consumerNo,
        paymentType: 'BANK_LOAN',
        paymentStage: 'LOAN_CREDIT',
        amount: 60000.0,
        paymentDate: DateTime(2026, 11, 12),
        paymentMode: 'NEFT/RTGS',
        referenceNumber: 'UTR-ADM-LOAN-60K',
        status: 'Approved',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorManagementScreen(
            initialTabIndex: 5,
            debugVendors: const [vendor],
            debugAssignments: [loanSite],
            debugCustomerPayments: [loanPay],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total Receivables'), findsOneWidget);
      expect(find.text('Margin Receipt'), findsOneWidget);
      expect(find.text('Customer Cash'), findsOneWidget);
      expect(find.text('Loan Account'), findsOneWidget);
      expect(find.text('Other Receivables'), findsOneWidget);

      await tester.tap(find.text('Loan Account'));
      await tester.pumpAndSettle();

      expect(find.text('Loan Account — Transaction List'), findsOneWidget);
      expect(find.text('UTR-ADM-LOAN-60K'), findsOneWidget);
      expect(find.text('CN-ADM-101'), findsOneWidget);
    });
  });
}
