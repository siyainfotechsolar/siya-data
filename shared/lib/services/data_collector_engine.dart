import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../models/consumer_record.dart';
import '../models/pm_inverter.dart';
import '../models/pm_surya_ghar.dart';
import '../models/user_profile.dart';
import '../utils/consumer_no_utils.dart';
import '../utils/site_gps_helper.dart';

class DataCollectorVillageStats {
  final String villageId;
  final String villageName;
  final String branchId;
  final String branchName;
  final int? totalSites;
  final int sitesCollected;
  final int? sitesPending;
  final int gpsCollected;
  final int? gpsPending;
  final int inverterCollected;
  final int? inverterPending;
  final int dbRecordsCount;

  const DataCollectorVillageStats({
    required this.villageId,
    required this.villageName,
    required this.branchId,
    required this.branchName,
    required this.totalSites,
    required this.sitesCollected,
    required this.sitesPending,
    required this.gpsCollected,
    required this.gpsPending,
    this.inverterCollected = 0,
    this.inverterPending,
    required this.dbRecordsCount,
  });

  String get totalSitesLabel =>
      totalSites != null ? '$totalSites' : 'Not Available';
  String get sitesPendingLabel =>
      sitesPending != null ? '$sitesPending' : 'Not Available';
  String get gpsPendingLabel =>
      gpsPending != null ? '$gpsPending' : 'Not Available';
  String get inverterPendingLabel =>
      inverterPending != null ? '$inverterPending' : 'Not Available';
}

class DataCollectorPerformanceRow {
  final String collectorId;
  final String collectorName;
  final String employeeId;
  final String mobile;
  final bool isActive;
  final List<String> assignedVillageNames;
  final int sitesCollected;
  final int gpsCollected;
  final int inverterCollected;
  final DateTime? lastCollectionDate;

  const DataCollectorPerformanceRow({
    required this.collectorId,
    required this.collectorName,
    required this.employeeId,
    required this.mobile,
    required this.isActive,
    required this.assignedVillageNames,
    required this.sitesCollected,
    required this.gpsCollected,
    this.inverterCollected = 0,
    this.lastCollectionDate,
  });
}

class DataCollectorEngine {
  DataCollectorEngine._();

  static final DateFormat _df = DateFormat('dd/MM/yyyy');
  static final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');

