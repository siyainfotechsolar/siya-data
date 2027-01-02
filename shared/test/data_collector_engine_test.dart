import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('DataCollectorEngine — Village Stats, Combined GPS/Inverter, Duplicate & Excel Tests', () {
    const branches = [
      PmBranch(id: 'b-1', name: 'Betawad'),
    ];
    final villages = [
      const PmVillage(
        id: 'v-1',
        branchId: 'b-1',
        name: 'Betawad',
        expectedTotalSites: 10,
      ),
      const PmVillage(
        id: 'v-2',
        branchId: 'b-1',
        name: 'Nardana',
        expectedTotalSites: null,
      ),
    ];

    final records = [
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
        dataCollectorName: 'Ramesh Collector',
      ),
      ConsumerRecord(
        id: 'c-2',
        consumerNo: '097030010800',
        name: 'Mahesh Mali',
        mobile: '9876540000',
        villageCity: 'Betawad',
        dataCollectedAt: DateTime(2027, 1, 2, 11, 0),
        dataCollectorId: 'dc-1',
        dataCollectorName: 'Ramesh Collector',
      ),
      ConsumerRecord(
        id: 'c-3',
        consumerNo: '096580018570',
        name: 'Vishwas Patil',
        mobile: '9123456789',
        villageCity: 'Nardana',
        dataCollectedAt: DateTime(2027, 1, 2, 12, 0),
        dataCollectorId: 'dc-1',
        dataCollectorName: 'Ramesh Collector',
      ),
    ];

    final invMap = <String, PmInverterRecord>{
      'c-1': PmInverterRecord(
        id: 'inv-1',
        customerId: 'c-1',
        consumerNo: '097030010799',
        customerName: 'Shankarrao Pawar',
        villageName: 'Betawad',
        systemCapacity: '5 kW',
        manufacturerName: 'Polycab',
        serialNumber: 'PC-9901',
        normalizedSerialNo: 'PC-9901',
        photoStoragePath: 'pm_inverter/c-1/photo.jpg',
        photoFileName: 'photo.jpg',
        uploadedBy: 'dc-1',
        uploadedByName: 'Ramesh Collector',
        updatedAt: DateTime(2027, 1, 2, 10, 15),
      ),
    };

    test('1. Village stats compute Total/Pending cleanly and show Not Available when total is unavailable', () {
      final stats = DataCollectorEngine.computeVillageStats(
        villages: villages,
        branches: branches,
        records: records,
        inverterByCustomerId: invMap,
      );

      final betawad = stats.firstWhere((v) => v.villageName == 'Betawad');
      expect(betawad.totalSites, equals(10));
      expect(betawad.sitesCollected, equals(2));
      expect(betawad.sitesPending, equals(8));
      expect(betawad.gpsCollected, equals(1));
      expect(betawad.gpsPending, equals(9));
      expect(betawad.inverterCollected, equals(1));
      expect(betawad.inverterPending, equals(9));

      final nardana = stats.firstWhere((v) => v.villageName == 'Nardana');
      expect(nardana.totalSites, isNull);
      expect(nardana.totalSitesLabel, equals('Not Available'));
      expect(nardana.sitesCollected, equals(1));
      expect(nardana.sitesPendingLabel, equals('Not Available'));
      expect(nardana.gpsCollected, equals(0));
      expect(nardana.gpsPendingLabel, equals('Not Available'));
      expect(nardana.inverterPendingLabel, equals('Not Available'));
    });

    test('2. Collector report tracks sites collected, GPS collected & Inverter completed separately', () {
      final collectors = [
        UserProfile(
          id: 'dc-1',
          email: 'data01@staff.siyasolar.com',
          fullName: 'Ramesh Collector',
          employeeId: 'data01',
          mobile: '9999999999',
          role: 'inverter_data',
          isActive: true,
        ),
      ];
      final access = [
        const DataCollectorVillageAccess(id: 'a-1', userId: 'dc-1', villageId: 'v-1'),
      ];

      final report = DataCollectorEngine.computeCollectorReport(
        collectors: collectors,
        accessRows: access,
        villages: villages,
        records: records,
        inverterByCustomerId: invMap,
      );

      expect(report.length, equals(1));
      expect(report.first.assignedVillageNames, equals(['Betawad']));
      expect(report.first.sitesCollected, equals(3));
      expect(report.first.gpsCollected, equals(1));
      expect(report.first.inverterCollected, equals(1));
    });

    test('3. Duplicate Consumer No detection normalizes spacing/dashes and respects excludeCustomerId', () {
      final dup = DataCollectorEngine.findDuplicateByConsumerNo(
        records,
        '09703-0010799',
      );
      expect(dup, isNotNull);
      expect(dup!.id, equals('c-1'));

      final selfEdit = DataCollectorEngine.findDuplicateByConsumerNo(
        records,
        '09703-0010799',
        excludeCustomerId: 'c-1',
      );
      expect(selfEdit, isNull);
    });

    test('4. Phone dialer URL builder formats tel: URIs safely', () {
      expect(
        SiteGpsHelper.buildPhoneDialUrl('+91 98765-43210'),
        equals('tel:+919876543210'),
      );
      expect(SiteGpsHelper.buildPhoneDialUrl('9876543210'), equals('tel:9876543210'));
      expect(SiteGpsHelper.buildPhoneDialUrl('123'), isNull);
      expect(SiteGpsHelper.buildPhoneDialUrl(''), isNull);
    });

    test('5. 5-sheet Excel export includes Not Available for unknown totals and GPS + Inverter columns', () {
      final stats = DataCollectorEngine.computeVillageStats(
        villages: villages,
        branches: branches,
        records: records,
        inverterByCustomerId: invMap,
      );
      final bytes = DataCollectorEngine.buildReportExcelBytes(
        villageStats: stats,
        allCollectedSites: records,
        collectorRows: const [],
        gpsPendingSites: records.where((r) => !r.hasSiteGps).toList(),
        inverterByCustomerId: invMap,
      );
      expect(bytes, isNotEmpty);
      final book = Excel.decodeBytes(bytes);
      expect(
        book.tables.keys,
        containsAll([
          'Village-wise Pending',
          'All Site Data',
          'Collector Report',
          'Pending Site Report',
          'GPS Pending Report',
        ]),
      );

      final vSheet = book.tables['Village-wise Pending']!;
      final flatVillageText = vSheet.rows
          .expand((r) => r)
          .map((c) => c?.value?.toString() ?? '')
          .toList();
      expect(flatVillageText, contains('Not Available'));

      final allSheet = book.tables['All Site Data']!;
      final allHeader =
          allSheet.rows.first.map((c) => c?.value?.toString() ?? '').toList();
      expect(allHeader, containsAll(['GPS Status', 'Inverter Status', 'Manufacturer', 'Inverter Capacity (kW)', 'Inverter Serial No']));
    });

    test('6. ConsumerRecord parses inverter_collection_required for Excel-only filtering', () {
      final excelSite = ConsumerRecord.fromJson({
        'id': 'c-ex-1',
        'consumer_no': '096580018570',
        'name': 'Excel Site Customer',
        'inverter_collection_required': true,
      });
      final crmOnlySite = ConsumerRecord.fromJson({
        'id': 'c-crm-1',
        'consumer_no': '096580099999',
        'name': 'CRM Non-Excel Customer',
      });

      expect(excelSite.inverterCollectionRequired, isTrue);
      expect(crmOnlySite.inverterCollectionRequired, isFalse);
    });
  });
}
