import 'package:admin_panel/screens/sub_vendor_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  testWidgets('Financial Summaries tab renders without ParentDataWidget grey screen error across desktop & narrow viewports', (tester) async {
    final vendor = SubVendor(
      id: 'vnd-dhanshree',
      vendorCode: 'SIYA-VND',
      name: 'Dhanshree solar',
      mobile: '8600952048',
      email: 'dhanshree@vendor.siyasolar.com',
      defaultRatePerKw: 1000.0,
    );

    final assignments = [
      VendorSiteAssignment(
        id: 'asg-1',
        vendorId: vendor.id,
        customerId: 'cust-1',
        customerName: 'PANDURANG SHIRSAGAR',
        consumerNo: '097030010608',
        assignedDate: DateTime(2026, 11, 1),
        siteCapacityKw: 3.5,
        ratePerKw: 1000.0,
        vendorCharges: 3500.0,
        otherExpenses: 500.0,
        totalCustomerSiteAmount: 222222.0,
        loanSanctionedAmount: 200000.0,
        totalLoanCredited: 200000.0,
        totalCashReceived: 0.0,
        totalCustomerReceived: 200000.0,
        customerOutstanding: 0.0,
        paymentType: 'Bank Loan Customer',
      ),
    ];

    final extras = <String, Map<String, double>>{
      vendor.id: {
        'materialOutwardCost': 50000.0,
        'directVendorPayments': 10000.0,
        'directAdvancesGiven': 5000.0,
        'directAdvanceRefunds': 2000.0,
      },
    };

    for (final size in const [Size(1280, 900), Size(720, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorManagementScreen(
            initialTabIndex: 6,
            debugVendors: [vendor],
            debugAssignments: assignments,
            debugMaterials: const [],
            debugPayouts: const [],
            debugCustomerPayments: const [],
            debugGstRecoveries: const [],
            debugCentralExtras: extras,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Dhanshree solar'), findsOneWidget);
      expect(find.text('(SIYA-VND)'), findsOneWidget);
      expect(find.text('Settlement Calculator'), findsWidgets);
      expect(find.text('Export Statement'), findsOneWidget);
      expect(find.text('Bank Master Ledger'), findsOneWidget);
      expect(find.text('Sites'), findsOneWidget);
      expect(find.text('Capacity'), findsOneWidget);
      expect(find.text('Collection'), findsOneWidget);
      expect(find.text('Material Cost'), findsOneWidget);
      expect(find.text('Direct Paid'), findsOneWidget);
      expect(find.text('Adv. Refund'), findsOneWidget);
      expect(find.text('SIYA Fee'), findsOneWidget);
      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('Net GST'), findsOneWidget);
      expect(find.text('Paid / Adv'), findsOneWidget);
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Material Tracking tab displays Site badges and Link Site controls across desktop, tablet & narrow viewports', (tester) async {
    final vendor = SubVendor(
      id: 'vnd-dhanshree',
      vendorCode: 'SIYA-VND',
      name: 'Dhanshree solar',
      mobile: '8600952048',
      email: 'dhanshree@vendor.siyasolar.com',
      defaultRatePerKw: 1000.0,
    );

    final assignment = VendorSiteAssignment(
      id: 'asg-1',
      vendorId: vendor.id,
      customerId: 'cust-1',
      customerName: 'PANDURANG SHIRSAGAR',
      consumerNo: '097030010608',
      assignedDate: DateTime(2026, 11, 1),
      siteCapacityKw: 3.5,
      ratePerKw: 1000.0,
      vendorCharges: 3500.0,
    );

    final siteMat = VendorMaterialTransaction(
      id: 'vmt-1',
      assignmentId: assignment.id,
      vendorId: vendor.id,
      customerId: assignment.customerId,
      transactionType: 'ISSUE',
      transactionDate: DateTime(2026, 11, 20),
      itemName: '550W Solar Panel',
      itemCategory: 'SOLAR_PANEL',
      gstRate: 5.0,
      quantity: 6,
      unit: 'NOS',
      unitRate: 10000,
      taxableAmount: 60000,
      gstAmount: 3000,
      totalAmount: 63000,
    );

    final unlinkedOutward = SubVendorMaterialOutward(
      id: 'out-1',
      outwardNumber: 'OUT-20261201-0001',
      vendorId: vendor.id,
      vendorName: vendor.name,
      outwardDate: DateTime(2026, 12, 1),
      totalItems: 1,
      totalQuantity: 50,
      subtotal: 5000,
      totalGst: 900,
      totalValue: 5900,
      status: 'Active',
      items: const [
        SubVendorMaterialOutwardItem(
          id: 'oi-1',
          outwardId: 'out-1',
          materialName: 'DC Cable 4 sqmm',
          unit: 'METER',
          quantity: 50,
          unitRate: 100,
          gstPercentage: 18,
          baseAmount: 5000,
          gstAmount: 900,
          totalPrice: 5900,
        ),
      ],
    );

    for (final size in const [Size(1400, 900), Size(1024, 768), Size(720, 800), Size(420, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorManagementScreen(
            initialTabIndex: 3, // Material Tracking tab
            debugVendors: [vendor],
            debugAssignments: [assignment],
            debugMaterials: [siteMat],
            debugOutwards: [unlinkedOutward],
            debugPayouts: const [],
            debugCustomerPayments: const [],
            debugGstRecoveries: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final materialScrollable = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(find.text('DC Cable 4 sqmm'), -150, scrollable: materialScrollable);
      expect(find.text('DC Cable 4 sqmm'), findsOneWidget);
      expect(find.text('🏭 Unlinked — Click to Link Site'), findsOneWidget);
      expect(find.text('Link Site'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('550W Solar Panel'), 150, scrollable: materialScrollable);
      expect(find.text('550W Solar Panel'), findsOneWidget);
      expect(find.textContaining('📍 Site: PANDURANG SHIRSAGAR'), findsOneWidget);
      expect(find.byTooltip('Change / Re-link Customer Site'), findsOneWidget);
    }

    // Ensure 'Link Site' is centered in view before tapping
    await tester.ensureVisible(find.text('Link Site'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link Site'));
    await tester.pumpAndSettle();
    expect(find.text('Link Site — OUT-20261201-0001'), findsOneWidget);
    expect(find.text('+ Assign New Site to this Vendor'), findsOneWidget);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('Site Assignments tab allows editing Site Capacity (kW) with live SIYA Charges preview', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;

    final vendor = SubVendor(
      id: 'vnd-dhanshree',
      vendorCode: 'SIYA-VND',
      name: 'Dhanshree solar',
      mobile: '8600952048',
      email: 'dhanshree@vendor.siyasolar.com',
      defaultRatePerKw: 1000.0,
    );

    final assignment = VendorSiteAssignment(
      id: 'asg-1',
      vendorId: vendor.id,
      vendorName: vendor.name,
      vendorCode: vendor.vendorCode,
      customerId: 'cust-1',
      customerName: 'PANDURANG SHIRSAGAR',
      consumerNo: '097030010608',
      assignedDate: DateTime(2026, 11, 1),
      siteCapacityKw: 3.5,
      ratePerKw: 1000.0,
      vendorCharges: 3500.0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SubVendorManagementScreen(
          initialTabIndex: 2, // Site Assignments tab
          debugVendors: [vendor],
          debugAssignments: [assignment],
          debugMaterials: const [],
          debugOutwards: const [],
          debugPayouts: const [],
          debugCustomerPayments: const [],
          debugGstRecoveries: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Capacity: 3.5 kW'), findsOneWidget);

    await tester.tap(find.text('Capacity: 3.5 kW'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Site Capacity & Fee'), findsOneWidget);
    expect(find.text('₹3,500.00'), findsOneWidget);

    // Update capacity from 3.50 to 5.00 and check live fee preview becomes ₹5,000.00
    final capacityField = find.widgetWithText(TextFormField, '3.50');
    await tester.enterText(capacityField, '5.0');
    await tester.pumpAndSettle();
    expect(find.text('₹5,000.00'), findsOneWidget);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