  static String normalizeVillageKey(String? raw) {
    return (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Resolves normalized village key from [ConsumerRecord.villageCity].
  static String recordVillageKey(ConsumerRecord r) {
    return normalizeVillageKey(r.villageCity);
  }

  static String recordVillageDisplay(ConsumerRecord r) {
    final vc = (r.villageCity ?? '').trim();
    if (vc.isNotEmpty) return vc;
    return 'Unspecified';
  }

  static bool isSiteCollected(
    ConsumerRecord r, {
    Map<String, PmInverterRecord> inverterByCustomerId = const {},
  }) {
    return r.isDataCollected ||
        (r.id != null && inverterByCustomerId.containsKey(r.id));
  }

  static String? validateSiteEntry({
    required String name,
    required String mobile,
    required String consumerNo,
    required String? villageId,
  }) {
    if (name.trim().isEmpty) return 'Customer Name is required.';
    final digits = mobile.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 10) return 'Valid 10-digit Mobile Number is required.';
    if (ConsumerNoNormalizer.normalize(consumerNo).isEmpty) {
      return 'Consumer Number is required.';
    }
    if (villageId == null || villageId.trim().isEmpty) {
      return 'Please select an assigned Village.';
    }
    return null;
  }

  static ConsumerRecord? findDuplicateByConsumerNo(
    List<ConsumerRecord> existingRecords,
    String consumerNo, {
    String? excludeCustomerId,
  }) {
    final norm = ConsumerNoNormalizer.normalize(consumerNo);
    if (norm.isEmpty) return null;
    for (final r in existingRecords) {
      if (excludeCustomerId != null &&
          excludeCustomerId.isNotEmpty &&
          r.id == excludeCustomerId) {
        continue;
      }
      if (ConsumerNoNormalizer.normalize(r.consumerNo) == norm) {
        return r;
      }
    }
    return null;
  }

  /// Computes village-wise statistics tracking Site Collection, GPS, and
  /// Inverter Data separately:
  /// - `Sites Pending = Total Sites - Sites Collected`
  /// - When `expectedTotalSites` is null, pending/total labels resolve to
  ///   `"Not Available"`.
  static List<DataCollectorVillageStats> computeVillageStats({
    required List<PmVillage> villages,
    required List<PmBranch> branches,
    required List<ConsumerRecord> records,
    Map<String, PmInverterRecord> inverterByCustomerId = const {},
    bool includeUnlistedCollectedVillages = true,
  }) {
    final branchNameById = <String, String>{
      for (final b in branches) b.id: b.name,
    };

    final recordsByKey = <String, List<ConsumerRecord>>{};
    for (final r in records) {
      final k = recordVillageKey(r);
      if (k.isEmpty) continue;
      recordsByKey.putIfAbsent(k, () => []).add(r);
    }

    final seenKeys = <String>{};
    final rows = <DataCollectorVillageStats>[];

    for (final v in villages) {
      final key = normalizeVillageKey(v.name);
      seenKeys.add(key);
      final villageRecords = recordsByKey[key] ?? const <ConsumerRecord>[];
      final collected = villageRecords
          .where((r) =>
              isSiteCollected(r, inverterByCustomerId: inverterByCustomerId))
          .length;
      final gpsDone = villageRecords.where((r) => r.hasSiteGps).length;
      final invDone = villageRecords
          .where((r) => r.id != null && inverterByCustomerId.containsKey(r.id))
          .length;
      final knownTotal = v.expectedTotalSites;

      rows.add(
        DataCollectorVillageStats(
          villageId: v.id,
          villageName: v.name,
          branchId: v.branchId,
          branchName: branchNameById[v.branchId] ?? '-',
          totalSites: knownTotal,
          sitesCollected: collected,
          sitesPending: knownTotal != null
              ? (knownTotal - collected).clamp(0, knownTotal)
              : null,
          gpsCollected: gpsDone,
          gpsPending:
              knownTotal != null ? (knownTotal - gpsDone).clamp(0, knownTotal) : null,
          inverterCollected: invDone,
          inverterPending:
              knownTotal != null ? (knownTotal - invDone).clamp(0, knownTotal) : null,
          dbRecordsCount: villageRecords.length,
        ),
      );
    }

    if (includeUnlistedCollectedVillages) {
      for (final entry in recordsByKey.entries) {
        if (seenKeys.contains(entry.key)) continue;
        final list = entry.value;
        final collected = list
            .where((r) =>
                isSiteCollected(r, inverterByCustomerId: inverterByCustomerId))
            .length;
        final gpsDone = list.where((r) => r.hasSiteGps).length;
        final invDone = list
            .where((r) => r.id != null && inverterByCustomerId.containsKey(r.id))
            .length;
        if (collected == 0 && gpsDone == 0 && invDone == 0) continue;
        rows.add(
          DataCollectorVillageStats(
            villageId: '',
            villageName: list.first.villageCity?.trim() ?? entry.key,
            branchId: '',
            branchName: '-',
            totalSites: null,
            sitesCollected: collected,
            sitesPending: null,
            gpsCollected: gpsDone,
            gpsPending: null,
            inverterCollected: invDone,
            inverterPending: null,
            dbRecordsCount: list.length,
          ),
        );
      }
    }

    rows.sort((a, b) =>
        a.villageName.toLowerCase().compareTo(b.villageName.toLowerCase()));
    return rows;
  }

  /// Computes Data Collector-wise activity & assigned villages report.
  static List<DataCollectorPerformanceRow> computeCollectorReport({
    required List<UserProfile> collectors,
    required List<DataCollectorVillageAccess> accessRows,
    required List<PmVillage> villages,
    required List<ConsumerRecord> records,
    Map<String, PmInverterRecord> inverterByCustomerId = const {},
  }) {
    final villageNameById = <String, String>{
      for (final v in villages) v.id: v.name,
    };

    final assignedIdsByUser = <String, List<String>>{};
    for (final a in accessRows) {
      final vName = villageNameById[a.villageId];
      if (vName == null || vName.trim().isEmpty) continue;
      assignedIdsByUser.putIfAbsent(a.userId, () => []).add(vName);
    }

    final rows = <DataCollectorPerformanceRow>[];
    for (final u in collectors) {
      final assignedNames =
          List<String>.of(assignedIdsByUser[u.id] ?? const <String>[])..sort();

      int collected = 0;
      int gps = 0;
      int invCount = 0;
      DateTime? lastDt;
      final countedInvCustIds = <String>{};

      for (final r in records) {
        final inv = r.id != null ? inverterByCustomerId[r.id] : null;
        final byCollector = r.dataCollectorId == u.id ||
            (r.dataCollectorId == null && r.siteGpsCapturedBy == u.id) ||
            (inv != null && (inv.uploadedBy == u.id || inv.updatedBy == u.id));
        final gpsByCollector = r.siteGpsCapturedBy == u.id ||
            (r.hasSiteGps && r.dataCollectorId == u.id);
        final invByCollector =
            inv != null && (inv.uploadedBy == u.id || inv.updatedBy == u.id || r.dataCollectorId == u.id);

        if (byCollector &&
            isSiteCollected(r, inverterByCustomerId: inverterByCustomerId)) {
          collected++;
        }
        if (r.hasSiteGps && gpsByCollector) {
          gps++;
        }
        if (invByCollector && r.id != null && countedInvCustIds.add(r.id!)) {
          invCount++;
        }
        if (byCollector || gpsByCollector || invByCollector) {
          final dt = r.dataCollectedAt ??
              inv?.updatedAt ??
              r.siteGpsCapturedAt ??
              r.updatedAt;
          if (dt != null && (lastDt == null || dt.isAfter(lastDt))) {
            lastDt = dt;
          }
        }
      }

      rows.add(
        DataCollectorPerformanceRow(
          collectorId: u.id,
          collectorName: (u.fullName != null && u.fullName!.trim().isNotEmpty)
              ? u.fullName!.trim()
              : u.email,
          employeeId: u.employeeId ?? '-',
          mobile: u.mobile ?? '-',
          isActive: u.isActive,
          assignedVillageNames: assignedNames,
          sitesCollected: collected,
          gpsCollected: gps,
          inverterCollected: invCount,
          lastCollectionDate: lastDt,
        ),
      );
    }

    rows.sort((a, b) {
      final c = b.sitesCollected.compareTo(a.sitesCollected);
      if (c != 0) return c;
      return a.collectorName
          .toLowerCase()
          .compareTo(b.collectorName.toLowerCase());
    });
    return rows;
  }

  /// Generates a 5-sheet Excel report covering Village-wise Pending, All Site Data
  /// (with GPS + Inverter details), Data Collector Report, Pending Site Report,
  /// and GPS Pending Report.
  static Uint8List buildReportExcelBytes({
    required List<DataCollectorVillageStats> villageStats,
    required List<ConsumerRecord> allCollectedSites,
    required List<DataCollectorPerformanceRow> collectorRows,
    required List<ConsumerRecord> gpsPendingSites,
    Map<String, PmInverterRecord> inverterByCustomerId = const {},
    List<ConsumerRecord> sitePendingRecords = const [],
  }) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();

    // Sheet 1: Village-wise Pending Report
    final villageSheet = excel['Village-wise Pending'];
    villageSheet.appendRow([TextCellValue('SIYA ONE — Village-wise Pending Report')]);
    villageSheet.appendRow([
      TextCellValue('Generated On'),
      TextCellValue(_dtf.format(DateTime.now())),
    ]);
    villageSheet.appendRow([TextCellValue('')]);
    villageSheet.appendRow([
      TextCellValue('Village Name'),
      TextCellValue('Branch'),
      TextCellValue('Total Sites'),
      TextCellValue('Sites Collected'),
      TextCellValue('Sites Pending'),
      TextCellValue('GPS Collected'),
      TextCellValue('GPS Pending'),
      TextCellValue('Inverter Completed'),
      TextCellValue('Inverter Pending'),
    ]);
    for (final v in villageStats) {
      villageSheet.appendRow([
        TextCellValue(v.villageName),
        TextCellValue(v.branchName),
        v.totalSites != null
            ? IntCellValue(v.totalSites!)
            : TextCellValue('Not Available'),
        IntCellValue(v.sitesCollected),
        v.sitesPending != null
            ? IntCellValue(v.sitesPending!)
            : TextCellValue('Not Available'),
        IntCellValue(v.gpsCollected),
        v.gpsPending != null
            ? IntCellValue(v.gpsPending!)
            : TextCellValue('Not Available'),
        IntCellValue(v.inverterCollected),
        v.inverterPending != null
            ? IntCellValue(v.inverterPending!)
            : TextCellValue('Not Available'),
      ]);
    }

    // Sheet 2: All Site Data (Customer + GPS + Inverter Details)
    final allSitesSheet = excel['All Site Data'];
    allSitesSheet.appendRow([
      TextCellValue('Sr No'),
      TextCellValue('Village Name'),
      TextCellValue('Customer Name'),
      TextCellValue('Mobile Number'),
      TextCellValue('Consumer Number'),
      TextCellValue('Site Address'),
      TextCellValue('GPS Status'),
      TextCellValue('GPS Coordinates'),
      TextCellValue('Google Maps Link'),
      TextCellValue('Inverter Status'),
      TextCellValue('Manufacturer'),
      TextCellValue('Inverter Capacity (kW)'),
      TextCellValue('Inverter Serial No'),
      TextCellValue('Inverter Photo Reference'),
      TextCellValue('Data Collector Name'),
      TextCellValue('Collection Date'),
    ]);
    for (var i = 0; i < allCollectedSites.length; i++) {
      final r = allCollectedSites[i];
      final inv = r.id != null ? inverterByCustomerId[r.id] : null;
      final dt = r.dataCollectedAt ?? r.siteGpsCapturedAt ?? inv?.updatedAt;
      final collectorName = (r.dataCollectorName?.trim().isNotEmpty == true)
          ? r.dataCollectorName!.trim()
          : (r.siteGpsCapturedByName?.trim().isNotEmpty == true
              ? r.siteGpsCapturedByName!.trim()
              : (inv?.uploadedByName ?? '-'));
      allSitesSheet.appendRow([
        IntCellValue(i + 1),
        TextCellValue(recordVillageDisplay(r)),
        TextCellValue(r.name),
        TextCellValue(r.mobile ?? '-'),
        TextCellValue(r.consumerNo),
        TextCellValue(r.address ?? '-'),
        TextCellValue(r.hasSiteGps ? 'Completed' : 'Pending'),
        TextCellValue(r.hasSiteGps
            ? SiteGpsHelper.formatCoordinates(r.siteLatitude!, r.siteLongitude!)
            : 'Pending'),
        TextCellValue(r.googleMapsViewUrl ?? '-'),
        TextCellValue(inv != null ? 'Completed' : 'Pending'),
        TextCellValue(inv?.manufacturerName ?? '-'),
        TextCellValue((inv?.systemCapacity.trim().isNotEmpty == true)
            ? inv!.systemCapacity
            : (r.systemCapacity ?? '-')),
        TextCellValue(inv?.serialNumber ?? '-'),
        TextCellValue(inv?.photoReference ?? '-'),
        TextCellValue(collectorName),
        TextCellValue(dt != null ? _df.format(dt.toLocal()) : '-'),
      ]);
    }

    // Sheet 3: Data Collector-wise Report
    final collectorSheet = excel['Collector Report'];
    collectorSheet.appendRow([
      TextCellValue('Collector Name'),
      TextCellValue('Login ID'),
      TextCellValue('Mobile'),
      TextCellValue('Status'),
      TextCellValue('Assigned Villages'),
      TextCellValue('Sites Collected'),
      TextCellValue('GPS Collected'),
      TextCellValue('Inverter Completed'),
      TextCellValue('Last Collection Date'),
    ]);
    for (final c in collectorRows) {
      collectorSheet.appendRow([
        TextCellValue(c.collectorName),
        TextCellValue(c.employeeId),
        TextCellValue(c.mobile),
        TextCellValue(c.isActive ? 'Active' : 'Inactive'),
        TextCellValue(c.assignedVillageNames.isEmpty
            ? 'None'
            : c.assignedVillageNames.join(', ')),
        IntCellValue(c.sitesCollected),
        IntCellValue(c.gpsCollected),
        IntCellValue(c.inverterCollected),
        TextCellValue(c.lastCollectionDate != null
            ? _df.format(c.lastCollectionDate!.toLocal())
            : '-'),
      ]);
    }

    // Sheet 4: Pending Site Report (Village Summary + Pending Customers)
    final pendingSheet = excel['Pending Site Report'];
    pendingSheet.appendRow([
      TextCellValue('Village Name'),
      TextCellValue('Total Sites'),
      TextCellValue('Sites Collected'),
      TextCellValue('Sites Pending'),
      TextCellValue('Inverter Completed'),
      TextCellValue('Inverter Pending'),
    ]);
    for (final v in villageStats) {
      pendingSheet.appendRow([
        TextCellValue(v.villageName),
        v.totalSites != null
            ? IntCellValue(v.totalSites!)
            : TextCellValue('Not Available'),
        IntCellValue(v.sitesCollected),
        v.sitesPending != null
            ? IntCellValue(v.sitesPending!)
            : TextCellValue('Not Available'),
        IntCellValue(v.inverterCollected),
        v.inverterPending != null
            ? IntCellValue(v.inverterPending!)
            : TextCellValue('Not Available'),
      ]);
    }
    if (sitePendingRecords.isNotEmpty) {
      pendingSheet.appendRow([TextCellValue('')]);
      pendingSheet.appendRow([
        TextCellValue('Customer Name'),
        TextCellValue('Consumer Number'),
        TextCellValue('Mobile Number'),
        TextCellValue('Village Name'),
      ]);
      for (final r in sitePendingRecords) {
        pendingSheet.appendRow([
          TextCellValue(r.name),
          TextCellValue(r.consumerNo),
          TextCellValue(r.mobile ?? '-'),
          TextCellValue(recordVillageDisplay(r)),
        ]);
      }
    }

    // Sheet 5: GPS Pending Report
    final gpsSheet = excel['GPS Pending Report'];
    gpsSheet.appendRow([
      TextCellValue('Sr No'),
      TextCellValue('Village Name'),
      TextCellValue('Customer Name'),
      TextCellValue('Mobile Number'),
      TextCellValue('Consumer Number'),
      TextCellValue('Site Address'),
      TextCellValue('Inverter Status'),
      TextCellValue('GPS Status'),
    ]);
    for (var i = 0; i < gpsPendingSites.length; i++) {
      final r = gpsPendingSites[i];
      final hasInv = r.id != null && inverterByCustomerId.containsKey(r.id);
      gpsSheet.appendRow([
        IntCellValue(i + 1),
        TextCellValue(recordVillageDisplay(r)),
        TextCellValue(r.name),
        TextCellValue(r.mobile ?? '-'),
        TextCellValue(r.consumerNo),
        TextCellValue(r.address ?? '-'),
        TextCellValue(hasInv ? 'Completed' : 'Pending'),
        TextCellValue('GPS Pending'),
      ]);
    }

    if (defaultSheet != null &&
        defaultSheet != 'Village-wise Pending' &&
        excel.tables.containsKey(defaultSheet)) {
      excel.delete(defaultSheet);
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const <int>[]);
  }
}
