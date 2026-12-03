import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:admin_panel/widgets/sub_vendor_dialogs.dart';

void main() {
  testWidgets('EditSiteQuotationDialog renders live 70:30 GST, 90:10 Loan & Revised Balance preview', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final assignment = VendorSiteAssignment(
      id: 'asg-edit-q-1',
      vendorId: 'vnd-edit-q-1',
      customerId: 'cust-edit-q-1',
      customerName: 'Suresh Jadhav',
      consumerNo: '1122334455',
      siteCapacityKw: 3.0,
      ratePerKw: 1000.0,
      vendorCharges: 3000.0,
      paymentType: 'Bank Loan Customer',
      refQuotationNo: 'SIYA-Q-2026-100',
      quotationTotalAmount: 200000.0,
      totalCustomerSiteAmount: 200000.0,
      customerPaidAmount: 20000.0,
      assignedDate: DateTime(2026, 11, 15),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditSiteQuotationDialog(assignment: assignment),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit Site Quotation (App-Wide Sync)'), findsOneWidget);
    expect(find.text('SIYA-Q-2026-100'), findsOneWidget);
    expect(find.textContaining('Expected 90% Bank Loan:'), findsOneWidget);
    expect(find.text('₹1,80,000.00'), findsWidgets);

    // Edit quotation total from 200,000 to 250,000 and verify live recalculated 90% loan & balance
    final amountField = find.widgetWithText(TextFormField, '200000.00');
    await tester.enterText(amountField, '250000');
    await tester.pumpAndSettle();

    // 90% of 250,000 = 225,000; 10% margin = 25,000; 250,000 - 20,000 collected = 230,000
    expect(find.text('₹2,25,000.00'), findsOneWidget);
    expect(find.text('₹25,000.00'), findsOneWidget);
    expect(find.text('₹2,30,000.00'), findsOneWidget);
  });
}
