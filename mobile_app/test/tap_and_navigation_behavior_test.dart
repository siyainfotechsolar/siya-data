import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';

import 'package:mobile_app/screens/action_center_screen.dart';
import 'package:mobile_app/screens/home_screen.dart';
import 'package:mobile_app/screens/my_tasks_screen.dart';
import 'package:mobile_app/screens/payment_dashboard_screen.dart';
import 'package:mobile_app/screens/profile_screen.dart';
import 'package:mobile_app/screens/search_records_screen.dart';
import 'package:mobile_app/screens/sub_vendor_dashboard_screen.dart';
import 'package:mobile_app/screens/sync_center_screen.dart';
import 'package:mobile_app/utils/tap_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SafeNav.resetForTesting();
  });

  group('SIYA ONE Android Tap & Screen Behaviour Tests', () {
    test('1. TapGuard deduplicates rapid double-taps and concurrent async actions', () async {
      expect(TapGuard.canProceed('btn_save'), isTrue);
      // Immediate second tap within cooldown must be blocked
      expect(TapGuard.canProceed('btn_save'), isFalse);

      int executions = 0;
      final future1 = TapGuard.runGuarded('async_submit', () async {
        executions++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return 'ok';
      });
      final future2 = TapGuard.runGuarded('async_submit', () async {
        executions++;
        return 'dup';
      });

      final results = await Future.wait([future1, future2]);
      expect(executions, 1);
      expect(results[0], 'ok');
      expect(results[1], isNull);
    });

    testWidgets('2. SafeNav prevents duplicate stacked routes on double-tap and dismisses keyboard',
        (tester) async {
      final controller = TextEditingController();
      final fieldFocus = FocusNode();
      addTearDown(() {
        controller.dispose();
        fieldFocus.dispose();
      });
      int pushedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [KeyboardDismissNavigatorObserver()],
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  TextField(controller: controller, focusNode: fieldFocus),
                  ElevatedButton(
                    onPressed: () {
                      final res = SafeNav.push(
                        ctx,
                        MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(body: Text('Destination Screen')),
                        ),
                      );
                      res.then((_) {});
                      pushedCount++;
                    },
                    child: const Text('Open Screen'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Focus keyboard first
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(fieldFocus.hasFocus, isTrue);

      // Simulate double-tap invoking push before frame settles -> only ONE route stacked
      final btn = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      btn.onPressed!();
      btn.onPressed!();
      await tester.pumpAndSettle();

      expect(pushedCount, 2);
      expect(find.text('Destination Screen'), findsOneWidget);
      expect(fieldFocus.hasFocus, isFalse);

      // Popping back must return straight to root (not a duplicate Destination Screen)
      Navigator.of(tester.element(find.text('Destination Screen'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Open Screen'), findsOneWidget);
      expect(find.text('Destination Screen'), findsNothing);
    });

    testWidgets('3. MobileHomeScreen returns to Home tab on Back and throttles rapid module taps',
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
              'id': 'admin-tap-1',
              'full_name': 'Raj Admin',
              'email': 'raj@siyasolar.com',
              'role': 'admin',
              'is_active': true,
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Switch to Profile bottom tab
      await tester.tap(find.text('Profile'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('My Profile'), findsOneWidget);

      // Simulate Android system Back from non-Home tab -> returns to Home tab
      final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Siya Solar'), findsOneWidget);

      // Rapid double-tap on Document Tasks module -> pushes only once
      await tester.tap(find.text('Document Tasks'));
      await tester.tap(find.text('Document Tasks'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('All Tasks'), findsOneWidget);

      // One Back press returns cleanly to HomeScreen
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Siya Solar'), findsOneWidget);
    });

    testWidgets('4. SubVendorMobileDashboardScreen handles Back-to-Dashboard tab, query validation & logout confirm',
        (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final vendor = SubVendor(
        id: 'vnd-tap-1',
        vendorCode: 'SIYA-VND-777',
        name: 'Tap Test Vendor',
        mobile: '9876543210',
        email: 'tap@vendor.com',
        address: 'Pune',
        status: 'Active',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: vendor,
            preloadedAssignments: [
              VendorSiteAssignment(
                id: 'site-1',
                vendorId: 'vnd-tap-1',
                customerId: 'cust-1',
                customerName: 'Asha Kale',
                consumerNo: 'CN-771',
                siteCapacityKw: 3.0,
                assignedDate: DateTime(2026, 11, 20),
                status: 'Active',
              ),
            ],
            preloadedOutwards: const [],
            preloadedLedgerEntries: const [],
            preloadedCustomerPayments: const [],
            preloadedNotifications: const [],
            preloadedQueries: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to My Profile tab (tab 8)
      final profileTab = find.descendant(of: find.byType(TabBar), matching: find.text('My Profile'));
      await tester.ensureVisible(profileTab);
      await tester.tap(profileTab);
      await tester.pumpAndSettle();

      // Verify Logout requires confirmation dialog (no accidental single-tap logout)
      final logoutBtn = find.text('Logout');
      await tester.ensureVisible(logoutBtn);
      await tester.tap(logoutBtn);
      await tester.pumpAndSettle();
      expect(find.text('Are you sure you want to sign out of Sub Vendor Portal?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Open Raise Query / Contact Admin and validate inline empty submission check keeps dialog open
      final contactBtn = find.text('Contact Admin');
      await tester.ensureVisible(contactBtn);
      await tester.tap(contactBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pump();
      expect(find.text('Subject and description are required.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // System Back from tab 8 returns to Dashboard tab (tab 0) cleanly
      final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('Assigned Sites'), findsWidgets);
    });

    testWidgets('5. All secondary screens show understandable Error + Retry state instead of infinite loader/blank',
        (tester) async {
      // PaymentDashboardScreen (uninitialized sqflite fails gracefully -> Retry UI)
      await tester.pumpWidget(const MaterialApp(home: PaymentDashboardScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Could not load payments'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // MyTasksScreen (uninitialized Supabase fails gracefully -> Retry UI)
      await tester.pumpWidget(const MaterialApp(home: MyTasksScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Could not load tasks'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // ActionCenterScreen (uninitialized sqflite fails gracefully -> Retry UI)
      await tester.pumpWidget(const MaterialApp(home: ActionCenterScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Could not load queue'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // SyncCenterScreen (uninitialized sqflite fails gracefully -> Retry UI)
      await tester.pumpWidget(const MaterialApp(home: SyncCenterScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Could not load sync queue'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // StaffProfileScreen (uninitialized Supabase fails gracefully -> renders profile or retry without hanging)
      await tester.pumpWidget(const MaterialApp(home: StaffProfileScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // SearchRecordsScreen (initial filter error shows Retry UI cleanly)
      await tester.pumpWidget(const MaterialApp(
        home: SearchRecordsScreen(initialFilter: 'Pending Payment'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Search failed'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });
}
