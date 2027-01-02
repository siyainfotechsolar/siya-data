import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/consumer_record.dart';
import '../models/pm_inverter.dart';
import '../models/pm_surya_ghar.dart';
import '../models/user_profile.dart';
import '../utils/consumer_no_utils.dart';
import 'data_collector_engine.dart';
import 'pm_inverter_repository.dart';

class CollectorAssignedWorkspace {
  final List<PmVillage> assignedVillages;
  final List<PmBranch> branches;
  final List<ConsumerRecord> sites;
  final Map<String, PmInverterRecord> inverterByCustomerId;
  final List<String> manufacturers;

  const CollectorAssignedWorkspace({
    required this.assignedVillages,
    required this.branches,
    required this.sites,
    this.inverterByCustomerId = const {},
    this.manufacturers = PmInverterManufacturer.defaultList,
  });
}

class AdminCollectorReportBundle {
  final List<PmVillage> villages;
  final List<PmBranch> branches;
  final List<UserProfile> collectors;
  final List<DataCollectorVillageAccess> villageAccess;
  final List<ConsumerRecord> records;
  final Map<String, PmInverterRecord> inverterByCustomerId;

  const AdminCollectorReportBundle({
    required this.villages,
    required this.branches,
    required this.collectors,
    required this.villageAccess,
    required this.records,
    this.inverterByCustomerId = const {},
  });
}

class DataCollectorRepository {
  final SupabaseClient client;

  const DataCollectorRepository(this.client);

  static const String _consumerCols =
      'id, consumer_no, application_id, name, mobile, address, village_city, '
      'system_capacity, system_type, site_type, status, installation_status, '
      'installation_date, inverter_collection_required, '
      'site_latitude, site_longitude, site_gps_accuracy_meters, site_gps_source, '
      'site_gps_captured_at, site_gps_captured_by, site_gps_captured_by_name, '
      'data_collected_at, data_collector_id, data_collector_name, updated_at';

