import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:admin_panel/screens/dashboard_screen.dart';
import 'package:admin_panel/screens/notification_center_screen.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SIYA ONE Overall Notification System (Admin Web Panel)', () {
    testWidgets('1. AdminDashboardScreen displays Notification Bell and Notifications nav item', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(
            initialProfileForTesting: {
              'id': 'adm-1',
              'full_name': 'Main Admin',
              'role': 'admin',
              'email': 'admin@siyasolar.com',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Notification Centre'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
    });

    testWidgets('2. AdminNotificationCenterScreen supports Inbox filtering, Broadcast UI & Audit Trail', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? navigatedModule;
      final sample = [
        AppNotificationItem(
          id: 'web-n-1',
          recipientUserId: 'adm-1',
          recipientRole: 'admin',
          notificationType: AppNotificationTypes.materialDispatched,
          moduleName: AppNotificationModules.materialOutward,
          title: 'Material Outward MO-2026-10',
          message: '6 Solar Panels dispatched to Dhanshree Solar',
          pushPreview: 'Material Outward update (MO-2026-10).',
          referenceLabel: 'MO-2026-10',
          routeTarget: AppNotificationModules.materialOutward,
          senderName: 'Admin',
          deliveryStatus: 'sent',
          pushAttempts: 1,
          createdAt: DateTime(2026, 12, 12, 14, 0),
        ),
        AppNotificationItem(
          id: 'web-n-2',
          recipientUserId: 'adm-1',
          recipientRole: 'sub_vendor',
          recipientVendorId: 'v-1',
          notificationType: AppNotificationTypes.paymentPending,
          moduleName: AppNotificationModules.customerPayments,
          title: 'Pending Alert CN-777',
          message: 'Customer payment overdue',
          pushPreview: 'Customer Payments update (CN-777).',
          referenceLabel: 'CN-777',
          routeTarget: AppNotificationModules.customerPayments,
          senderName: 'System',
          isRead: true,
          deliveryStatus: 'failed',
          pushAttempts: 3,
          lastError: 'TIMEOUT',
          createdAt: DateTime(2026, 12, 12, 12, 0),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminNotificationCenterScreen(
              userRole: 'admin',
              preloadedNotifications: sample,
              preloadedUsers: const [
                {'id': 'u-1', 'full_name': 'Amit', 'email': 'amit@siyasolar.com', 'role': 'staff'},
              ],
              preloadedVendors: [
                SubVendor(
                  id: 'v-1',
                  vendorCode: 'SIYA-VND',
                  name: 'Dhanshree solar',
                  mobile: '8600952048',
                  email: 'v1@siyasolar.com',
                ),
              ],
              onNavigateToModule: (m) => navigatedModule = m,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Inbox & tap-to-open module navigation
      expect(find.text('Material Outward MO-2026-10'), findsOneWidget);
      await tester.tap(find.text('Material Outward MO-2026-10'));
      await tester.pumpAndSettle();
      expect(navigatedModule, AppNotificationModules.materialOutward);

      // Verify Broadcast tab & lock-screen preview
      await tester.tap(find.text('Send & Broadcast'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Privacy-Safe Lock-Screen Push Preview'), findsOneWidget);

      // Verify Audit Trail & Delivery Logs tab
      await tester.tap(find.text('Audit Trail & Delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Retry Failed'), findsOneWidget);
      expect(find.textContaining('Error: TIMEOUT'), findsOneWidget);
    });
  });
}
