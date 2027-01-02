import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  final validJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
  final invalidPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);

  group('PM Surya Ghar Inverter Data Upload — Engine, Validation & Export Tests', () {
    test('1. Serial normalization & Barcode/QR extraction handle structured & plain scans', () {
      expect(PmInverterEngine.normalizeSerial(' gw 1234-ab '), equals('GW1234-AB'));
      expect(PmInverterEngine.extractSerialFromScan('GW987654321'), equals('GW987654321'));
      expect(
        PmInverterEngine.extractSerialFromScan('MODEL:MIC3300\nS/N: GW-554433\nKW:3.3'),
        equals('GW-554433'),
      );
      expect(
        PmInverterEngine.extractSerialFromScan('https://portal.example.com/inv?sn=SOLIS998877'),
        equals('SOLIS998877'),
      );
    });

    test('2. Mandatory validation requires Customer, Manufacturer, Serial & JPEG Photo', () {
      expect(
        PmInverterEngine.validateSubmission(
          customerId: '',
          manufacturerName: 'Growatt',
          serialNumber: 'GW123456',
          newPhotoBytes: validJpeg,
          newPhotoFileName: 'inv.jpg',
        ),
        isNotNull,
      );

      expect(
        PmInverterEngine.validateSubmission(
          customerId: 'cust-1',
          manufacturerName: '',
          serialNumber: 'GW123456',
          newPhotoBytes: validJpeg,
          newPhotoFileName: 'inv.jpg',
        ),
        isNotNull,
      );

      expect(
        PmInverterEngine.validateSubmission(
          customerId: 'cust-1',
          manufacturerName: 'Growatt',
          serialNumber: 'GW',
          newPhotoBytes: validJpeg,
          newPhotoFileName: 'inv.jpg',
        ),
        isNotNull,
      );

      // Missing photo blocked on new upload
      expect(
        PmInverterEngine.validateSubmission(
          customerId: 'cust-1',
          manufacturerName: 'Growatt',
          serialNumber: 'GW123456',
        ),
        isNotNull,
      );

      // Non-JPEG rejected cleanly
      expect(
        PmInverterEngine.validateSubmission(
          customerId: 'cust-1',
          manufacturerName: 'Growatt',
          serialNumber: 'GW123456',
          newPhotoBytes: invalidPng,
          newPhotoFileName: 'inv.png',
        ),
        contains('JPEG'),
      );

      // Valid new JPEG upload succeeds
      expect(
        PmInverterEngine.validateSubmission(
          customerId: 'cust-1',
          manufacturerName: 'Growatt',
          serialNumber: 'GW123456',
          newPhotoBytes: validJpeg,
          newPhotoFileName: 'inv.jpg',
        ),
        isNull,
      );

      // Edit keeping existing photo & same serial succeeds
      expect(
        PmInverterEngine.validateSubmission(
          customerId: 'cust-1',
          manufacturerName: 'Growatt',
          serialNumber: 'GW123456',
          existingPhotoStoragePath: 'pm_inverter/cust-1/photo.jpg',
        ),
        isNull,
      );
    });

    test('3. Duplicate serial result reveals customer details ONLY to Admin, not Office Staff', () {
      final rawRpcAdmin = {
        'exists': true,
        'is_admin': true,
        'existing_customer_id': 'c-existing',
        'existing_customer_name': 'Ramesh Patil',
        'existing_consumer_no': '096580018570',
        'existing_village': 'Nardana',
        'existing_manufacturer': 'Polycab',
        'existing_serial_number': 'PC-990011',
      };
      final adminRes = PmInverterSerialCheckResult.fromRpc(rawRpcAdmin, isAdminFallback: true);
      final adminMsg = adminRes.buildDuplicateMessage(isAdmin: true);
      expect(adminMsg, contains('Ramesh Patil'));
      expect(adminMsg, contains('096580018570'));
      expect(adminMsg, contains('Nardana'));
      expect(adminMsg, contains('Polycab'));

      // Non-admin RPC payload strips customer details
      final rawRpcStaff = {'exists': true, 'is_admin': false};
      final staffRes = PmInverterSerialCheckResult.fromRpc(rawRpcStaff, isAdminFallback: false);
      expect(staffRes.existingCustomerName, isNull);
      final staffMsg = staffRes.buildDuplicateMessage(isAdmin: false);
      expect(staffMsg, contains('Duplicate Inverter Serial Number'));
      expect(staffMsg, isNot(contains('Ramesh Patil')));
      expect(staffMsg, isNot(contains('096580018570')));
    });

    test('4. Dashboard summary KPIs & Excel export contain all required columns & counts', () {
      final inv1 = PmInverterRecord(
        id: 'inv-1',
        customerId: 'cust-1',
        consumerNo: '096580018570',
        customerName: 'Vishwas Patil',
        villageName: 'Nardana',
        systemCapacity: '3 kW',
        manufacturerName: 'Growatt',
        serialNumber: 'GW1001',
        normalizedSerialNo: 'GW1001',
        photoStoragePath: 'pm_inverter/cust-1/photo.jpg',
        photoFileName: 'photo.jpg',
        pmPortalUploaded: true,
        updatedAt: DateTime(2027, 1, 2, 10, 0),
      );

      final items = [
        PmCompletedInstallationItem(
          customerId: 'cust-1',
          consumerNo: "'096580018570",
          customerName: 'Vishwas Patil',
          villageName: 'Nardana',
          systemCapacity: '3 kW',
          inverterRecord: inv1,
        ),
        const PmCompletedInstallationItem(
          customerId: 'cust-2',
          consumerNo: '097030010799',
          customerName: 'Shankarrao Pawar',
          villageName: 'Betawad',
          systemCapacity: '5 kW',
        ),
        // Duplicate same customerId must deduplicate cleanly
        PmCompletedInstallationItem(
          customerId: 'cust-1',
          consumerNo: '096580018570',
          customerName: 'Vishwas Patil',
          villageName: 'Nardana',
          systemCapacity: '3 kW',
          inverterRecord: inv1,
        ),
      ];

      final summary = PmInverterEngine.computeDashboardSummary(items);
      expect(summary.totalCompletedInstallations, equals(2));
      expect(summary.inverterDetailsUpdated, equals(1));
      expect(summary.inverterDetailsPending, equals(1));

      final xlsxBytes = PmInverterEngine.buildInverterExcelBytes(
        items,
        signedPhotoUrlByCustomerId: {'cust-1': 'https://signed.example/photo.jpg'},
      );
      expect(xlsxBytes, isNotEmpty);

      final decoded = Excel.decodeBytes(xlsxBytes);
      final sheet = decoded.tables['Inverter Data']!;
      final headerRow = sheet.rows[4].map((c) => c?.value?.toString() ?? '').toList();
      expect(headerRow, containsAll([
        'Customer Name',
        'Consumer Number',
        'Village',
        'Manufacturer',
        'Serial Number',
        'Photo Reference',
        'PM Portal Uploaded',
      ]));

      final updatedDataRow = sheet.rows[5].map((c) => c?.value?.toString() ?? '').toList();
      expect(updatedDataRow, contains('Vishwas Patil'));
      expect(updatedDataRow, contains('096580018570'));
      expect(updatedDataRow, contains('Nardana'));
      expect(updatedDataRow, contains('Growatt'));
      expect(updatedDataRow, contains('GW1001'));
      expect(updatedDataRow, contains('https://signed.example/photo.jpg'));
      expect(updatedDataRow, contains('Done (Ticked)'));

      final toggled = inv1.copyWith(pmPortalUploaded: false, clearPmPortalUploadedAt: true);
      expect(toggled.pmPortalUploaded, isFalse);
      expect(PmInverterRecord.fromJson(inv1.toJson()).pmPortalUploaded, isTrue);
    });

    test('5. Manufacturer defaults match requested 7 brands & mergeOptions deduplicates custom additions', () {
      expect(
        PmInverterManufacturer.defaultList,
        equals([
          'Polycab',
          'Servotech',
          'Fujiyama',
          'V-Sole',
          'Cathode',
          'Waaree',
          'Xwatt',
        ]),
      );

      final merged = PmInverterManufacturer.mergeOptions(
        ['polycab', 'Growatt', ' v sole ', 'Luminous'],
        'Growatt',
      );
      expect(merged.where((e) => e.toLowerCase().contains('polycab')).length, equals(1));
      expect(merged.where((e) => e.toLowerCase() == 'growatt').length, equals(1));
      expect(merged.where((e) => e.toLowerCase().contains('v-sole') || e.toLowerCase().contains('v sole')).length, equals(1));
      expect(merged, contains('Luminous'));
    });

    test('6. Data Collector role permissions grant ONLY pm_inverter & site_gps module access', () {
      expect(UserRole.isInverterCollector(UserRole.inverterData), isTrue);
      expect(UserRole.isInverterCollector('inverter_collector'), isTrue);
      expect(UserRole.isInverterCollector('sales'), isFalse);

      final perms = UserRole.defaultPermissions(UserRole.inverterData);
      expect(perms.keys.toList(), equals(['pm_inverter', 'site_gps']));
      expect(perms['pm_inverter'], equals(['view', 'create', 'edit']));
      expect(perms['site_gps'], equals(['view', 'create', 'edit']));
    });

    test('7. Sub Vendor & Staff eligibility exclude un-registered pre-portal leads while keeping portal & completed sites', () {
      // Unregistered lead: no VSA, Not Started, no inverter record -> EXCLUDED for Sub Vendor
      expect(
        PmInverterEngine.isEligibleForSubVendor(
          hasAssignedSite: false,
          installationStatus: 'Not Started',
          hasExistingInverterRecord: false,
        ),
        isFalse,
      );

      // Assigned site in VSA that is STILL un-registered (Pending, no applicationId/flag) -> EXCLUDED
      expect(
        PmInverterEngine.isEligibleForSubVendor(
          hasAssignedSite: true,
          installationStatus: 'Not Started',
          hasExistingInverterRecord: false,
          inverterCollectionRequired: false,
          applicationId: '',
        ),
        isFalse,
      );

      // Registered assigned site in VSA (with applicationId / portal flag) -> INCLUDED
      expect(
        PmInverterEngine.isEligibleForSubVendor(
          hasAssignedSite: true,
          installationStatus: 'Not Started',
          hasExistingInverterRecord: false,
          inverterCollectionRequired: true,
          applicationId: 'NP-MHSED26-17598258',
        ),
        isTrue,
      );

      // Completed installation even without VSA -> INCLUDED
      expect(
        PmInverterEngine.isEligibleForSubVendor(
          hasAssignedSite: false,
          installationStatus: 'Installation Completed',
          hasExistingInverterRecord: false,
        ),
        isTrue,
      );

      // Staff/Admin: portal-flagged Excel site (Not Started in installation_status) -> INCLUDED
      expect(
        PmInverterEngine.isEligibleForStaffOrAdmin(
          installationStatus: 'Not Started',
          inverterCollectionRequired: true,
          hasExistingInverterRecord: false,
        ),
        isTrue,
      );
    });

    test('8. Data Collector granular permission helper enforces view, edit, and revoked modules', () {
      // Null permissions fallback -> enabled
      expect(UserRole.hasDataCollectorModuleAccess(null, 'site_gps'), isTrue);
      expect(UserRole.hasDataCollectorModuleAccess(null, 'site_gps', requireEdit: true), isTrue);

      // View-only GPS + Full Inverter
      final viewOnlyGps = <String, dynamic>{
        'site_gps': ['view'],
        'pm_inverter': ['view', 'create', 'edit'],
      };
      expect(UserRole.hasDataCollectorModuleAccess(viewOnlyGps, 'site_gps'), isTrue);
      expect(UserRole.hasDataCollectorModuleAccess(viewOnlyGps, 'site_gps', requireEdit: true), isFalse);
      expect(UserRole.hasDataCollectorModuleAccess(viewOnlyGps, 'pm_inverter', requireEdit: true), isTrue);

      // Disabled / missing module
      final onlyInverter = <String, dynamic>{
        'site_gps': <String>[],
        'pm_inverter': ['view', 'create', 'edit'],
      };
      expect(UserRole.hasDataCollectorModuleAccess(onlyInverter, 'site_gps'), isFalse);
      expect(UserRole.hasDataCollectorModuleAccess(onlyInverter, 'pm_inverter'), isTrue);
    });
  });
}
