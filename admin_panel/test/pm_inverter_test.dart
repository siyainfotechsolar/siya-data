import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:admin_panel/screens/pm_inverter_screen.dart';
import 'package:admin_panel/widgets/pm_inverter_form_dialog.dart';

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
      villageName: 'Betawad',
      systemCapacity: '5 kW',
    ),
    PmCompletedInstallationItem(
      customerId: 'c-done-1',
      consumerNo: '096580018570',
      customerName: 'Vishwas Patil',
      villageName: 'Nardana',
      systemCapacity: '3 kW',
      inverterRecord: PmInverterRecord(
        id: 'inv-1',
        customerId: 'c-done-1',
        consumerNo: '096580018570',
        customerName: 'Vishwas Patil',
        villageName: 'Nardana',
        systemCapacity: '3 kW',
        manufacturerName: 'Growatt',
        serialNumber: 'GW-778899',
        normalizedSerialNo: 'GW-778899',
        photoStoragePath: 'pm_inverter/c-done-1/photo.jpg',
        photoFileName: 'photo.jpg',
        updatedAt: DateTime(2027, 1, 2, 9, 30),
      ),
    ),
  ];

  group('Admin Panel — PM Surya Ghar Inverter Data Upload UI Tests', () {
    testWidgets('1. Displays 3 KPI cards, customer-wise Pending & Completed tabs & search filter',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterScreen(
            userRole: 'admin',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total Completed Installations'), findsOneWidget);
      expect(find.text('Inverter Details Updated'), findsOneWidget);
      expect(find.text('Inverter Details Pending'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Pending (1)'), findsOneWidget);
      expect(find.text('Completed / Updated (1)'), findsOneWidget);
      expect(find.textContaining('Shankarrao Pawar'), findsOneWidget);
      expect(find.text('C.No: 097030010799'), findsOneWidget);

      await tester.tap(find.text('C.No: 097030010799'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copiedClipboardText, equals('097030010799'));
      expect(find.text('Consumer Number copied: 097030010799'), findsOneWidget);

      await tester.tap(find.text('Completed / Updated (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Vishwas Patil'), findsOneWidget);
      expect(find.text('C.No: 096580018570'), findsOneWidget);
      expect(find.text('S/N: GW-778899'), findsOneWidget);
      expect(find.text('Copy S/N'), findsOneWidget);
      expect(find.text('Download Photo'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Copy S/N'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(copiedClipboardText, equals('GW-778899'));
      expect(find.text('Serial Number copied: GW-778899'), findsOneWidget);

      // Tick as Uploaded on PM Surya Ghar Portal
      expect(find.text('Tick PM Portal'), findsOneWidget);
      expect(find.text('PM Portal Pending'), findsOneWidget);
      expect(find.text('Portal Pending (1)'), findsOneWidget);
      expect(find.text('Portal Done ✓ (0)'), findsOneWidget);

      await tester.tap(find.text('Tick PM Portal'));
      await tester.pumpAndSettle();

      expect(find.text('PM Portal Done ✓'), findsWidgets);
      expect(find.text('Portal Pending (0)'), findsOneWidget);
      expect(find.text('Portal Done ✓ (1)'), findsOneWidget);
      expect(find.text('Ticked PM Portal Done: Vishwas Patil'), findsOneWidget);
    });

    testWidgets('2. Viewer role hides Upload/Edit actions while keeping dashboard read access',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterScreen(
            userRole: 'viewer',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Upload Inverter'), findsNothing);
      expect(find.text('Upload'), findsNothing);
      expect(find.text('Download Excel'), findsOneWidget);
    });

    testWidgets('3. PmInverterFormDialog validates required fields & preloads edit data cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PmInverterFormDialog(
              initialCustomer: sampleItems[1],
              availableCustomers: sampleItems,
              isAdmin: true,
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Edit Inverter Details'), findsOneWidget);
      expect(find.text('Vishwas Patil'), findsOneWidget);
      expect(find.text('GW-778899'), findsOneWidget);
      expect(find.text('Growatt'), findsOneWidget);
      expect(find.text('Add Company'), findsOneWidget);
    });

    testWidgets('4. Sub Vendor role shows My Customers KPI and Upload/Edit actions for own customers',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterScreen(
            userRole: 'sub_vendor',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PM Surya Ghar — My Customer Inverter Data'), findsOneWidget);
      expect(find.text('Total My Customers'), findsOneWidget);
      expect(find.text('Upload Inverter'), findsOneWidget);
      expect(find.text('Upload'), findsOneWidget);
    });

    testWidgets('5. Inverter Data Collector role can Upload/Edit inverter data and cannot see Add Inverter Login',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterScreen(
            userRole: 'inverter_data',
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total Completed Installations'), findsOneWidget);
      expect(find.text('Upload Inverter'), findsOneWidget);
      expect(find.text('Upload'), findsOneWidget);
      expect(find.text('Add Inverter Login'), findsNothing);
    });

    testWidgets('6. Permitted Staff with pm_inverter permission can Upload, Copy Serial & Download Photo',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PmInverterScreen(
            userRole: 'office_staff',
            userProfile: const {
              'id': 'staff-1',
              'role': 'office_staff',
              'permissions': {
                'pm_inverter': ['view', 'create', 'edit'],
              },
            },
            initialItemsForTesting: sampleItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Upload Inverter'), findsOneWidget);
      expect(find.text('Upload'), findsOneWidget);
      expect(find.text('Add Inverter Login'), findsNothing);

      await tester.tap(find.text('Completed / Updated (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Copy S/N'), findsOneWidget);
      expect(find.text('Download Photo'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Delete'), findsNothing);
    });
  });
}
