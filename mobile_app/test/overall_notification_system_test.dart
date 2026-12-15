import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/screens/home_screen.dart';
import 'package:mobile_app/screens/notification_center_screen.dart';
import 'package:mobile_app/services/push_notification_service.dart';
import 'package:mobile_app/utils/notification_router.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SIYA ONE Overall Notification System (Mobile)', () {
    test('1. Privacy sanitizer prevents sensitive phone/currency data in lock-screen push previews', () {
      final preview = NotificationPrivacyHelper.buildSafePushPreview(
        moduleName: AppNotificationModules.customerPayments,
        notificationType: AppNotificationTypes.paymentReceived,
        referenceLabel: 'CN-2026-101',
      );
      expect(preview, contains('Customer Payments'));
      expect(preview, contains('CN-2026-101'));
      expect(preview, isNot(contains('₹')));

      final redacted = NotificationPrivacyHelper.sanitizeTextForLockScreen(
        'Paid ₹85,400.00 by mobile 9876543210 on Rs. 12000',
      );
      expect(redacted, isNot(contains('85,400')));
      expect(redacted, isNot(contains('9876543210')));
      expect(redacted, isNot(contains('12000')));
    });

    test('2. NotificationDeduplicator prevents duplicates between sub_vendor_notifications & app_notifications', () {
      final legacy = SubVendorNotification(
        id: 'svn-100',
        vendorId: 'vnd-1',
        category: 'MATERIAL_OUTWARD',
        title: 'Material Outward OUT-1',
        message: 'Dispatched',
        isRead: true,
        createdAt: DateTime(2026, 12, 12, 10, 0),
      );
      final central = AppNotificationItem(
        id: 'app-100',
        recipientRole: 'sub_vendor',
        recipientVendorId: 'vnd-1',
        notificationType: AppNotificationTypes.materialDispatched,
        moduleName: AppNotificationModules.materialOutward,
        title: 'Material Outward OUT-1',
        message: 'Dispatched',
        pushPreview: 'Material Outward update',
        routeTarget: AppNotificationModules.materialOutward,
        senderName: 'Admin',
        eventKey: 'svn_svn-100',
        isRead: false,
        metadata: const {'legacy_svn_id': 'svn-100'},
        createdAt: DateTime(2026, 12, 12, 10, 0),
      );

      final merged = NotificationDeduplicator.mergeAndSort(
        [central],
        [AppNotificationItem.fromSubVendorNotification(legacy)],
      );
      expect(merged.length, 1);
      expect(merged.first.id, 'app-100');
      expect(merged.first.isRead, isTrue);
    });

    test('3. Role-based permission checks isolate Admin, Staff & Sub-Vendor routes', () {
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'admin',
          moduleName: AppNotificationModules.ledger,
        ),
        isTrue,
      );
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'installation_staff',
          moduleName: AppNotificationModules.customerMaster,
        ),
        isTrue,
      );
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'installation_staff',
          moduleName: AppNotificationModules.subVendorPayments,
        ),
        isFalse,
      );
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'sub_vendor',
          moduleName: AppNotificationModules.marginReceipt,
        ),
        isTrue,
      );
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'sub_vendor',
          moduleName: AppNotificationModules.leads,
        ),
        isFalse,
      );
    });

    test('4. PushNotificationService queues & delivers cold-launch tap payload cleanly', () {
      Map<String, dynamic>? received;
      PushNotificationService.dispatchTapPayload({
        'notification_id': 'n-cold-1',
        'module_name': AppNotificationModules.materialOutward,
      });
      PushNotificationService.setOnNotificationTap((data) => received = data);
      expect(received, isNotNull);
      expect(received!['notification_id'], 'n-cold-1');
      expect(
        MobileNotificationRouter.subVendorTabIndexForModule(AppNotificationModules.materialOutward),
        2,
      );
      expect(
        MobileNotificationRouter.subVendorTabIndexForModule(AppNotificationModules.marginReceipt),
        4,
      );
      expect(
        MobileNotificationRouter.subVendorTabIndexForModule(AppNotificationModules.ledger),
        5,
      );
    });

    testWidgets('5. MobileHomeScreen displays Notification Bell action cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: {
              'id': 'u-staff-1',
              'full_name': 'Field Staff',
              'role': 'staff',
              'email': 'staff@siyasolar.com',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Notification Centre'), findsOneWidget);
    });

    testWidgets('6. MobileNotificationCenterScreen hides Admin tabs from Staff and shows Send + Audit for Admin', (tester) async {
      final sampleNotifs = [
        AppNotificationItem(
          id: 'n-1',
          recipientUserId: 'u-1',
          recipientRole: 'staff',
          notificationType: AppNotificationTypes.taskAssigned,
          moduleName: AppNotificationModules.tasks,
          title: 'Follow-up Site CN-505',
          message: 'Please collect documents for Ramesh Kulkarni.',
          pushPreview: 'New task update (CN-505).',
          referenceLabel: 'CN-505',
          routeTarget: AppNotificationModules.tasks,
          senderName: 'Admin',
          deliveryStatus: 'sent',
          pushAttempts: 1,
          createdAt: DateTime(2026, 12, 12, 11, 30),
        ),
        AppNotificationItem(
          id: 'n-2',
          recipientUserId: 'u-1',
          recipientRole: 'staff',
          notificationType: AppNotificationTypes.paymentReceived,
          moduleName: AppNotificationModules.customerPayments,
          title: 'Payment Received CN-909',
          message: 'Cash received Rs. 25,000',
          pushPreview: 'Customer Payments update (CN-909).',
          referenceLabel: 'CN-909',
          routeTarget: AppNotificationModules.customerPayments,
          senderName: 'Accounts',
          isRead: true,
          deliveryStatus: 'failed',
          pushAttempts: 2,
          lastError: 'UNREGISTERED',
          createdAt: DateTime(2026, 12, 12, 10, 0),
        ),
      ];

      // Staff view: Inbox only, no Send/Audit tabs
      await tester.pumpWidget(
        MaterialApp(
          home: MobileNotificationCenterScreen(
            userRole: 'staff',
            preloadedNotifications: sampleNotifs,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Follow-up Site CN-505'), findsOneWidget);
      expect(find.text('Send'), findsNothing);
      expect(find.text('Audit'), findsNothing);

      // Admin view: Inbox + Send + Audit tabs
      await tester.pumpWidget(
        MaterialApp(
          home: MobileNotificationCenterScreen(
            userRole: 'admin',
            preloadedNotifications: sampleNotifs,
            preloadedUsers: const [
              {'id': 'st-1', 'full_name': 'Suresh', 'email': 's@siya.com', 'role': 'staff'},
            ],
            preloadedVendors: [
              SubVendor(
                id: 'v-1',
                vendorCode: 'V01',
                name: 'Dhanshree Solar',
                mobile: '9999999999',
                email: 'v1@siya.com',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inbox'), findsOneWidget);
      expect(find.text('Send'), findsOneWidget);
      expect(find.text('Audit'), findsOneWidget);

      await tester.tap(find.text('Audit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Error: UNREGISTERED'), findsOneWidget);
    });
  });
}
