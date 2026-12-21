import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/screens/sub_vendor_change_of_name_screen.dart';
import 'package:mobile_app/screens/sub_vendor_dashboard_screen.dart';
import 'package:mobile_app/screens/sub_vendor_quotations_margin_screen.dart';
import 'package:mobile_app/services/bank_loan_quotation_service.dart';
import 'package:mobile_app/services/margin_money_receipt_service.dart';
import 'package:mobile_app/services/msedcl_pdf_service.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  final vendor = SubVendor(
    id: 'v-test',
    vendorCode: 'SIYA-VND-01',
    name: 'Shree Solar Vendor',
    mobile: '9876543210',
    email: 'vendor@siyaone.in',
  );

  final site = VendorSiteAssignment(
    id: 'assign-1',
    vendorId: 'v-test',
    customerId: 'cust-1',
    customerName: 'Suresh Patil',
    consumerNo: '096570001234',
    paymentType: 'Bank Loan',
    siteCapacityKw: 3.0,
    quotationTotalAmount: 205000.0,
    expectedLoanAmount: 184500.0,
    customerMarginReceived: 20500.0,
    totalCustomerReceived: 20500.0,
    assignedDate: DateTime(2026, 12, 1),
  );

  final quotation = SolarQuotation(
    id: 'q-1',
    customerId: 'cust-1',
    consumerNo: '096570001234',
    customerName: 'Suresh Patil',
    address: 'Betawad',
    villageCity: 'Betawad',
    district: 'Dhule',
    mobileNo: '9876543210',
    quotationNo: 'SIYA-QT-2026-001',
    quotationDate: DateTime(2026, 12, 2),
    systemCapacity: '3 kW',
    totalSystemCost: 188247.0,
    gstAmount: 16753.0,
    grandTotal: 205000.0,
    amountInWords: 'Two Lakh Five Thousand Rupees Only',
    bankLoanAmount: 184500.0,
    customerContribution: 20500.0,
    pdfFileName: 'Quotation_Suresh_Patil.pdf',
    createdAt: DateTime(2026, 12, 2),
  );

  final receipt = CustomerMarginReceipt(
    id: 'mr-1',
    customerId: 'cust-1',
    consumerNo: '096570001234',
    customerName: 'Suresh Patil',
    address: 'Betawad',
    villageCity: 'Betawad',
    district: 'Dhule',
    mobileNo: '9876543210',
    receiptNo: 'SIYA-MMR-2026-001',
    receiptDate: DateTime(2026, 12, 5),
    quotationNo: 'SIYA-QT-2026-001',
    quotationDate: DateTime(2026, 12, 2),
    marginAmount: 20500.0,
    marginAmountInWords: 'Twenty Thousand Five Hundred Only',
    systemCapacity: '3 kW',
    totalSystemCost: 205000.0,
    bankLoanAmount: 184500.0,
    paymentMode: 'UPI',
    paymentDate: DateTime(2026, 12, 5),
    pdfFileName: 'MarginReceipt_Suresh_Patil.pdf',
    createdAt: DateTime(2026, 12, 5),
  );

  test('PDF bytes generators produce valid PDF headers on mobile', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final qBytes = await BankLoanQuotationService.generateQuotationPdfBytes(
      quotation: quotation,
    );
    expect(String.fromCharCodes(qBytes.take(5)), '%PDF-');

    final rBytes = await MarginMoneyReceiptService.generateReceiptPdfBytes(
      receipt: receipt,
    );
    expect(String.fromCharCodes(rBytes.take(5)), '%PDF-');
  });

  testWidgets('SubVendorQuotationsMarginScreen displays read-only quotes & margin receipts',
      (tester) async {
    final receivables = SubVendorCustomerReceivablesSummary.compute(
      vendorId: 'v-test',
      assignments: [site],
      customerPayments: const [],
      marginReceipts: [receipt],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SubVendorQuotationsMarginScreen(
          vendor: vendor,
          initialQuotations: [quotation],
          initialMarginReceipts: [receipt],
          receivables: receivables,
          assignments: [site],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Quotation No: SIYA-QT-2026-001 • Date: 02-12-2026'), findsOneWidget);
    expect(find.text('Suresh Patil'), findsOneWidget);
    expect(find.text('Print'), findsOneWidget);
    expect(find.text('WhatsApp PDF'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);

    await tester.tap(find.text('Margin Receipts (1)'));
    await tester.pumpAndSettle();
    expect(find.text('SIYA-MMR-2026-001'), findsOneWidget);
    expect(find.text('Total Margin'), findsOneWidget);
    expect(find.text('Received'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('SubVendorChangeOfNameScreen renders PDF actions, remarks, and locks completed apps',
      (tester) async {
    final pendingApp = MsedclChangeOfNameApplication(
      id: 'cn-1',
      applicationNo: 'MSEDCL-CN-202612-001',
      applicationDate: DateTime(2026, 12, 10),
      village: 'Betawad',
      status: MsedclApplicationStatus.correctionRequired,
      officeRemarks: 'Please upload clear 7/12 extract',
      subVendorId: 'v-test',
      subVendorName: 'Shree Solar Vendor',
      submittedRole: 'sub_vendor',
      oldFirstName: 'Old',
      oldConsumerFullName: 'Old Consumer',
      consumerNo: '096570009999',
      newFirstName: 'Kiran',
      newConsumerFullName: 'Kiran Deshmukh',
      newMobileNo: '9822001122',
      propertyAddress: 'Betawad',
      createdAt: DateTime(2026, 12, 10),
      updatedAt: DateTime(2026, 12, 10),
    );

    final completedApp = pendingApp.copyWith(
      id: 'cn-2',
      applicationNo: 'MSEDCL-CN-202612-002',
      newConsumerFullName: 'Approved Customer',
      status: MsedclApplicationStatus.approved,
      officeRemarks: '',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SubVendorChangeOfNameScreen(
          vendor: vendor,
          initialApplications: [pendingApp, completedApp],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Kiran Deshmukh'), findsOneWidget);
    expect(find.text('Approved Customer'), findsOneWidget);
    expect(find.text('Office Remarks: Please upload clear 7/12 extract'), findsOneWidget);
    expect(find.text('Preview PDF'), findsNWidgets(2));
    expect(find.text('Download'), findsNWidgets(2));
    expect(find.text('Print'), findsNWidgets(2));
    expect(find.text('WhatsApp PDF'), findsNWidgets(2));
    // Only pending/correction app allows uploading corrected docs; completed app is locked
    expect(find.text('Upload Corrected Docs'), findsOneWidget);
    expect(find.text('New Application'), findsOneWidget);

    final msedclPdf = await MsedclPdfService.generateCompleteApplicationPdf(pendingApp);
    expect(String.fromCharCodes(msedclPdf.take(5)), '%PDF-');
  });

  testWidgets('Tapping customer in My Sites opens Customer Details with Quotation & Margin Receipt',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SubVendorMobileDashboardScreen(
          preloadedVendor: vendor,
          preloadedAssignments: [site],
          preloadedMaterials: const [],
          preloadedOutwards: const [],
          preloadedPayouts: const [],
          preloadedCustomerPayments: const [],
          preloadedMarginReceipts: [receipt],
          preloadedLedgerEntries: const [],
          preloadedNotifications: const [],
          preloadedQueries: const [],
          preloadedAudits: const [],
          initialTabIndex: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tap for Details, Quotation & Margin Receipt'), findsOneWidget);
    await tester.tap(find.text('Suresh Patil'));
    await tester.pumpAndSettle();

    expect(find.text('Quotation & Margin Receipt'), findsOneWidget);
    expect(find.text('Customer Quotation'), findsOneWidget);
    expect(find.text('Margin Money Receipt'), findsOneWidget);
    expect(find.text('SIYA-MMR-2026-001'), findsOneWidget);
    expect(find.text('View'), findsNWidgets(2));
    expect(find.text('Download'), findsNWidgets(2));
    expect(find.text('Print'), findsNWidgets(2));
    expect(find.text('WhatsApp PDF'), findsNWidgets(2));
  });
}
