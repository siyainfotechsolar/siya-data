import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:admin_panel/screens/admin_data_collector_hub_screen.dart';
import 'package:admin_panel/screens/data_collector_dashboard_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const branches = [PmBranch(id: 'b-1', name: 'Betawad')];
  const villages = [
    PmVillage(
      id: 'v-1',
      branchId: 'b-1',
      name: 'Betawad',
      expectedTotalSites: 10,
    ),
    PmVillage(
      id: 'v-2',
      branchId: 'b-1',
      name: 'Nardana',
      expectedTotalSites: null,
    ),
  ];

  final sampleRecords = [
    ConsumerRecord(
      id: 'c-1',
      consumerNo: '097030010799',
      name: 'Shankarrao Pawar',
      mobile: '9876543210',
      villageCity: 'Betawad',
      address: 'Main Road',
      siteLatitude: 21.123456,
      siteLongitude: 74.654321,
      dataCollectedAt: DateTime(2027, 1, 2, 10, 0),
      dataCollectorId: 'dc-1',
      dataCollectorName: 'Data Collector 01',
    ),
    ConsumerRecord(
      id: 'c-2',
      consumerNo: '096580018570',
      name: 'Vishwas Patil',
      mobile: '9123456789',
      villageCity: 'Nardana',
      dataCollectedAt: DateTime(2027, 1, 2, 11, 0),
      dataCollectorId: 'dc-1',
      dataCollectorName: 'Data Collector 01',
    ),
  ];

  final invMap = {
    'c-1': PmInverterRecord(
      id: 'inv-1',
      customerId: 'c-1',
      consumerNo: '097030010799',
      customerName: 'Shankarrao Pawar',
      villageName: 'Betawad',
      systemCapacity: '5 kW',
      manufacturerName: 'Polycab',
      serialNumber: 'PC-7788',
      normalizedSerialNo: 'PC-7788',
      photoStoragePath: 'pm_inverter/c-1/p.jpg',
      photoFileName: 'p.jpg',
      uploadedBy: 'dc-1',
      uploadedByName: 'Data Collector 01',
    ),
  };

  group('Admin Web Panel — Data Collector Hub & Village Pending Report', () {
    testWidgets('1. AdminDataCollectorHubScreen renders All Site Data, GPS + Inverter details & Not Available pending totals',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final bundle = AdminCollectorReportBundle(
        villages: villages,
        branches: branches,
        collectors: [
          UserProfile(
            id: 'dc-1',
            email: 'data01@staff.siyasolar.com',
            fullName: 'Data Collector 01',
            employeeId: 'data01',
            mobile: '9999999999',
            role: 'inverter_data',
            isActive: true,
          ),
        ],
        villageAccess: const [
          DataCollectorVillageAccess(id: 'a-1', userId: 'dc-1', villageId: 'v-1'),
        ],
        records: sampleRecords,
        inverterByCustomerId: invMap,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminDataCollectorHubScreen(
              initialBundleForTesting: bundle,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 1: All Site Data with GPS + Inverter + Direct Call + Copy Serial + Download Photo
      expect(find.text('SIYA ONE — Data Collector & Village Management'), findsOneWidget);
      expect(find.text('Shankarrao Pawar'), findsOneWidget);
      expect(find.text('Polycab (5 kW) • PC-7788'), findsOneWidget);
      expect(find.byTooltip('Copy Consumer No'), findsNWidgets(2));
      expect(find.byTooltip('Copy Serial No'), findsOneWidget);
      expect(find.byTooltip('Download Inverter Photo'), findsOneWidget);
      expect(find.text('Inverter Pending'), findsOneWidget);
      expect(find.byIcon(Icons.call), findsNWidgets(2));

      // Tab 2: Village-wise Pending Report shows 'Not Available' when total unknown
      await tester.tap(find.widgetWithText(Tab, 'Village-wise Pending (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Betawad'), findsWidgets);
      expect(find.text('Nardana'), findsOneWidget);
      expect(find.text('Not Available'), findsAtLeastNWidgets(3));
      expect(find.text('Set Total Sites'), findsNWidgets(2));
      expect(find.text('View Sites'), findsNWidgets(2));

      // Tapping Village View Sites opens Village Details modal with customer list
      await tester.ensureVisible(find.text('View Sites').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Sites').first);
      await tester.pumpAndSettle();
      expect(find.text('Betawad (Betawad) — 1 Sites'), findsOneWidget);
      expect(find.text('Shankarrao Pawar (097030010799)'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Tab 3: Data Collector Report row View Sites opens Collector Collection Details
      await tester.tap(find.widgetWithText(Tab, 'Data Collector Report (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Data Collector 01'), findsOneWidget);
      await tester.ensureVisible(find.text('View Sites').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Sites').first);
      await tester.pumpAndSettle();
      expect(find.text('Data Collector 01 — Collection Details'), findsOneWidget);
      expect(find.text('Vishwas Patil (096580018570)'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('2. DataCollectorWebDashboardScreen shows scoped assigned villages, combined dialog & separate statuses',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final ws = CollectorAssignedWorkspace(
        assignedVillages: const [
          PmVillage(
            id: 'v-1',
            branchId: 'b-1',
            name: 'Betawad',
            expectedTotalSites: 10,
          ),
        ],
        branches: branches,
        sites: [sampleRecords.first],
        inverterByCustomerId: invMap,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataCollectorWebDashboardScreen(
              userRole: 'inverter_data',
              initialWorkspaceForTesting: ws,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Collect New Site'), findsOneWidget);
      expect(find.text('Sites Pending: 9'), findsOneWidget);
      expect(find.textContaining('GPS: Completed'), findsOneWidget);
      expect(find.textContaining('Inverter: Completed (Polycab • PC-7788)'), findsOneWidget);

      await tester.tap(find.text('Collect New Site'));
      await tester.pumpAndSettle();

      expect(find.text('Collect Customer Site (GPS & Inverter)'), findsOneWidget);
      expect(find.text('Inverter Capacity (kW)'), findsOneWidget);
      expect(find.text('Inverter Serial Number'), findsOneWidget);
    });
  });
}
