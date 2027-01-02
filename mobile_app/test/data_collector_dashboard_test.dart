import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:mobile_app/screens/admin_sales_login_screen.dart';
import 'package:mobile_app/screens/data_collector_dashboard_screen.dart';
import 'package:mobile_app/screens/data_collector_site_form_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleGpsRecords = [
    ConsumerRecord(
      id: 'c-1',
      consumerNo: '097030010799',
      name: 'Shankarrao Pawar',
      mobile: '9876543210',
      villageCity: 'Betawad',
      address: 'Main Road, Betawad',
      systemCapacity: '5 kW',
    ),
    ConsumerRecord(
      id: 'c-2',
      consumerNo: '096580018570',
      name: 'Vishwas Patil',
      mobile: '9123456789',
      villageCity: 'Nardana',
      address: 'Station Road',
      systemCapacity: '3 kW',
      siteLatitude: 21.123456,
      siteLongitude: 74.654321,
      siteGpsAccuracyMeters: 12.0,
      siteGpsSource: 'gps',
    ),
  ];

  final sampleInverterItems = [
    const PmCompletedInstallationItem(
      customerId: 'c-1',
      consumerNo: '097030010799',
      customerName: 'Shankarrao Pawar',
      villageName: 'Betawad',
      systemCapacity: '5 kW',
    ),
    PmCompletedInstallationItem(
      customerId: 'c-2',
      consumerNo: '096580018570',
      customerName: 'Vishwas Patil',
      villageName: 'Nardana',
      systemCapacity: '3 kW',
      inverterRecord: PmInverterRecord(
        id: 'inv-1',
        customerId: 'c-2',
        consumerNo: '096580018570',
        customerName: 'Vishwas Patil',
        villageName: 'Nardana',
        systemCapacity: '3 kW',
        manufacturerName: 'Polycab',
        serialNumber: 'PC-554433',
        normalizedSerialNo: 'PC-554433',
        photoStoragePath: 'pm_inverter/c-2/photo.jpg',
        photoFileName: 'photo.jpg',
        updatedAt: DateTime(2027, 1, 2, 10, 0),
      ),
    ),
  ];

  group('Mobile App — Data Collector Dashboard & Admin Permission Manager', () {
    testWidgets('1. DataCollectorDashboardScreen renders Site GPS & Inverter Data modules and switches views',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DataCollectorDashboardScreen(
            userRole: 'inverter_data',
            userProfile: const {
              'id': 'dc-1',
              'role': 'inverter_data',
              'permissions': {
                'site_gps': ['view', 'create', 'edit'],
                'pm_inverter': ['view', 'create', 'edit'],
              },
            },
            initialGpsRecordsForTesting: sampleGpsRecords,
            initialInverterItemsForTesting: sampleInverterItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SIYA ONE'), findsOneWidget);
      expect(find.text('Data Collector Dashboard'), findsOneWidget);
      expect(find.text('Site GPS'), findsOneWidget);
      expect(find.text('Inverter Data'), findsOneWidget);
      expect(find.text('1/2'), findsNWidgets(2));
      expect(find.text('Capture GPS'), findsOneWidget);
      expect(find.text('Manage GPS'), findsOneWidget);
      expect(find.text('Call'), findsNWidgets(2));
      expect(find.text('GPS Pending'), findsWidgets);
      expect(find.text('GPS Completed'), findsOneWidget);
      expect(find.text('Inverter Pending'), findsOneWidget);
      expect(find.text('Inverter Completed'), findsOneWidget);

      await tester.tap(find.text('Inverter Data'));
      await tester.pumpAndSettle();

      expect(find.text('Upload Inverter'), findsOneWidget);
      expect(find.text('Add GPS'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Shankarrao Pawar'), findsOneWidget);
    });

    testWidgets('2. DataCollectorDashboardScreen hides revoked module & switches read-only mode cleanly',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DataCollectorDashboardScreen(
            userRole: 'inverter_data',
            userProfile: const {
              'id': 'dc-2',
              'role': 'inverter_data',
              'permissions': {
                'site_gps': ['view'],
              },
            },
            initialGpsRecordsForTesting: sampleGpsRecords,
            initialInverterItemsForTesting: sampleInverterItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Site GPS'), findsOneWidget);
      expect(find.text('Inverter Data'), findsNothing);
      expect(find.text('View GPS'), findsNWidgets(2));
      expect(find.text('Capture GPS'), findsNothing);
    });

    testWidgets('3. DataCollectorDashboardScreen blocks cleanly when zero permissions granted',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DataCollectorDashboardScreen(
            userRole: 'inverter_data',
            userProfile: const {
              'id': 'dc-3',
              'role': 'inverter_data',
              'permissions': <String, dynamic>{},
            },
            initialGpsRecordsForTesting: sampleGpsRecords,
            initialInverterItemsForTesting: sampleInverterItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Data Collection Permissions Assigned'), findsOneWidget);
    });

    testWidgets('4. AdminSalesLoginScreen Data Collector view shows permission chips, Permissions button & Create dialog',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AdminSalesLoginScreen(
            roleOverrideForTest: 'admin',
            initialRoleFilter: 'inverter_data',
            initialUsersForTesting: [
              {
                'id': '284ac07e-ca31-4bb7-9803-4937f253e655',
                'full_name': 'Data Collector',
                'employee_id': 'data01',
                'mobile': '7972143798',
                'role': 'inverter_data',
                'is_active': true,
                'permissions': {
                  'site_gps': ['view', 'create', 'edit'],
                  'pm_inverter': ['view'],
                },
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Data Collector'), findsWidgets);
      expect(find.text('Site GPS Location: View & Edit'), findsOneWidget);
      expect(find.text('Inverter Data: View Only'), findsOneWidget);
      expect(find.text('Permissions'), findsOneWidget);
      expect(find.text('Add Data Collector'), findsOneWidget);

      await tester.tap(find.text('Add Data Collector'));
      await tester.pumpAndSettle();

      expect(find.text('Add Data Collector Login'), findsOneWidget);
      expect(find.text('Data Collector Module Permissions'), findsOneWidget);
    });

    testWidgets('5. Combined DataCollectorSiteFormScreen renders Customer, GPS, Inverter & Direct Call together',
        (tester) async {
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: DataCollectorSiteFormScreen(
            villages: const [
              PmVillage(
                id: 'v-1',
                branchId: 'b-1',
                name: 'Betawad',
                expectedTotalSites: 12,
              ),
            ],
            knownRecords: sampleGpsRecords,
            existingCustomer: sampleGpsRecords.first,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1. Customer Details (Locked — Read Only)'), findsOneWidget);
      expect(find.text('Existing customer details cannot be modified. Collect GPS and Inverter data below.'), findsOneWidget);
      expect(find.text('GPS Pending'), findsOneWidget);
      expect(find.text('Inverter Pending'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Capture GPS Location'), findsOneWidget);
      expect(find.text('Inverter Capacity (kW)'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.text('Camera Photo'), findsOneWidget);
      expect(find.text('Upload JPEG'), findsOneWidget);
      expect(find.text('Save Customer Site Data'), findsOneWidget);

      // Verify existing customer TextFields are read-only / disabled
      final nameField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Customer Name *'),
      );
      expect(nameField.enabled, isFalse);
    });

    testWidgets('6. New Customer in DataCollectorSiteFormScreen keeps Customer Details editable',
        (tester) async {
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: DataCollectorSiteFormScreen(
            villages: const [
              PmVillage(
                id: 'v-1',
                branchId: 'b-1',
                name: 'Betawad',
                expectedTotalSites: 12,
              ),
            ],
            knownRecords: sampleGpsRecords,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1. Customer Details'), findsOneWidget);
      final nameField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Customer Name *'),
      );
      expect(nameField.enabled, isTrue);
    });

    testWidgets('7. Tapping an assigned village card scopes Site GPS, Sites Pending & Inverter Data counts and lists',
        (tester) async {
      final invBetawad = PmInverterRecord(
        id: 'inv-b1',
        customerId: 'c-b2',
        consumerNo: '097030010800',
        customerName: 'AALIEM BABUMIYA PATEL',
        villageName: 'Jatode',
        systemCapacity: '4 kW',
        manufacturerName: 'Polycab',
        serialNumber: '2610-033709659P',
        normalizedSerialNo: '2610-033709659P',
        photoStoragePath: 'pm_inverter/c-b2/photo.jpg',
        photoFileName: 'photo.jpg',
        updatedAt: DateTime(2027, 1, 2, 11, 0),
      );

      final jatodeRecs = [
        ConsumerRecord(
          id: 'c-j1',
          consumerNo: '096570000826',
          name: 'JAKIR BHIKAN PATEL',
          mobile: '9970520052',
          villageCity: 'Jatode',
          systemCapacity: '3 kW',
        ),
        ConsumerRecord(
          id: 'c-b2',
          consumerNo: '096570003663',
          name: 'AALIEM BABUMIYA PATEL',
          mobile: '8698551504',
          villageCity: 'Jatode',
          systemCapacity: '4 kW',
        ),
        ConsumerRecord(
          id: 'c-n1',
          consumerNo: '096580018570',
          name: 'Vishwas Patil',
          mobile: '9123456789',
          villageCity: 'Nardana',
          systemCapacity: '3 kW',
        ),
      ];

      final jatodeInvItems = [
        const PmCompletedInstallationItem(
          customerId: 'c-j1',
          consumerNo: '096570000826',
          customerName: 'JAKIR BHIKAN PATEL',
          villageName: 'Jatode',
          systemCapacity: '3 kW',
        ),
        PmCompletedInstallationItem(
          customerId: 'c-b2',
          consumerNo: '096570003663',
          customerName: 'AALIEM BABUMIYA PATEL',
          villageName: 'Jatode',
          systemCapacity: '4 kW',
          inverterRecord: invBetawad,
        ),
        const PmCompletedInstallationItem(
          customerId: 'c-n1',
          consumerNo: '096580018570',
          customerName: 'Vishwas Patil',
          villageName: 'Nardana',
          systemCapacity: '3 kW',
        ),
      ];

      final ws = CollectorAssignedWorkspace(
        assignedVillages: const [
          PmVillage(id: 'v-j', branchId: 'b-1', name: 'Jatode', expectedTotalSites: 2),
          PmVillage(id: 'v-n', branchId: 'b-1', name: 'Nardana', expectedTotalSites: 1),
        ],
        branches: const [PmBranch(id: 'b-1', name: 'Shirpur', code: 'SHP')],
        sites: jatodeRecs,
        inverterByCustomerId: {'c-b2': invBetawad},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: DataCollectorDashboardScreen(
            userRole: 'inverter_data',
            userProfile: const {
              'id': 'dc-1',
              'role': 'inverter_data',
              'permissions': {
                'site_gps': ['view', 'create', 'edit'],
                'pm_inverter': ['view', 'create', 'edit'],
              },
            },
            initialWorkspaceForTesting: ws,
            initialInverterItemsForTesting: jatodeInvItems,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Unscoped initially: 3 total
      expect(find.text('All Sites (3)'), findsOneWidget);
      expect(find.text('Sites Pending (2)'), findsOneWidget);

      // Tap Jatode village card
      await tester.tap(find.text('Jatode'));
      await tester.pumpAndSettle();

      // Counts & chips now scope strictly to Jatode (2 total, 1 collected, 1 pending)
      expect(find.text('All Sites (2)'), findsOneWidget);
      expect(find.text('Sites Pending (1)'), findsOneWidget);
      expect(find.text('GPS Pending (2)'), findsOneWidget);
      expect(find.text('1 pending'), findsOneWidget); // Inverter Data module scoped to Jatode!

      // Tapping Sites Pending (1) isolates JAKIR BHIKAN PATEL immediately
      await tester.tap(find.text('Sites Pending (1)'));
      await tester.pumpAndSettle();
      expect(find.text('JAKIR BHIKAN PATEL'), findsOneWidget);
      expect(find.text('AALIEM BABUMIYA PATEL'), findsNothing);
      expect(find.text('Vishwas Patil'), findsNothing);

      // Switching to Inverter Data preserves Jatode scope cleanly
      await tester.tap(find.text('Inverter Data'));
      await tester.pumpAndSettle();
      expect(find.text('Pending (1)'), findsOneWidget);
      expect(find.text('Completed (1)'), findsOneWidget);
      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('JAKIR BHIKAN PATEL'), findsOneWidget);
      expect(find.text('Vishwas Patil'), findsNothing);

      // Opening Inverter Data form keeps GPS optional
      await tester.ensureVisible(find.text('Upload Inverter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload Inverter'));
      await tester.pumpAndSettle();
      expect(find.text('Site GPS Location (Optional)'), findsOneWidget);
    });
  });
}
