import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/screens/home_screen.dart';
import 'package:mobile_app/screens/settings_screen.dart';
import 'package:mobile_app/screens/tasks_list_screen.dart';
import 'package:mobile_app/screens/leads_screen.dart';
import 'package:mobile_app/screens/payment_reports_screen.dart';
import 'package:mobile_app/screens/sub_vendor_dashboard_screen.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Mobile App — App-Wide Menu Navigation, Details & Role Isolation Tests', () {
    testWidgets('1. Admin/Full Staff Home renders all authorized modules and stage shortcuts cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: {
              'id': 'admin-mobile-1',
              'full_name': 'Manoj Admin',
              'email': 'admin@siyasolar.com',
              'role': 'admin',
              'is_active': true,
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Leads & Prospects'), findsOneWidget);
      expect(find.textContaining('Central Task Manager'), findsOneWidget);
      expect(find.text('Document Tasks'), findsOneWidget);
      expect(find.text('Payments'), findsOneWidget);
      expect(find.text('Payment Reports & Analytics'), findsOneWidget);
      expect(find.text('Sub-Vendor Admin Hub (All 6 Entries)'), findsOneWidget);
      expect(find.text('Subsidy'), findsOneWidget); // Site type toggle pill

      await tester.drag(find.byType(ListView).first, const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(find.text('Feasibility'), findsOneWidget);
      expect(find.text('Installation'), findsOneWidget);
      expect(find.text('RTS'), findsOneWidget);
      expect(find.text('Subsidy'), findsOneWidget); // Stage card
    });

    testWidgets('2. Custom restricted staff role hides unauthorized Payments & Leads modules and enforces tab lock',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: {
              'id': 'staff-ops-1',
              'full_name': 'Field Tech',
              'email': 'tech@siyasolar.com',
              'role': 'staff',
              'is_active': true,
              'permissions': {
                'installation': ['view'],
                // Intentionally no 'payment', no 'leads', no 'customer'
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Custom permission map must NOT fall through to permissive role defaults
      expect(find.text('Leads & Prospects'), findsNothing);
      expect(find.text('Payments'), findsNothing);
      expect(find.text('Payment Reports & Analytics'), findsNothing);
      expect(find.text('Document Tasks'), findsNothing);

      // Tapping restricted Customers tab displays access restriction instead of raw records
      await tester.tap(find.text('Customers'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Customers Access Restricted'), findsOneWidget);
    });

    testWidgets('3. MobileSettingsScreen opens Notification Preferences bottom sheet and AppInformationScreen',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: MobileSettingsScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Notification Alerts'));
      await tester.pumpAndSettle();

      expect(find.text('Notification Preferences'), findsOneWidget);
      expect(find.text('Site & Stage Updates'), findsOneWidget);
      expect(find.text('Payment & Follow-up Alerts'), findsOneWidget);
      expect(find.text('App Update Notifications'), findsOneWidget);

      // Close sheet via back navigation
      Navigator.of(tester.element(find.text('Notification Preferences'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('App Information'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('App Information'), findsWidgets);
    });

    testWidgets('4. Document Tasks, Leads & Payment Reports screens open cleanly with refresh & empty states',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: TasksListScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Document Tasks'), findsOneWidget);
      expect(find.text('All Tasks'), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(home: MobileLeadsScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Leads & Prospects'), findsOneWidget);
      expect(find.text('New Lead'), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(home: PaymentReportsScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Payment Reports & Analytics'), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    });

    testWidgets('5. Sub-Vendor Customer Payments menu shows assigned-site receipts only (including Cancelled) and isolates Vendor B',
        (tester) async {
      final vendorA = SubVendor(
        id: 'vnd-a',
        vendorCode: 'SIYA-VND-A',
        name: 'Vendor Alpha',
        mobile: '9800000001',
        email: 'a@siyasolar.com',
        isActive: true,
        status: 'Active',
      );
      final sites = [
        VendorSiteAssignment(
          id: 'site-a-101',
          vendorId: 'vnd-a',
          customerId: 'cust-a-1',
          customerName: 'Ramesh Patil',
          consumerNo: 'CN-1001',
          siteCapacityKw: 3.0,
          assignedDate: DateTime(2026, 11, 20),
        ),
      ];
      final custPayments = [
        VendorCustomerPayment(
          id: 'cpt_REC-501',
          assignmentId: 'site-a-101',
          vendorId: 'vnd-a',
          customerId: 'cust-a-1',
          paymentType: 'CASH',
          paymentStage: 'PARTIAL',
          amount: 45000.0,
          paymentDate: DateTime(2026, 11, 25),
          paymentMode: 'UPI',
          referenceNumber: 'UTR998811',
          remarks: 'First installment',
          status: 'Approved',
          customerName: 'Ramesh Patil',
          consumerNo: 'CN-1001',
        ),
        VendorCustomerPayment(
          id: 'cpt_REC-502',
          assignmentId: 'site-a-101',
          vendorId: 'vnd-a',
          customerId: 'cust-a-1',
          paymentType: 'CASH',
          paymentStage: 'PARTIAL',
          amount: 10000.0,
          paymentDate: DateTime(2026, 11, 26),
          paymentMode: 'Cash',
          referenceNumber: 'CANC-02',
          remarks: 'Reversed entry',
          status: 'Cancelled',
          customerName: 'Ramesh Patil',
          consumerNo: 'CN-1001',
        ),
        VendorCustomerPayment(
          id: 'cpt_REC-999',
          assignmentId: 'site-b-999',
          vendorId: 'vnd-b',
          customerId: 'cust-b-9',
          paymentType: 'BANK_LOAN',
          paymentStage: 'LOAN_CREDIT',
          amount: 90000.0,
          paymentDate: DateTime(2026, 11, 27),
          paymentMode: 'NEFT',
          referenceNumber: 'UTR-OTHER-B',
          status: 'Approved',
          customerName: 'Other Vendor Customer',
          consumerNo: 'CN-9999',
        ),
      ];
      final outwards = [
        SubVendorMaterialOutward(
          id: 'out-1',
          vendorId: 'vnd-a',
          vendorName: 'Solar Vendor A',
          outwardNumber: 'OUT-1',
          outwardDate: DateTime(2026, 11, 21),
          totalValue: 100000.0,
          totalGst: 5000.0,
          subtotal: 95238.10,
          status: 'Active',
        ),
      ];
      final ledger = [
        SubVendorAccountLedgerEntry(
          id: 'le-out-1',
          vendorId: 'vnd-a',
          vendorName: 'Solar Vendor A',
          transactionDate: DateTime(2026, 11, 21),
          transactionType: 'MATERIAL_OUTWARD',
          category: 'MATERIAL',
          particulars: 'Material Outward OUT-1',
          debitAmount: 100000.0,
          creditAmount: 0.0,
          referenceNumber: 'OUT-1',
          status: 'Active',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: vendorA,
            preloadedAssignments: sites,
            preloadedCustomerPayments: custPayments,
            preloadedOutwards: outwards,
            preloadedLedgerEntries: ledger,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final custPaymentsTab = find.text('Customer Payments');
      await tester.ensureVisible(custPaymentsTab);
      await tester.tap(custPaymentsTab);
      await tester.pumpAndSettle();

      expect(find.textContaining('Ramesh Patil'), findsWidgets);
      expect(find.textContaining('REC-501'), findsOneWidget);
      expect(find.textContaining('UTR998811'), findsOneWidget);
      expect(find.textContaining('First installment'), findsOneWidget);
      expect(find.textContaining('Cancelled'), findsWidgets);
      // Overall active total = ₹45,000.00 (excludes ₹10,000 Cancelled and ₹90,000 Vendor B!)
      expect(find.text('₹45,000.00'), findsWidgets);
      expect(find.textContaining('Other Vendor Customer'), findsNothing);
      expect(find.textContaining('UTR-OTHER-B'), findsNothing);
      // Read-only: no Add/Edit/Delete controls
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.text('Add Payment'), findsNothing);
    });
  });
}
