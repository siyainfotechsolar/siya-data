import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('Quotation & Margin Receipt Sub Vendor aggregation', () {
    test('parseQuotationDocumentRow extracts customer quotation cleanly', () {
      final q = SubVendorCustomerReceivablesSummary.parseQuotationDocumentRow(
        {
          'id': 'doc-1',
          'customer_id': 'cust-1',
          'consumer_no': '096570001122',
          'document_name': 'Quotation_QT_101.pdf',
          'file_url': 'https://example.com/q.pdf',
          'created_at': '2026-12-20T10:00:00Z',
          'extracted_data': {
            'quotation_no': 'SIYA-QT-2026-101',
            'customer_name': 'Ramesh Patil',
            'system_capacity': '3 kW',
            'grand_total': 205000.0,
          },
        },
      );

      expect(q, isNotNull);
      expect(q!.quotationNo, 'SIYA-QT-2026-101');
      expect(q.customerName, 'Ramesh Patil');
      expect(q.consumerNo, '096570001122');
      expect(q.systemCapacity, '3 kW');
      expect(q.grandTotal, 205000.0);
    });

    test('buildMarginReceiptViewItems computes actual received and pending amounts', () {
      final site = VendorSiteAssignment(
        id: 'assign-1',
        vendorId: 'v-1',
        customerId: 'cust-1',
        customerName: 'Vishal Sisode',
        consumerNo: '096570005251',
        paymentType: 'Bank Loan',
        siteCapacityKw: 3.0,
        expectedLoanAmount: 184500.0,
        remaining10Percent: 20500.0,
        quotationTotalAmount: 205000.0,
        customerMarginReceived: 15000.0,
        totalCustomerReceived: 15000.0,
        customerOutstanding: 190000.0,
        assignedDate: DateTime(2026, 12, 1),
      );

      final payment = VendorCustomerPayment(
        id: 'pay-1',
        assignmentId: 'assign-1',
        vendorId: 'v-1',
        customerId: 'cust-1',
        paymentType: 'MARGIN',
        paymentStage: 'MARGIN_RECEIPT',
        amount: 15000.0,
        paymentDate: DateTime(2026, 12, 5),
        paymentMode: 'UPI',
        status: 'Approved',
      );

      final receipt = CustomerMarginReceipt(
        id: 'mr-1',
        customerId: 'cust-1',
        consumerNo: '096570005251',
        customerName: 'Vishal Sisode',
        address: 'Nardana',
        villageCity: 'Nardana',
        district: 'Dhule',
        mobileNo: '9876543210',
        receiptNo: 'SIYA-MMR-2026-5251',
        receiptDate: DateTime(2026, 12, 5),
        quotationNo: 'SIYA-QT-2026-5251',
        quotationDate: DateTime(2026, 12, 1),
        marginAmount: 20500.0,
        marginAmountInWords: 'Twenty Thousand Five Hundred Only',
        systemCapacity: '3 kW',
        totalSystemCost: 205000.0,
        bankLoanAmount: 184500.0,
        paymentMode: 'UPI',
        transactionRef: 'PENDING',
        paymentDate: DateTime(2026, 12, 5),
        pdfFileName: 'MarginReceipt_Vishal_5251.pdf',
        createdAt: DateTime(2026, 12, 5),
      );

      final summary = SubVendorCustomerReceivablesSummary.compute(
        vendorId: 'v-1',
        assignments: [site],
        customerPayments: [payment],
        marginReceipts: [receipt],
      );

      final items = SubVendorCustomerReceivablesSummary.buildMarginReceiptViewItems(
        receipts: [receipt, receipt], // duplicate check
        receivables: summary,
        assignments: [site],
      );

      expect(items.length, 1);
      expect(items.first.totalMarginAmount, closeTo(20500.0, 0.01));
      expect(items.first.amountReceived, closeTo(15000.0, 0.01));
      expect(items.first.pendingAmount, closeTo(5500.0, 0.01));
    });

    test('findOrSynthesize helpers resolve quotations & pending-safe margin receipts for My Sites', () {
      final loanSite = VendorSiteAssignment(
        id: 'assign-loan',
        vendorId: 'v-1',
        customerId: 'cust-loan',
        customerName: 'Gulab Suka Wadile',
        consumerNo: '097040022370',
        paymentType: 'Bank Loan Customer',
        siteCapacityKw: 3.3,
        customerTotalAmount: 200000.0,
        totalLoanCredited: 126000.0,
        assignedDate: DateTime(2026, 12, 12),
      );
      final cashSite = VendorSiteAssignment(
        id: 'assign-cash',
        vendorId: 'v-1',
        customerId: 'cust-cash',
        customerName: 'Vipula Khairnar',
        consumerNo: '096601042638',
        paymentType: 'Cash Customer',
        siteCapacityKw: 3.3,
        customerTotalAmount: 190000.0,
        assignedDate: DateTime(2026, 12, 10),
      );

      final synthQuote = SubVendorCustomerReceivablesSummary.findOrSynthesizeQuotationForSite(
        site: loanSite,
        quotations: const [],
      );
      expect(synthQuote, isNotNull);
      expect(synthQuote!.grandTotal, 200000.0);
      expect(synthQuote.quotationNo, contains('2370'));

      final summary = SubVendorCustomerReceivablesSummary.compute(
        vendorId: 'v-1',
        assignments: [loanSite, cashSite],
        customerPayments: const [],
      );
      final loanMargin = SubVendorCustomerReceivablesSummary.findOrSynthesizeMarginReceiptForSite(
        site: loanSite,
        marginReceipts: const [],
        receivables: summary,
      );
      expect(loanMargin, isNotNull);
      expect(loanMargin!.totalMarginAmount, closeTo(20000.0, 0.01));
      expect(loanMargin.amountReceived, closeTo(0.0, 0.01));
      expect(loanMargin.pendingAmount, closeTo(20000.0, 0.01));
      expect(loanMargin.receipt.isPendingConfirmation, isTrue);

      final cashMargin = SubVendorCustomerReceivablesSummary.findOrSynthesizeMarginReceiptForSite(
        site: cashSite,
        marginReceipts: const [],
        receivables: summary,
      );
      expect(cashMargin, isNull);

      final parsedQuote = SolarQuotation.fromJson({
        'id': 'q-1',
        'consumer_no': '097040022370',
        'quotation_no': 'SIYA-Q-2026-2370',
        'customer_name': 'Gulab Suka Wadile',
        'grand_total': 200000,
        'created_at': '2026-12-12T00:00:00.000Z',
        'metadata': {'quotation_date': '2026-12-12T00:00:00.000Z'},
      });
      expect(parsedQuote.quotationDate.year, 2026);
      expect(parsedQuote.quotationDate.month, 12);
      expect(parsedQuote.quotationDate.day, 12);
    });
  });

  group('MSEDCL Change of Name Sub Vendor model & permissions', () {
    test('MsedclSimplifiedStatus groups workflow statuses consistently', () {
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.newEntry), 'Pending');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.docsPending), 'Pending');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.correctionRequired), 'Pending');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.submitted), 'In Progress');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.msedclProcessing), 'In Progress');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.approved), 'Completed');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.nameChanged), 'Completed');
      expect(MsedclSimplifiedStatus.fromStatus(MsedclApplicationStatus.rejected), 'Rejected');
    });

    test('Notifications & Realtime config allow Sub Vendor Change of Name', () {
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'sub_vendor',
          moduleName: AppNotificationModules.msedclChangeOfName,
        ),
        isTrue,
      );
      expect(
        SubVendorRealtimeConfig.allTables,
        containsAll(['msedcl_name_change_applications', 'customer_quotations']),
      );
      expect(
        SubVendorRealtimeConfig.shouldReloadForPayload(
          table: 'msedcl_name_change_applications',
          newRecord: {'sub_vendor_id': 'v-1'},
          oldRecord: const {},
          vendorId: 'v-1',
        ),
        isTrue,
      );
      expect(
        SubVendorRealtimeConfig.shouldReloadForPayload(
          table: 'msedcl_name_change_applications',
          newRecord: {'sub_vendor_id': 'v-other'},
          oldRecord: const {},
          vendorId: 'v-1',
        ),
        isFalse,
      );
    });
  });
}
