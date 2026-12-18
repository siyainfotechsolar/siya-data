import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/config/app_config.dart';
import 'package:mobile_app/screens/admin_sales_login_screen.dart';
import 'package:mobile_app/screens/home_screen.dart';
import 'package:mobile_app/screens/login_screen.dart';
import 'package:mobile_app/screens/pm_customer_detail_mobile_screen.dart';
import 'package:mobile_app/screens/pm_customer_form_mobile_screen.dart';
import 'package:mobile_app/screens/pm_surya_ghar_mobile_screen.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Mobile App — PM Surya Ghar Registration Manager Tests', () {
    testWidgets('1. Admin & permitted staff see PM Surya Ghar Registration module tile on Home',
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
              'id': 'staff-pm-1',
              'full_name': 'Branch Staff',
              'email': 'branch@siyasolar.com',
              'role': 'office_staff',
              'is_active': true,
              'permissions': {
                'pm_surya_ghar': ['view', 'create', 'edit'],
                'customer': ['view'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('PM Surya Ghar Registration'), findsOneWidget);
    });

    testWidgets('2. Unauthorized staff without pm_surya_ghar permission do not see module tile',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: {
              'id': 'staff-inst-1',
              'full_name': 'Installer',
              'email': 'inst@siyasolar.com',
              'role': 'staff',
              'is_active': true,
              'permissions': {
                'installation': ['view'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('PM Surya Ghar Registration'), findsNothing);
    });

    test('3. Combined search filters and Cash vs Loan calculations match Mobile & Web', () {
      final records = [
        PmSuryaGharRegistration(
          id: 'reg-1',
          customerId: 'c-1',
          customerName: 'Prakash Patil',
          mobile: '9822001122',
          consumerNo: '4455667788',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          systemCapacity: '3kW',
          assignedStaffId: 'st-1',
          assignedStaffName: 'Ramesh',
          paymentType: PmPaymentType.loan,
          registrationStatus: PmRegistrationStatus.readyForRegistration,
          documentCompletionStatus: 'Complete',
          loanApplicationStatus: 'Applied',
          appliedLoanAmount: 180000,
          loanSanctionStatus: 'Sanctioned',
          sanctionedAmount: 165000,
          disbursementStatus: 'Partially Disbursed',
          disbursedAmount: 100000,
        ),
      ];

      final filtered = PmSuryaGharEngine.applyFilters(
        records,
        const PmSearchFilters(
          branchId: 'br-1',
          villageId: 'v-1',
          paymentType: PmPaymentType.loan,
          documentStatus: 'Complete',
          registrationStatus: PmRegistrationStatus.readyForRegistration,
          searchQuery: '445566',
        ),
      );
      expect(filtered.length, 1);
      expect(filtered.first.pendingLoanAmount, 65000);
      expect(filtered.first.cashBalanceAmount, 0);
    });

    testWidgets('4. Sub-Vendor sees scoped PM Surya Ghar leads, 6 KPIs, and Add Lead FAB',
        (tester) async {
      tester.view.physicalSize = const Size(640, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final records = [
        PmSuryaGharRegistration(
          id: 'reg-sv-a',
          customerId: 'c-sv-a',
          customerName: 'Own Vendor Lead',
          mobile: '9876543210',
          consumerNo: '9911001100',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.cash,
          registrationStatus: PmRegistrationStatus.registrationFailed,
          subVendorId: 'sv-own',
          subVendorName: 'Dhanshree solar',
          sourceType: 'Sub Vendor',
        ),
        PmSuryaGharRegistration(
          id: 'reg-sv-b',
          customerId: 'c-sv-b',
          customerName: 'Other Vendor Secret Customer',
          mobile: '9111222333',
          consumerNo: '8822001100',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          paymentType: PmPaymentType.loan,
          registrationStatus: PmRegistrationStatus.registeredSuccessfully,
          subVendorId: 'sv-other',
          subVendorName: 'Other Vendor',
          sourceType: 'Sub Vendor',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: PmSuryaGharMobileScreen(
            userRole: 'sub_vendor',
            isSubVendor: true,
            subVendorId: 'sv-own',
            subVendorName: 'Dhanshree solar',
            preloadedRegistrations: records,
            preloadedBranches: const [PmBranch(id: 'br-1', name: 'Betawad')],
            preloadedVillages: const [PmVillage(id: 'v-1', branchId: 'br-1', name: 'Betawad')],
            preloadedPortalSettings: const PmPortalSettings(portalStatus: PmPortalAvailability.portalOpen),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verifies 6 Sub-Vendor dashboard metrics
      expect(find.text('MY PM SURYA GHAR LEADS'), findsOneWidget);
      expect(find.text('Total Leads'), findsOneWidget);
      expect(find.text('Documents Pending'), findsOneWidget);
      expect(find.text('Registration Pending'), findsOneWidget);
      expect(find.text('Registration In Progress'), findsOneWidget);
      expect(find.text('Registered'), findsOneWidget);
      expect(find.text('Registration Failed'), findsOneWidget);
      expect(find.text('Add Lead'), findsOneWidget);

      // Verifies scoped count (1 own lead, NOT 2)
      expect(find.text('Customers (1)'), findsOneWidget);

      // Switch to Customers tab and verify strict isolation
      await tester.tap(find.text('Customers (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Own Vendor Lead'), findsOneWidget);
      expect(find.textContaining('Other Vendor Secret Customer'), findsNothing);

      // Switch to Villages tab and verify Reg Pending / Reg Completed display
      await tester.tap(find.text('Villages'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reg Pending:'), findsOneWidget);
      expect(find.textContaining('Reg Completed:'), findsOneWidget);
    });

    testWidgets('5. Sub-Vendor sees editable Village Name field and openAddLead opens Lead Form',
        (tester) async {
      tester.view.physicalSize = const Size(640, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: PmCustomerFormMobileScreen(
            branches: const [PmBranch(id: 'br-1', name: 'Betawad')],
            villages: const [PmVillage(id: 'v-1', branchId: 'br-1', name: 'Betawad')],
            staffList: const [],
            isSubVendor: true,
            subVendorId: 'sv-own',
            subVendorName: 'Dhanshree solar',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final villageField = find.widgetWithText(TextFormField, 'Village Name *');
      expect(villageField, findsOneWidget);
      await tester.enterText(villageField, 'Dondaicha');
      await tester.pump();
      expect(find.text('Dondaicha'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);

      // Verify openAddLead shortcut automatically opens the Lead Form
      await tester.pumpWidget(
        MaterialApp(
          home: PmSuryaGharMobileScreen(
            userRole: 'sub_vendor',
            isSubVendor: true,
            subVendorId: 'sv-own',
            subVendorName: 'Dhanshree solar',
            preloadedRegistrations: const [],
            preloadedBranches: const [PmBranch(id: 'br-1', name: 'Betawad')],
            preloadedVillages: const [],
            preloadedPortalSettings: const PmPortalSettings(portalStatus: PmPortalAvailability.portalOpen),
            openAddLead: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add PM Surya Ghar Customer'), findsOneWidget);
    });

    testWidgets('6. Sales Person sees SIYA ONE Dashboard Add New Lead, scoped leads & read-only official workflow',
        (tester) async {
      tester.view.physicalSize = const Size(640, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final ownLead = PmSuryaGharRegistration(
        id: 'reg-sp-1',
        customerId: 'c-sp-1',
        customerName: 'Rohan Patil',
        mobile: '9822112233',
        consumerNo: '7711002233',
        branchId: 'br-1',
        branchName: 'Betawad',
        villageId: 'v-1',
        villageName: 'Betawad',
        paymentType: PmPaymentType.loan,
        registrationStatus: PmRegistrationStatus.onHold,
        salesPersonId: 'sp-1',
        salesPersonName: 'Vikram Sales',
        sourceType: PmLeadSource.salesPerson,
        remarks: 'Waiting for clear electricity bill photo',
      );
      final otherLead = PmSuryaGharRegistration(
        id: 'reg-sp-2',
        customerId: 'c-sp-2',
        customerName: 'Hidden Lead',
        mobile: '9000000000',
        consumerNo: '5511002233',
        branchId: 'br-1',
        branchName: 'Betawad',
        villageId: 'v-1',
        villageName: 'Betawad',
        salesPersonId: 'sp-other',
        sourceType: PmLeadSource.salesPerson,
      );

      // 1) Home Dashboard renders simple Sales Person PM Surya Ghar Dashboard ONLY
      await tester.pumpWidget(
        MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: const {
              'id': 'sp-1',
              'full_name': 'Vikram Sales',
              'email': 'vikram@siyasolar.com',
              'role': 'sales',
              'is_active': true,
              'permissions': {
                'pm_surya_ghar': ['view', 'create', 'edit'],
              },
            },
            initialSalesLeadsForTesting: [ownLead, otherLead],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('SIYA ONE'), findsOneWidget);
      expect(find.text('PM Surya Ghar Lead Registration'), findsOneWidget);
      expect(find.text('Add New Lead'), findsOneWidget);
      expect(find.text('My Leads'), findsOneWidget);
      expect(find.text('1 of 1'), findsOneWidget);
      expect(find.text('Total Leads'), findsOneWidget);
      expect(find.text('Not Registered'), findsWidgets);
      expect(find.text('Registration Pending'), findsWidgets);
      expect(find.text('Registered Successfully'), findsWidgets);
      expect(find.textContaining('Rohan Patil'), findsOneWidget);
      expect(find.textContaining('Hidden Lead'), findsNothing);

      // Non-PM modules and bottom nav bar are completely hidden from Sales Person login
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Payments'), findsNothing);
      expect(find.text('Action Center'), findsNothing);
      expect(find.text('Sub-Vendors'), findsNothing);
      expect(find.text('Tasks'), findsNothing);

      // 2) PM Surya Ghar Manager scopes Sales Person to own leads + On Hold
      await tester.pumpWidget(
        MaterialApp(
          home: PmSuryaGharMobileScreen(
            userRole: 'sales',
            isSalesPerson: true,
            salesPersonId: 'sp-1',
            salesPersonName: 'Vikram Sales',
            preloadedRegistrations: [ownLead, otherLead],
            preloadedBranches: const [PmBranch(id: 'br-1', name: 'Betawad')],
            preloadedVillages: const [PmVillage(id: 'v-1', branchId: 'br-1', name: 'Betawad')],
            preloadedPortalSettings: const PmPortalSettings(portalStatus: PmPortalAvailability.portalOpen),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Customers (1)'), findsOneWidget);
      expect(find.text('Add New Lead'), findsOneWidget);
      expect(find.text('On Hold'), findsOneWidget);

      // 3) Detail screen locks official registration status for Sales Person
      await tester.pumpWidget(
        MaterialApp(
          home: PmCustomerDetailMobileScreen(
            registration: ownLead,
            portalSettings: const PmPortalSettings(portalStatus: PmPortalAvailability.portalOpen),
            branches: const [PmBranch(id: 'br-1', name: 'Betawad')],
            villages: const [PmVillage(id: 'v-1', branchId: 'br-1', name: 'Betawad')],
            staffList: const [],
            canEdit: true,
            canManageOfficialStatus: false,
            isSalesPerson: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Workflow'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Live Office Registration Status (Read-Only)'), findsOneWidget);
      expect(find.text('Save Workflow & Completion'), findsNothing);
    });

    testWidgets('7. MobileLoginScreen displays unified SIYA ONE branding and Login ID input',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MobileLoginScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('SIYA ONE'), findsOneWidget);
      expect(find.textContaining('Unified Login'), findsOneWidget);
      expect(find.text('Login ID / Mobile / Vendor Code / Email'), findsOneWidget);
    });

    test('8. Official SIYA ONE branding is applied across AndroidManifest, AppConfig and Info screen', () {
      expect(AppConfig.appName, 'SIYA ONE');
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest.contains('android:label="SIYA ONE"'), isTrue);
      final infoScreen = File('lib/screens/app_information_screen.dart').readAsStringSync();
      expect(infoScreen.contains('SIYA ONE Official Enterprise Portal'), isTrue);
      final receiptService = File('lib/services/payment_receipt_service.dart').readAsStringSync();
      expect(receiptService.contains('SIYA ONE — PAYMENT RECEIPT'), isTrue);
    });

    testWidgets('9. AdminSalesLoginScreen lets Admin add Sales Login & Password and blocks non-admin',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AdminSalesLoginScreen(
            roleOverrideForTest: 'sales',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unauthorized'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminSalesLoginScreen(
            roleOverrideForTest: 'admin',
            initialUsersForTesting: [
              {
                'id': 'sp-1',
                'full_name': 'Rahul Sales',
                'employee_id': 'SALES-01',
                'mobile': '9876543210',
                'role': 'sales',
                'is_active': true,
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rahul Sales'), findsOneWidget);
      expect(find.textContaining('SALES-01'), findsOneWidget);
      expect(find.text('Add Sales Login'), findsOneWidget);

      await tester.tap(find.text('Add Sales Login'));
      await tester.pumpAndSettle();
      expect(find.text('Add Sales Login & Password'), findsOneWidget);
      expect(find.text('Sales Login ID *'), findsOneWidget);
      expect(find.text('Password *'), findsOneWidget);
    });
  });
}
