import 'package:admin_panel/screens/sub_vendor_calculation_reconciliation_screen.dart';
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
  });
}
