import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:admin_panel/screens/dashboard_screen.dart';
import 'package:admin_panel/screens/audit_screen.dart';
import 'package:admin_panel/screens/leads_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Admin Web Panel — App-Wide Menu Navigation & Role Isolation Tests', () {
    testWidgets('1. Admin sees all authorized menus and Pending Tasks shortcut opens Office Tasks (NOT Invoices)',
        (tester) async {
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
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Admin-only & key menus exist in NavigationRail
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.text('Sub-Vendors', skipOffstage: false), findsWidgets);
      expect(find.text('Central Task Manager', skipOffstage: false), findsWidgets);
      expect(find.text('App Update Management', skipOffstage: false), findsWidgets);
      expect(find.text('Settings', skipOffstage: false), findsWidgets);
      expect(find.text('Users & Permissions', skipOffstage: false), findsWidgets);

      // Tap Pending Tasks Hero Card -> must open OfficeTasksScreen, NOT InvoicesScreen
      final pendingTasksHero = find.text('Pending Tasks').first;
      await tester.ensureVisible(pendingTasksHero);
      await tester.tap(pendingTasksHero);
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(AdminDashboardScreen), findsOneWidget);
      // Selected page title or Office Tasks header must not be Invoices
      expect(find.text('Tax Invoices & Billing'), findsNothing);

      // Navigate back cleanly to Dashboard
      await tester.tap(find.text('Dashboard').first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('ACTION SUMMARY'), findsOneWidget);
    });

    testWidgets('2. Office Staff custom permissions hide Payments, Admin Settings & App Update Management',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 860));

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'staff-sales-1',
              'full_name': 'Office Staff Rep',
              'email': 'staff@siyasolar.com',
              'role': 'staff',
              'is_active': true,
              'permissions': {
                'customer': ['view'],
                'leads': ['view', 'create'],
                'followup': ['view'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Unauthorized menus & Admin-only sections MUST be hidden
      expect(find.text('App Update Management'), findsNothing);
      expect(find.text('Users & Permissions'), findsNothing);
      expect(find.text('Settings'), findsNothing);
      expect(find.text('Recycle Bin'), findsNothing);
      expect(find.text('Pending Pay'), findsNothing);

      // Open Mobile "More" menu to verify authorized items only
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      expect(find.text('Leads'), findsOneWidget);
      expect(find.text('Central Task Manager'), findsOneWidget);
      expect(find.text('Payments'), findsNothing);
      expect(find.text('App Update Management'), findsNothing);
      expect(find.text('Settings'), findsNothing);

      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('3. AuditScreen & LeadsScreen render safely with empty/loading/retry support',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AuditScreen())),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Security Audit Trail'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: LeadsScreen())),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Lead Management'), findsOneWidget);

      await tester.binding.setSurfaceSize(null);
    });

    testWidgets('4. Inverter Data Collector role sees ONLY Inverter Data module and zero other menus',
        (tester) async {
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
              'id': 'inv-user-1',
              'full_name': 'Data Collector',
              'email': 'data01@staff.siyasolar.com',
              'role': 'inverter_data',
              'is_active': true,
              'permissions': {
                'pm_inverter': ['view', 'create', 'edit'],
                'site_gps': ['view', 'create', 'edit'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('PM Surya Ghar — My Customer Inverter Data'), findsNothing);
      expect(find.text('SIYA ONE — Data Collector Dashboard'), findsOneWidget);
      expect(find.textContaining('Site Collection & GPS'), findsWidgets);
      expect(find.textContaining('Inverter Data'), findsWidgets);
      expect(find.text('Dashboard'), findsNothing);
      expect(find.text('Customers'), findsNothing);
      expect(find.text('Payments'), findsNothing);
      expect(find.text('Sub-Vendors'), findsNothing);
      expect(find.text('PM Surya Ghar'), findsNothing);
      expect(find.text('Users & Permissions'), findsNothing);
    });

    testWidgets('5. Data Collector with revoked site_gps permission hides Site GPS and shows Inverter Data only',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'inv-user-2',
              'full_name': 'Inverter Only Collector',
              'email': 'invonly@staff.siyasolar.com',
              'role': 'inverter_data',
              'is_active': true,
              'permissions': {
                'pm_inverter': ['view', 'create', 'edit'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('SIYA ONE — Data Collector Dashboard'), findsOneWidget);
      expect(find.textContaining('Site Collection & GPS ('), findsNothing);
      expect(find.textContaining('Inverter Data ('), findsOneWidget);
    });

    testWidgets('6. Office Staff granted pm_inverter & site_gps permissions sees Data Collector & Inverter menus',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'staff-perm-1',
              'full_name': 'Permitted Staff',
              'email': 'staff1@siyasolar.com',
              'role': 'office_staff',
              'is_active': true,
              'permissions': {
                'pm_inverter': ['view', 'create', 'edit'],
                'site_gps': ['view'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Inverter Data'), findsOneWidget);
      expect(find.text('Data Collector & Villages'), findsOneWidget);
      expect(find.text('Users & Permissions'), findsNothing);
    });
  });
}