  Future<List<PmBranch>> fetchBranches({bool activeOnly = true}) async {
    var q = client.from('branches').select('*');
    if (activeOnly) q = q.eq('is_active', true);
    final res = await q.order('name', ascending: true);
    return (res as List)
        .map((e) => PmBranch.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<PmVillage>> fetchVillages({bool activeOnly = true}) async {
    var q = client.from('villages').select('*');
    if (activeOnly) q = q.eq('is_active', true);
    final res = await q.order('name', ascending: true);
    return (res as List)
        .map((e) => PmVillage.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<DataCollectorVillageAccess>> fetchAllVillageAccess() async {
    try {
      final res =
          await client.from('data_collector_village_access').select('*');
      return (res as List)
          .map((e) => DataCollectorVillageAccess.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<DataCollectorVillageAccess>> fetchCollectorVillageAccess(
    String userId,
  ) async {
    if (userId.trim().isEmpty) return const [];
    try {
      final res = await client
          .from('data_collector_village_access')
          .select('*')
          .eq('user_id', userId);
      return (res as List)
          .map((e) => DataCollectorVillageAccess.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> setCollectorVillages({
    required String userId,
    required List<String> villageIds,
  }) async {
    try {
      await client.rpc(
        'admin_set_data_collector_villages',
        params: {
          'p_user_id': userId,
          'p_village_ids': villageIds,
        },
      );
      return;
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202' && e.code != '42883') {
        rethrow;
      }
    }

    await client
        .from('data_collector_village_access')
        .delete()
        .eq('user_id', userId);
    if (villageIds.isNotEmpty) {
      await client.from('data_collector_village_access').insert(
            villageIds
                .map((vid) => {'user_id': userId, 'village_id': vid})
                .toList(),
          );
    }
  }

  Future<PmVillage> setVillageExpectedTotalSites({
    required String villageId,
    int? expectedTotalSites,
  }) async {
    try {
      final rpcRes = await client.rpc(
        'admin_set_village_expected_sites',
        params: {
          'p_village_id': villageId,
          'p_expected_total_sites': expectedTotalSites,
        },
      );
      if (rpcRes is Map) {
        return PmVillage.fromJson(Map<String, dynamic>.from(rpcRes));
      }
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202' && e.code != '42883') {
        rethrow;
      }
    }

    final res = await client
        .from('villages')
        .update({
          'expected_total_sites': expectedTotalSites,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', villageId)
        .select()
        .single();
    return PmVillage.fromJson(Map<String, dynamic>.from(res));
  }

  Future<List<UserProfile>> fetchDataCollectors() async {
    final res = await client
        .from('profiles')
        .select('*')
        .order('full_name', ascending: true);
    return (res as List)
        .map((e) => UserProfile.fromJson(Map<String, dynamic>.from(e as Map)))
        .where((u) => UserRole.isInverterCollector(u.role))
        .toList();
  }

  Future<Map<String, PmInverterRecord>> _fetchInverterMap() async {
    try {
      final res = await client
          .from('pm_inverter_records')
          .select('*')
          .eq('is_active', true);
      final map = <String, PmInverterRecord>{};
      for (final raw in (res as List)) {
        final rec = PmInverterRecord.fromJson(Map<String, dynamic>.from(raw as Map));
        if (rec.customerId.isNotEmpty) {
          map[rec.customerId] = rec;
        }
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  Future<List<ConsumerRecord>> _fetchEnrichedConsumerRecords({
    bool onlyExcelSheetCustomers = true,
  }) async {
    var consumerQuery = client
        .from('consumer_records')
        .select(_consumerCols)
        .eq('deleted', false)
        .eq('is_merged', false);
    if (onlyExcelSheetCustomers) {
      consumerQuery = consumerQuery.eq('inverter_collection_required', true);
    }
    final results = await Future.wait<dynamic>([
      consumerQuery.order('name', ascending: true),
      client
          .from('pm_surya_ghar_registrations')
          .select('customer_id, consumer_no, village_name, system_capacity')
          .eq('is_active', true),
    ]);

    final consumerRows = (results[0] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final pmRegRows = (results[1] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final Map<String, Map<String, dynamic>> regByCustomerId = {};
    final Map<String, Map<String, dynamic>> regByNormCno = {};
    for (final reg in pmRegRows) {
      final cid = reg['customer_id']?.toString() ?? '';
      if (cid.isNotEmpty) regByCustomerId[cid] = reg;
      final norm = ConsumerNoNormalizer.normalize(reg['consumer_no']?.toString());
      if (norm.isNotEmpty) regByNormCno[norm] = reg;
    }

    final records = <ConsumerRecord>[];
    for (final row in consumerRows) {
      final id = row['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final rawCno = row['consumer_no']?.toString() ?? '';
      final normCno = ConsumerNoNormalizer.normalize(rawCno);
      final reg = regByCustomerId[id] ?? regByNormCno[normCno];

      final regVillage = reg?['village_name']?.toString().trim() ?? '';
      final cVillage = row['village_city']?.toString().trim() ?? '';
      if (cVillage.isEmpty && regVillage.isNotEmpty) {
        row['village_city'] = regVillage;
      }

      final regCap = reg?['system_capacity']?.toString().trim() ?? '';
      final cCap = row['system_capacity']?.toString().trim() ?? '';
      if (cCap.isEmpty && regCap.isNotEmpty) {
        row['system_capacity'] = regCap;
      }

      records.add(ConsumerRecord.fromJson(row));
    }
    return records;
  }

  /// Loads strictly assigned villages, village-scoped customer records, active
  /// inverter records, and manufacturer dropdown options for a Data Collector.
  Future<CollectorAssignedWorkspace> fetchAssignedWorkspace(
    String collectorUid,
  ) async {
    final invRepo = PmInverterRepository(client);
    final results = await Future.wait<dynamic>([
      fetchBranches(activeOnly: true),
      fetchVillages(activeOnly: true),
      fetchCollectorVillageAccess(collectorUid),
      _fetchEnrichedConsumerRecords(),
      _fetchInverterMap(),
      invRepo.fetchManufacturers(),
    ]);

    final branches = results[0] as List<PmBranch>;
    final allVillages = results[1] as List<PmVillage>;
    final accessRows = results[2] as List<DataCollectorVillageAccess>;
    final allRecords = results[3] as List<ConsumerRecord>;
    final inverterMap = results[4] as Map<String, PmInverterRecord>;
    final manufacturers = results[5] as List<String>;

    final assignedIdSet = accessRows.map((a) => a.villageId).toSet();
    final assignedVillages = allVillages
        .where((v) => assignedIdSet.contains(v.id))
        .toList();

    final assignedKeys = assignedVillages
        .map((v) => DataCollectorEngine.normalizeVillageKey(v.name))
        .where((k) => k.isNotEmpty)
        .toSet();

    final scopedSites = allRecords.where((r) {
      final k = DataCollectorEngine.recordVillageKey(r);
      return k.isNotEmpty && assignedKeys.contains(k);
    }).toList();

    return CollectorAssignedWorkspace(
      assignedVillages: assignedVillages,
      branches: branches,
      sites: scopedSites,
      inverterByCustomerId: inverterMap,
      manufacturers: manufacturers,
    );
  }

  /// Loads complete Admin data bundle across all villages, collectors, GPS,
  /// and active Inverter records.
  Future<AdminCollectorReportBundle> fetchAdminReportBundle() async {
    final results = await Future.wait<dynamic>([
      fetchVillages(activeOnly: true),
      fetchBranches(activeOnly: true),
      fetchDataCollectors(),
      fetchAllVillageAccess(),
      _fetchEnrichedConsumerRecords(),
      _fetchInverterMap(),
    ]);
    return AdminCollectorReportBundle(
      villages: results[0] as List<PmVillage>,
      branches: results[1] as List<PmBranch>,
      collectors: results[2] as List<UserProfile>,
      villageAccess: results[3] as List<DataCollectorVillageAccess>,
      records: results[4] as List<ConsumerRecord>,
      inverterByCustomerId: results[5] as Map<String, PmInverterRecord>,
    );
  }

  /// Checks whether [consumerNo] already exists anywhere in active customer records.
  Future<ConsumerRecord?> checkDuplicateConsumerNo(
    String consumerNo, {
    String? excludeCustomerId,
  }) async {
    final norm = ConsumerNoNormalizer.normalize(consumerNo);
    if (norm.isEmpty) return null;
    final rows = await client
        .from('consumer_records')
        .select(_consumerCols)
        .eq('deleted', false)
        .eq('is_merged', false);
    for (final raw in (rows as List)) {
      final r = ConsumerRecord.fromJson(Map<String, dynamic>.from(raw as Map));
      if (excludeCustomerId != null && r.id == excludeCustomerId) continue;
      if (ConsumerNoNormalizer.normalize(r.consumerNo) == norm) {
        return r;
      }
    }
    return null;
  }

  /// Saves a collected customer site (insert new OR update existing customer)
  /// with Consumer Number duplicate prevention & village access enforcement.
  Future<ConsumerRecord> upsertCollectedSite({
    required String name,
    required String mobile,
    required String consumerNo,
    required String villageId,
    String? address,
    double? latitude,
    double? longitude,
    double? accuracyMeters,
    String gpsSource = 'gps',
    String? existingCustomerId,
    String? systemCapacity,
  }) async {
    if (existingCustomerId == null || existingCustomerId.trim().isEmpty) {
      final err = DataCollectorEngine.validateSiteEntry(
        name: name,
        mobile: mobile,
        consumerNo: consumerNo,
        villageId: villageId,
      );
      if (err != null) {
        throw Exception(err);
      }
    }

    final rpcResult = await client.rpc(
      'upsert_data_collector_site',
      params: {
        'p_name': name.trim(),
        'p_mobile': mobile.trim(),
        'p_consumer_no': consumerNo.trim(),
        'p_village_id': villageId,
        'p_address': address?.trim().isEmpty == true ? null : address?.trim(),
        'p_latitude': latitude,
        'p_longitude': longitude,
        'p_accuracy_meters': accuracyMeters,
        'p_gps_source': gpsSource,
        'p_existing_customer_id': existingCustomerId,
        'p_system_capacity':
            systemCapacity?.trim().isEmpty == true ? null : systemCapacity?.trim(),
      },
    );

    if (rpcResult is Map<String, dynamic>) {
      return ConsumerRecord.fromJson(rpcResult);
    }
    if (rpcResult is Map) {
      return ConsumerRecord.fromJson(Map<String, dynamic>.from(rpcResult));
    }
    throw Exception('Unexpected response saving site data.');
  }
}
