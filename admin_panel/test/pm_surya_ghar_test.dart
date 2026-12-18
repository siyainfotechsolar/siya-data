import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:admin_panel/config/app_config.dart';
import 'package:admin_panel/screens/dashboard_screen.dart';
import 'package:admin_panel/screens/login_screen.dart';
import 'package:admin_panel/screens/pm_surya_ghar_screen.dart';
import 'package:admin_panel/widgets/pm_customer_detail_dialog.dart';
import 'package:admin_panel/widgets/pm_customer_form_dialog.dart';
import 'package:admin_panel/models/app_module_permission.dart';
import 'package:admin_panel/models/user_profile.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Admin Panel — PM Surya Ghar Registration Manager Integration Tests', () {
    test('1. PM Surya Ghar module is registered in AppModuleRegistry and default permissions', () {
      expect(
        AppModuleRegistry.allModules.any((m) => m.key == 'pm_surya_ghar'),
        isTrue,
      );
      expect(UserRole.defaultPermissions('admin').containsKey('pm_surya_ghar'), isTrue);
      expect(UserRole.defaultPermissions('office_staff').containsKey('pm_surya_ghar'), isTrue);
      expect(UserRole.defaultPermissions('viewer')['pm_surya_ghar'], ['view']);
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'staff',
          moduleName: AppNotificationModules.pmSuryaGhar,
          permissions: {'pm_surya_ghar': ['view']},
        ),
        isTrue,
      );
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'staff',
          moduleName: AppNotificationModules.pmSuryaGhar,
          permissions: {'installation': ['view']},
        ),
        isFalse,
      );
    });

    testWidgets('2. Admin sees PM Surya Ghar menu in NavigationRail', (tester) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'admin-1',
              'full_name': 'Siya Admin',
              'email': 'admin@siyasolar.com',
              'role': 'admin',
              'is_active': true,
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('PM Surya Ghar', skipOffstage: false), findsWidgets);
    });

    testWidgets('3. Restricted Staff without pm_surya_ghar permission cannot see PM Surya Ghar menu',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 860));

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'staff-restricted',
              'full_name': 'Restricted Staff',
              'email': 'restricted@siyasolar.com',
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
      expect(find.text('PM Surya Ghar'), findsNothing);
    });

    testWidgets('4. PmCustomerFormDialog exposes inline Add Village button when branch has no villages',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PmCustomerFormDialog(
              branches: const [
                PmBranch(id: 'b-1', name: 'Betawad', discomName: 'MSEDCL'),
              ],
              villages: const [],
              staffList: const [],
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Select Documents'), findsOneWidget);
      final villageField = find.widgetWithText(TextFormField, 'Village Name *');
      expect(villageField, findsOneWidget);
      await tester.enterText(villageField, 'Nardana');
      await tester.pump();
      expect(find.text('Nardana'), findsOneWidget);
      expect(find.text('Add Village Now'), findsOneWidget);
      await tester.tap(find.text('Add Village Now'));
      await tester.pumpAndSettle();
      expect(find.text('Add Village (Betawad)'), findsOneWidget);
      expect(find.text('Add & Select'), findsOneWidget);
    });

    testWidgets('5. SIYA ONE unified branding, Sales Person role summary, On Hold & read-only workflow check',
        (tester) async {
      expect(UserRole.displayName('sales'), 'Sales Person');
      expect(UserRole.displayName('sales_person'), 'Sales Person');

      final onHoldLead = PmSuryaGharRegistration(
        id: 'reg-sp-admin-1',
        customerId: 'c-sp-admin-1',
        customerName: 'Suresh Jadhav',
        mobile: '9822334455',
        consumerNo: '1122334455',
        branchId: 'b-1',
        branchName: 'Betawad',
        villageId: 'v-1',
        villageName: 'Betawad',
        registrationStatus: PmRegistrationStatus.onHold,
        salesPersonId: 'sp-1',
        salesPersonName: 'Vikram Sales',
        sourceType: PmLeadSource.salesPerson,
      );

      final preserved = PmSuryaGharEngine.resolveWorkflowStatus(
        currentRegistrationStatus: PmRegistrationStatus.onHold,
        documentCompletionStatus: 'Complete',
        portalStatus: PmPortalAvailability.portalOpen,
        totalCurrentDocuments: 4,
      );
      expect(preserved, PmRegistrationStatus.onHold);

      final spRows = PmSuryaGharEngine.computeSalesPersonSummary([onHoldLead]);
      expect(spRows.length, 1);
      expect(spRows.first.salesPersonName, 'Vikram Sales');
      expect(spRows.first.totalLeads, 1);
      expect(spRows.first.onHold, 1);

      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminLoginScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('SIYA ONE'), findsOneWidget);
      expect(find.textContaining('Login ID'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PmCustomerDetailDialog(
              registration: onHoldLead,
              portalSettings: const PmPortalSettings(portalStatus: PmPortalAvailability.portalOpen),
              branches: const [PmBranch(id: 'b-1', name: 'Betawad', discomName: 'MSEDCL')],
              villages: const [],
              staffList: const [],
              isAdmin: false,
              canEdit: true,
              canManageOfficialStatus: false,
              isSalesPerson: true,
              onUpdated: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Workflow & Completion'));
      await tester.pumpAndSettle();
      expect(find.text('Save Workflow & Completion Details'), findsNothing);
      expect(find.text('Approve Lead'), findsNothing);
    });

    test('6. Official SIYA ONE branding is applied across Web Panel metadata, AppConfig and Exports', () {
      expect(AppConfig.appName, 'SIYA ONE');
      final webIndex = File('web/index.html').readAsStringSync();
      expect(webIndex.contains('<title>SIYA ONE</title>'), isTrue);
      expect(webIndex.contains('content="SIYA ONE Admin Web Panel"'), isTrue);
      final webManifest = File('web/manifest.json').readAsStringSync();
      expect(webManifest.contains('"name": "SIYA ONE"'), isTrue);
      expect(webManifest.contains('"short_name": "SIYA ONE"'), isTrue);
      final docPdf = File('lib/services/document_a4_pdf_service.dart').readAsStringSync();
      expect(docPdf.contains("author: 'SIYA ONE'"), isTrue);
      expect(docPdf.contains("creator: 'SIYA ONE'"), isTrue);
    });

    testWidgets('7. Sales Person Web Dashboard shows ONLY simple PM Surya Ghar Lead Management',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ownLead = PmSuryaGharRegistration(
        id: 'reg-web-sp-1',
        customerId: 'c-web-sp-1',
        customerName: 'Rohan Patil',
        mobile: '9822112233',
        consumerNo: '7711002233',
        branchId: 'b-1',
        branchName: 'Betawad',
        villageId: 'v-1',
        villageName: 'Betawad',
        paymentType: PmPaymentType.cash,
        registrationStatus: PmRegistrationStatus.documentsPending,
        salesPersonId: 'sp-1',
        salesPersonName: 'Vikram Sales',
        sourceType: PmLeadSource.salesPerson,
      );
      final otherLead = PmSuryaGharRegistration(
        id: 'reg-web-sp-2',
        customerId: 'c-web-sp-2',
        customerName: 'Hidden Lead',
        mobile: '9000000000',
        consumerNo: '5511002233',
        branchId: 'b-1',
        branchName: 'Betawad',
        villageId: 'v-1',
        villageName: 'Betawad',
        salesPersonId: 'sp-other',
        sourceType: PmLeadSource.salesPerson,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'sp-1',
              'full_name': 'Vikram Sales',
              'email': 'vikram@siyasolar.com',
              'role': 'sales',
              'is_active': true,
              'permissions': {
                'pm_surya_ghar': ['view', 'create', 'edit'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // NavigationRail and other modules are hidden completely for Sales Person
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(BottomNavigationBar), findsNothing);
      expect(find.text('Payments'), findsNothing);
      expect(find.text('Sub-Vendors'), findsNothing);
      expect(find.text('Invoices'), findsNothing);
      expect(find.text('Office Tasks'), findsNothing);

      // PmSuryaGharScreen shows simple Sales Person view with 4 summary cards, Add New Lead, and My Leads
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PmSuryaGharScreen(
              userRole: 'sales',
              userProfile: const {
                'id': 'sp-1',
                'full_name': 'Vikram Sales',
                'role': 'sales',
                'permissions': {
                  'pm_surya_ghar': ['view', 'create', 'edit'],
                },
              },
              initialRegistrationsForTesting: [ownLead, otherLead],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SIYA ONE • PM Surya Ghar Leads'), findsOneWidget);
      expect(find.text('Add New Lead'), findsOneWidget);
      expect(find.text('My Leads (1)'), findsOneWidget);
      expect(find.text('Total Leads'), findsOneWidget);
      expect(find.text('Not Registered'), findsWidgets);
      expect(find.text('Registration Pending'), findsWidgets);
      expect(find.text('Registered Successfully'), findsWidgets);
      expect(find.textContaining('Rohan Patil'), findsOneWidget);
      expect(find.textContaining('Hidden Lead'), findsNothing);
      expect(find.text('Village-wise'), findsNothing);
      expect(find.text('Masters & Portal'), findsNothing);
    });
  });
}
