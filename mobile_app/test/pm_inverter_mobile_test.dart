import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:mobile_app/screens/pm_inverter_upload_screen.dart';
import 'package:mobile_app/screens/pm_inverter_form_mobile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? copiedClipboardText;

  setUp(() {
    copiedClipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        copiedClipboardText = args?['text']?.toString();
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  final sampleItems = [
    const PmCompletedInstallationItem(
      customerId: 'c-pending-1',
      consumerNo: '097030010799',
      customerName: 'Shankarrao Pawar',
      mobile: '9876543210',
      villageName: 'Betawad',
      systemCapacity: '5 kW',
    ),
    PmCompletedInstallationItem(
      customerId: 'c-done-1',
      consumerNo: '096580018570',
      customerName: 'Vishwas Patil',
      mobile: '9123456789',
      villageName: 'Nardana',
      systemCapacity: '3 kW',
      inverterRecord: PmInverterRecord(
        id: 'inv-1',
        customerId: 'c-done-1',
        consumerNo: '096580018570',
        customerName: 'Vishwas Patil',
        villageName: 'Nardana',
        systemCapacity: '3 kW',
        manufacturerName: 'Polycab',
        serialNumber: 'PC-554433',
        normalizedSerialNo: 'PC-554433',
        photoStoragePath: 'pm_inverter/c-done-1/photo.jpg',
        photoFileName: 'photo.jpg',
        updatedAt: DateTime(2027, 1, 2, 10, 0),
      ),
    ),
  ];

  group('Mobile App — PM Surya Ghar Inverter Data Upload UI Tests', () {
    testWidgets('1. Dashboard renders KPI cards, Pending & Completed lists and Upload FAB for Staff',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterUploadScreen(
            userRole: 'office_staff',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Completed Installs'), findsOneWidget);
      expect(find.text('Inverter Updated'), findsOneWidget);
      expect(find.text('Inverter Pending'), findsOneWidget);
      expect(find.text('Pending (1)'), findsOneWidget);
      expect(find.text('Completed (1)'), findsOneWidget);
      expect(find.text('Shankarrao Pawar'), findsOneWidget);
      expect(find.text('Mobile: 9876543210'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Add GPS'), findsOneWidget);

      await tester.tap(find.text('Completed (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Vishwas Patil'), findsOneWidget);
      expect(find.text('Polycab • S/N: PC-554433'), findsOneWidget);
      expect(find.text('Copy S/N'), findsOneWidget);
      expect(find.text('Download Photo'), findsOneWidget);

      await tester.tap(find.text('Copy S/N'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copiedClipboardText, equals('PC-554433'));
      expect(find.text('Serial Number copied: PC-554433'), findsOneWidget);
    });

    testWidgets('2. Form exposes Manufacturer dropdown, Scan Barcode/QR, Camera & JPEG upload',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterFormMobileScreen(
            initialCustomer: sampleItems[0],
            pendingCustomers: [sampleItems[0]],
            isAdmin: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shankarrao Pawar'), findsOneWidget);
      expect(find.text('Mobile: 9876543210'), findsOneWidget);
      expect(find.text('Call Customer'), findsOneWidget);
      expect(find.text('Add GPS'), findsOneWidget);
      expect(find.text('Manufacturer Name *'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.text('Camera Photo'), findsOneWidget);
      expect(find.text('Upload JPEG'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Submit Inverter Data'), findsOneWidget);
    });

    testWidgets('3. Sub Vendor role shows My Customers title/KPI and Upload Inverter button',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterUploadScreen(
            userRole: 'sub_vendor',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Inverter Data Upload'), findsOneWidget);
      expect(find.text('My Customers'), findsOneWidget);
      expect(find.text('Upload Inverter'), findsNWidgets(2)); // card button + FAB
    });

    testWidgets('4. Dedicated Inverter Data Collector login shows isolated title, Sign Out & Upload controls',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterUploadScreen(
            userRole: 'inverter_data',
            isDedicatedLogin: true,
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SIYA ONE — Inverter Data'), findsOneWidget);
      expect(find.byIcon(Icons.logout_rounded), findsOneWidget);
      expect(find.text('Upload Inverter'), findsNWidgets(2));
    });

    testWidgets('5. Admin sees Edit & Delete while Staff sees Uploaded (Locked) on Completed; Data Collector requires GPS',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterUploadScreen(
            userRole: 'admin',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Completed (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterUploadScreen(
            userRole: 'office_staff',
            userProfile: const {
              'id': 'staff-1',
              'role': 'office_staff',
              'permissions': {'pm_inverter': ['view', 'create', 'edit']},
            },
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Completed (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Uploaded (Locked)'), findsOneWidget);
      expect(find.text('Add GPS'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterFormMobileScreen(
            initialCustomer: sampleItems[1],
            pendingCustomers: [sampleItems[0]],
            isAdmin: false,
            requireSiteGps: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Site GPS Location * (Compulsory)'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Inverter Data Uploaded & Locked'), findsOneWidget);
    });
  });
}
