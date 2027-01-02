import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/consumer_record.dart';
import '../models/pm_inverter.dart';
import '../utils/consumer_no_utils.dart';
import '../utils/storage_url_helper.dart';
import 'pm_inverter_engine.dart';

class PmInverterRepository {
  final SupabaseClient client;

  const PmInverterRepository(this.client);

  String? get _currentUserId => client.auth.currentUser?.id;

  Future<String> _resolveActorName() async {
    final uid = _currentUserId;
    if (uid == null) return 'System';
    try {
      final row = await client
          .from('profiles')
          .select('full_name, email')
          .eq('id', uid)
          .maybeSingle();
      if (row != null) {
        final full = row['full_name']?.toString().trim() ?? '';
        if (full.isNotEmpty) return full;
        final email = row['email']?.toString().trim() ?? '';
        if (email.isNotEmpty) return email;
      }
      final svRow = await client
          .from('sub_vendors')
          .select('name')
          .eq('auth_user_id', uid)
          .maybeSingle();
      if (svRow != null) {
        final svName = svRow['name']?.toString().trim() ?? '';
        if (svName.isNotEmpty) return svName;
      }
    } catch (_) {}
    return client.auth.currentUser?.email ?? 'Staff';
  }

  /// Fetches saved manufacturer companies merged with SIYA ONE defaults cleanly.
  Future<List<String>> fetchManufacturers() async {
    try {
      final rows = await client
          .from('pm_inverter_manufacturers')
          .select('name')
          .eq('is_active', true)
          .order('name', ascending: true);
      final dbNames = (rows as List)
          .map((e) => (e as Map)['name']?.toString() ?? '')
          .where((s) => s.trim().isNotEmpty);
      return PmInverterManufacturer.mergeOptions(dbNames);
    } catch (_) {
      return List<String>.of(PmInverterManufacturer.defaultList);
    }
  }

  /// Adds a new manufacturer company safely (case-/whitespace-insensitive deduplication).
  Future<String> addManufacturer(String rawName) async {
    final cleanName = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanName.length < 2) {
      throw Exception('Please enter a valid company name (min 2 characters).');
    }
    final norm = PmInverterEngine.normalizeSerial(cleanName);
    final existing = await client
        .from('pm_inverter_manufacturers')
        .select('name')
        .eq('is_active', true)
        .eq('normalized_name', norm)
        .limit(1);
    if ((existing as List).isNotEmpty) {
      return existing.first['name'].toString().trim();
    }
    try {
      final inserted = await client
          .from('pm_inverter_manufacturers')
          .insert({
            'name': cleanName,
            'created_by': _currentUserId,
          })
          .select('name')
          .single();
      return inserted['name']?.toString().trim() ?? cleanName;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        final retry = await client
            .from('pm_inverter_manufacturers')
            .select('name')
            .eq('is_active', true)
            .eq('normalized_name', norm)
            .limit(1);
        if ((retry as List).isNotEmpty) {
          return retry.first['name'].toString().trim();
        }
      }
      rethrow;
    }
  }

  /// Fetches completed PM Surya Ghar (non-NonSubsidy) installations from
  /// existing `consumer_records`, enriched with `pm_surya_ghar_registrations`
  /// village/branch names and `pm_inverter_records` upload state.
  ///
  /// When [forSubVendor] is `true`, returns all active non-NonSubsidy customers
  /// belonging to the logged-in Sub Vendor (strictly scoped by Supabase RLS) so
  /// they can upload inverter data for any of their own customers. For Admin/Staff,
  /// also includes any customer with an active uploaded inverter record so Sub
  /// Vendor submissions always appear in dashboards and exports.
  Future<List<PmCompletedInstallationItem>>
      fetchCompletedInstallationsWithInverterData({
    bool forSubVendor = false,
  }) async {
    const consumerCols =
        'id, consumer_no, application_id, name, mobile, address, village_city, system_capacity, site_type, installation_status, installation_date, inverter_collection_required, site_latitude, site_longitude, site_gps_accuracy_meters, site_gps_source, updated_at';

    var consumerQuery = client
        .from('consumer_records')
        .select(consumerCols)
        .eq('deleted', false)
        .eq('is_merged', false);

    if (!forSubVendor) {
      consumerQuery = consumerQuery.or(
        'installation_status.ilike.%completed%,inverter_collection_required.eq.true',
      );
    }

    final results = await Future.wait<dynamic>([
      consumerQuery.order('name', ascending: true),
      client
          .from('pm_surya_ghar_registrations')
          .select('customer_id, consumer_no, village_name, branch_name, system_capacity')
          .eq('is_active', true),
      client
          .from('pm_inverter_records')
          .select('*')
          .eq('is_active', true),
      if (forSubVendor)
        client
            .from('vendor_site_assignments')
            .select('customer_id, status'),
    ]);

    final consumerRows = (results[0] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final pmRegRows = (results[1] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final inverterRows = (results[2] as List)
        .map((e) => PmInverterRecord.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    final Set<String> assignedSiteCustomerIds = {};
    if (forSubVendor && results.length > 3) {
      for (final row in (results[3] as List)) {
        final m = row as Map;
        final st = (m['status']?.toString() ?? 'active').trim().toLowerCase();
        if (st == 'cancelled') continue;
        final cid = m['customer_id']?.toString() ?? '';
        if (cid.isNotEmpty) assignedSiteCustomerIds.add(cid);
      }
    }

    if (!forSubVendor && inverterRows.isNotEmpty) {
      final loadedIds = consumerRows
          .map((r) => r['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final missingIds = inverterRows
          .map((inv) => inv.customerId)
          .where((id) => id.isNotEmpty && !loadedIds.contains(id))
          .toSet()
          .toList();
      if (missingIds.isNotEmpty) {
        try {
          final extraRows = await client
              .from('consumer_records')
              .select(consumerCols)
              .eq('deleted', false)
              .eq('is_merged', false)
              .inFilter('id', missingIds);
          consumerRows.addAll(
            (extraRows as List).map((e) => Map<String, dynamic>.from(e as Map)),
          );
        } catch (_) {}
      }
    }

    final Map<String, Map<String, dynamic>> regByCustomerId = {};
    final Map<String, Map<String, dynamic>> regByNormCno = {};
    for (final reg in pmRegRows) {
      final cid = reg['customer_id']?.toString() ?? '';
      if (cid.isNotEmpty) regByCustomerId[cid] = reg;
      final norm = ConsumerNoNormalizer.normalize(reg['consumer_no']?.toString());
      if (norm.isNotEmpty) regByNormCno[norm] = reg;
    }

    final Map<String, PmInverterRecord> invByCustomerId = {
      for (final inv in inverterRows)
        if (inv.customerId.isNotEmpty) inv.customerId: inv,
    };

    final List<PmCompletedInstallationItem> items = [];
    for (final c in consumerRows) {
      final siteType = (c['site_type']?.toString() ?? 'Subsidy').trim().toLowerCase();
      if (siteType == 'non-subsidy' || siteType == 'non subsidy') {
        continue;
      }

      final id = c['id']?.toString() ?? '';
      if (id.isEmpty) continue;

      final hasExistingInverter = invByCustomerId.containsKey(id);
      final instStatus = c['installation_status']?.toString() ?? 'Installation Completed';
      final invRequired = c['inverter_collection_required'] as bool? ?? false;
      final appId = c['application_id']?.toString() ?? '';
      if (forSubVendor) {
        if (!PmInverterEngine.isEligibleForSubVendor(
          hasAssignedSite: assignedSiteCustomerIds.contains(id),
          installationStatus: instStatus,
          hasExistingInverterRecord: hasExistingInverter,
          inverterCollectionRequired: invRequired,
          applicationId: appId,
        )) {
          continue;
        }
      } else if (!PmInverterEngine.isEligibleForStaffOrAdmin(
        installationStatus: instStatus,
        inverterCollectionRequired: invRequired,
        hasExistingInverterRecord: hasExistingInverter,
      )) {
        continue;
      }

      final rawCno = c['consumer_no']?.toString() ?? '';
      final normCno = ConsumerNoNormalizer.normalize(rawCno);
      final reg = regByCustomerId[id] ?? regByNormCno[normCno];

      final regVillage = reg?['village_name']?.toString().trim() ?? '';
      final cVillage = c['village_city']?.toString().trim() ?? '';
      final address = c['address']?.toString().trim() ?? '';
      final village = regVillage.isNotEmpty ? regVillage : cVillage;
      final branch = reg?['branch_name']?.toString().trim() ?? '';
      final cap = (c['system_capacity']?.toString().trim().isNotEmpty == true)
          ? c['system_capacity'].toString().trim()
          : (reg?['system_capacity']?.toString().trim() ?? '');

      items.add(
        PmCompletedInstallationItem(
          customerId: id,
          consumerNo: normCno.isNotEmpty ? normCno : rawCno,
          customerName: c['name']?.toString().trim() ?? 'Customer',
          mobile: c['mobile']?.toString().trim() ?? '',
          villageName: village,
          branchName: branch,
          address: address,
          systemCapacity: cap,
          installationStatus: c['installation_status']?.toString() ?? 'Installation Completed',
          installationDate: c['installation_date'] != null
              ? DateTime.tryParse(c['installation_date'].toString())
              : null,
          siteLatitude: (c['site_latitude'] is num)
              ? (c['site_latitude'] as num).toDouble()
              : double.tryParse(c['site_latitude']?.toString() ?? ''),
          siteLongitude: (c['site_longitude'] is num)
              ? (c['site_longitude'] as num).toDouble()
              : double.tryParse(c['site_longitude']?.toString() ?? ''),
          siteGpsAccuracyMeters: (c['site_gps_accuracy_meters'] is num)
              ? (c['site_gps_accuracy_meters'] as num).toDouble()
              : double.tryParse(c['site_gps_accuracy_meters']?.toString() ?? ''),
          siteGpsSource: c['site_gps_source']?.toString(),
          inverterRecord: invByCustomerId[id],
        ),
      );
    }

    items.sort((a, b) {
      if (forSubVendor) {
        final aComp = a.installationStatus.toLowerCase().contains('completed') ? 0 : 1;
        final bComp = b.installationStatus.toLowerCase().contains('completed') ? 0 : 1;
        if (aComp != bComp) return aComp.compareTo(bComp);
      }
      return a.customerName.toLowerCase().compareTo(b.customerName.toLowerCase());
    });

    return items;
  }

  /// Fetches customers for Site GPS Location capture & sharing in the
  /// Data Collector Dashboard, enriching missing `village_city` from
  /// `pm_surya_ghar_registrations`.
  Future<List<ConsumerRecord>> fetchEligibleGpsCustomers({
    bool onlyCollectionSites = false,
    bool forSubVendor = false,
  }) async {
    const gpsCols =
        'id, consumer_no, application_id, name, mobile, address, village_city, system_capacity, system_type, site_type, status, installation_status, installation_date, inverter_collection_required, site_latitude, site_longitude, site_gps_accuracy_meters, site_gps_source, site_gps_captured_at, site_gps_captured_by, site_gps_captured_by_name, data_collected_at, data_collector_id, data_collector_name, updated_at';

    var query = client
        .from('consumer_records')
        .select(gpsCols)
        .eq('deleted', false)
        .eq('is_merged', false);

    if (onlyCollectionSites && !forSubVendor) {
      query = query.or(
        'installation_status.ilike.%completed%,inverter_collection_required.eq.true',
      );
    }

    final results = await Future.wait<dynamic>([
      query.order('name', ascending: true),
      client
          .from('pm_surya_ghar_registrations')
          .select('customer_id, consumer_no, village_name, system_capacity')
          .eq('is_active', true),
      if (forSubVendor)
        client
            .from('vendor_site_assignments')
            .select('customer_id, status'),
    ]);

    final consumerRows = (results[0] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final pmRegRows = (results[1] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final Set<String> assignedIds = {};
    if (forSubVendor && results.length > 2) {
      for (final row in (results[2] as List)) {
        final m = row as Map;
        final st = (m['status']?.toString() ?? 'active').trim().toLowerCase();
        if (st == 'cancelled') continue;
        final cid = m['customer_id']?.toString() ?? '';
        if (cid.isNotEmpty) assignedIds.add(cid);
      }
    }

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
      if (forSubVendor && !assignedIds.contains(id)) continue;

      final rawCno = row['consumer_no']?.toString() ?? '';
      final normCno = ConsumerNoNormalizer.normalize(rawCno);
      final reg = regByCustomerId[id] ?? regByNormCno[normCno];
      final regVillage = reg?['village_name']?.toString().trim() ?? '';
      final cVillage = row['village_city']?.toString().trim() ?? '';
      if (cVillage.isEmpty && regVillage.isNotEmpty) {
        row['village_city'] = regVillage;
      }
      final cCap = row['system_capacity']?.toString().trim() ?? '';
      final regCap = reg?['system_capacity']?.toString().trim() ?? '';
      if (cCap.isEmpty && regCap.isNotEmpty) {
        row['system_capacity'] = regCap;
      }

      records.add(ConsumerRecord.fromJson(row));
    }

    return records;
  }

  /// Checks whether [serialNumber] already exists on another customer's record.
  /// Admin receives existing customer details; Office Staff receives `exists = true` only.
  Future<PmInverterSerialCheckResult> checkDuplicateSerial(
    String serialNumber, {
    String? excludeCustomerId,
    bool isAdminFallback = false,
  }) async {
    final norm = PmInverterEngine.normalizeSerial(serialNumber);
    if (norm.isEmpty) {
      return PmInverterSerialCheckResult(exists: false, isAdminView: isAdminFallback);
    }

    try {
      final res = await client.rpc(
        'check_pm_inverter_serial_duplicate',
        params: {
          'p_serial_no': serialNumber.trim(),
          if (excludeCustomerId != null && excludeCustomerId.trim().isNotEmpty)
            'p_exclude_customer_id': excludeCustomerId.trim(),
        },
      );
      return PmInverterSerialCheckResult.fromRpc(
        res,
        isAdminFallback: isAdminFallback,
      );
    } catch (e) {
      // Safe fallback query if RPC not reachable (respects isAdminFallback redaction)
      final existing = await client
          .from('pm_inverter_records')
          .select(
            isAdminFallback
                ? 'customer_id, customer_name, consumer_no, village_name, manufacturer_name, serial_number'
                : 'customer_id',
          )
          .eq('is_active', true)
          .eq('normalized_serial_no', norm)
          .limit(2);

      for (final row in existing as List) {
        final m = Map<String, dynamic>.from(row as Map);
        if (excludeCustomerId != null &&
            m['customer_id']?.toString() == excludeCustomerId.trim()) {
          continue;
        }
        return PmInverterSerialCheckResult(
          exists: true,
          isAdminView: isAdminFallback,
          existingCustomerId: isAdminFallback ? m['customer_id']?.toString() : null,
          existingCustomerName: isAdminFallback ? m['customer_name']?.toString() : null,
          existingConsumerNo: isAdminFallback ? m['consumer_no']?.toString() : null,
          existingVillage: isAdminFallback ? m['village_name']?.toString() : null,
          existingManufacturer: isAdminFallback ? m['manufacturer_name']?.toString() : null,
          existingSerialNumber: isAdminFallback ? m['serial_number']?.toString() : null,
        );
      }
      return PmInverterSerialCheckResult(exists: false, isAdminView: isAdminFallback);
    }
  }

  /// Validates mandatory fields + uniqueness, uploads JPEG photo to private Storage,
  /// and saves/updates `pm_inverter_records` for [customer].
  Future<PmInverterRecord> saveInverterRecord({
    required PmCompletedInstallationItem customer,
    required String manufacturerName,
    required String serialNumber,
    required bool isAdmin,
    Uint8List? newJpegBytes,
    String? newFileName,
    String? remarks,
    String? overrideCapacityKw,
  }) async {
    final existing = customer.inverterRecord;
    final cleanSerial = serialNumber.trim();
    final validationError = PmInverterEngine.validateSubmission(
      customerId: customer.customerId,
      manufacturerName: manufacturerName,
      serialNumber: cleanSerial,
      newPhotoBytes: newJpegBytes,
      newPhotoFileName: newFileName,
      existingPhotoStoragePath: existing?.photoStoragePath,
    );
    if (validationError != null) {
      throw Exception(validationError);
    }

    // 1. Pre-save duplicate serial check (allows keeping same serial on edit)
    final dupCheck = await checkDuplicateSerial(
      cleanSerial,
      excludeCustomerId: customer.customerId,
      isAdminFallback: isAdmin,
    );
    if (dupCheck.exists) {
      throw Exception(dupCheck.buildDuplicateMessage(isAdmin: isAdmin));
    }

    final actorName = await _resolveActorName();
    final uid = _currentUserId;

    // Resolve any existing active record by id OR customer_id so re-updating
    // an already-uploaded customer never fails with unique constraint 23505.
    String? targetRecordId =
        (existing != null && existing.id.isNotEmpty) ? existing.id : null;
    String storagePath = existing?.photoStoragePath ?? '';
    String fileName = existing?.photoFileName ?? '';
    String? fileUrl = existing?.photoFileUrl;

    if (targetRecordId == null) {
      try {
        final found = await client
            .from('pm_inverter_records')
            .select('id, photo_storage_path, photo_file_name, photo_file_url')
            .eq('customer_id', customer.customerId)
            .eq('is_active', true)
            .maybeSingle();
        if (found != null) {
          targetRecordId = found['id']?.toString();
          if (storagePath.isEmpty) {
            storagePath = found['photo_storage_path']?.toString() ?? '';
          }
          if (fileName.isEmpty) {
            fileName = found['photo_file_name']?.toString() ?? '';
          }
          fileUrl ??= found['photo_file_url']?.toString();
        }
      } catch (_) {}
    }

    if (targetRecordId != null && targetRecordId.isNotEmpty && !isAdmin) {
      throw Exception(
        'Inverter Data is already uploaded and locked. Ask Admin to delete an invalid serial number first.',
      );
    }

    // 2. Upload JPEG photo if newly captured/selected
    if (newJpegBytes != null && newJpegBytes.isNotEmpty) {
      final safeSerial = PmInverterEngine.normalizeSerial(cleanSerial)
          .replaceAll(RegExp(r'[^A-Z0-9_-]'), '_');
      final ts = DateTime.now().millisecondsSinceEpoch;
      final normalizedFileName = 'inverter_${safeSerial}_$ts.jpg';
      final newPath = 'pm_inverter/${customer.customerId}/$normalizedFileName';

      await client.storage.from('customer-documents').uploadBinary(
            newPath,
            newJpegBytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
          );

      storagePath = newPath;
      fileName = newFileName != null &&
              (newFileName.toLowerCase().endsWith('.jpg') ||
                  newFileName.toLowerCase().endsWith('.jpeg'))
          ? newFileName.trim()
          : normalizedFileName;
      fileUrl = client.storage.from('customer-documents').getPublicUrl(newPath);

      // Record cleanly in customer_documents for cross-module visibility
      try {
        await client
            .from('customer_documents')
            .update({'is_current': false})
            .eq('customer_id', customer.customerId)
            .eq('module_tag', 'pm_inverter');
        await client.from('customer_documents').insert({
          'customer_id': customer.customerId,
          'consumer_no': customer.normalizedConsumerNo.isNotEmpty
              ? customer.normalizedConsumerNo
              : customer.consumerNo,
          'document_type': 'Inverter Serial Photo',
          'document_name': fileName,
          'file_url': fileUrl,
          'storage_path': storagePath,
          'mime_type': 'image/jpeg',
          'file_size': newJpegBytes.length,
          'source': 'PM Surya Ghar Inverter Upload',
          'module_tag': 'pm_inverter',
          'verification_status': 'Verified',
          'is_current': true,
          'uploaded_by': uid,
          'uploaded_by_name': actorName,
          'extracted_data': {
            'manufacturer_name': manufacturerName.trim(),
            'serial_number': cleanSerial,
          },
        });
      } catch (e) {
        debugPrint('Inverter photo customer_documents sync notice: $e');
      }
    }

    final resolvedCap = (overrideCapacityKw != null && overrideCapacityKw.trim().isNotEmpty)
        ? overrideCapacityKw.trim()
        : customer.systemCapacity;

    // 3. Persist in pm_inverter_records (enforcing DB unique indexes)
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'customer_id': customer.customerId,
      'consumer_no': customer.normalizedConsumerNo.isNotEmpty
          ? customer.normalizedConsumerNo
          : customer.consumerNo,
      'customer_name': customer.customerName.trim(),
      'village_name': customer.displayVillage == '-' ? '' : customer.displayVillage,
      'system_capacity': resolvedCap,
      'manufacturer_name': manufacturerName.trim(),
      'serial_number': cleanSerial,
      'photo_storage_path': storagePath,
      'photo_file_name': fileName,
      'photo_file_url': fileUrl,
      'remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
      'is_active': true,
      'updated_by': uid,
      'updated_by_name': actorName,
      'updated_at': nowIso,
    };

    try {
      Map<String, dynamic> savedRow;
      if (targetRecordId != null && targetRecordId.isNotEmpty) {
        savedRow = await client
            .from('pm_inverter_records')
            .update(payload)
            .eq('id', targetRecordId)
            .select()
            .single();
      } else {
        payload['uploaded_by'] = uid;
        payload['uploaded_by_name'] = actorName;
        savedRow = await client
            .from('pm_inverter_records')
            .insert(payload)
            .select()
            .single();
      }
      return PmInverterRecord.fromJson(Map<String, dynamic>.from(savedRow));
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        final conflict = await checkDuplicateSerial(
          cleanSerial,
          excludeCustomerId: customer.customerId,
          isAdminFallback: isAdmin,
        );
        if (conflict.exists) {
          throw Exception(conflict.buildDuplicateMessage(isAdmin: isAdmin));
        }
        throw Exception(
          'Duplicate record blocked by database constraint. Please refresh and try again.',
        );
      }
      rethrow;
    }
  }

  /// Marks or unmarks an uploaded Inverter record as entered on the
  /// official PM Surya Ghar portal (`pm_portal_uploaded` tick).
  /// Protected at DB layer by `set_pm_inverter_portal_uploaded`.
  Future<PmInverterRecord> setPmPortalUploaded({
    required PmInverterRecord record,
    required bool uploaded,
  }) async {
    final res = await client.rpc(
      'set_pm_inverter_portal_uploaded',
      params: {
        'p_record_id': record.id,
        'p_uploaded': uploaded,
      },
    );
    if (res is Map) {
      return PmInverterRecord.fromJson(Map<String, dynamic>.from(res));
    }
    if (res is List && res.isNotEmpty && res.first is Map) {
      return PmInverterRecord.fromJson(Map<String, dynamic>.from(res.first as Map));
    }
    return record.copyWith(
      pmPortalUploaded: uploaded,
      pmPortalUploadedAt: uploaded ? DateTime.now() : null,
      clearPmPortalUploadedAt: !uploaded,
    );
  }

  /// Resolves a short-lived signed URL for displaying or downloading the JPEG photo.
  Future<String?> resolvePhotoSignedUrl(
    PmInverterRecord record, {
    int expiresInSeconds = 600,
  }) {
    return StorageUrlHelper.resolveSignedUrl(
      client,
      rawUrl: record.photoFileUrl,
      storagePath: record.photoStoragePath,
      defaultBucket: 'customer-documents',
      expiresInSeconds: expiresInSeconds,
    );
  }

  /// Deletes an invalid uploaded Inverter record (Admin only).
  /// Protected at the database layer by the `"PM Inverter delete by Admin"` RLS policy.
  Future<void> deleteInverterRecord({
    required PmCompletedInstallationItem customer,
    required bool isAdmin,
  }) async {
    if (!isAdmin) {
      throw Exception('Only Admins can delete inverter records.');
    }
    final inv = customer.inverterRecord;
    String? targetId = (inv != null && inv.id.isNotEmpty) ? inv.id : null;
    String storagePath = inv?.photoStoragePath.trim() ?? '';

    if (targetId == null) {
      final found = await client
          .from('pm_inverter_records')
          .select('id, photo_storage_path')
          .eq('customer_id', customer.customerId)
          .eq('is_active', true)
          .maybeSingle();
      if (found != null) {
        targetId = found['id']?.toString();
        if (storagePath.isEmpty) {
          storagePath = found['photo_storage_path']?.toString().trim() ?? '';
        }
      }
    }

    if (targetId == null || targetId.isEmpty) {
      throw Exception('No active inverter record found to delete.');
    }

    await client.from('pm_inverter_records').delete().eq('id', targetId);

    if (storagePath.isNotEmpty) {
      try {
        await client.storage.from('customer-documents').remove([storagePath]);
      } catch (_) {}
    }

    try {
      await client
          .from('customer_documents')
          .update({'is_current': false})
          .eq('customer_id', customer.customerId)
          .eq('module_tag', 'pm_inverter');
    } catch (_) {}

    try {
      await client.from('audit_logs').insert({
        'record_id': customer.customerId,
        'consumer_no': customer.normalizedConsumerNo.isNotEmpty
            ? customer.normalizedConsumerNo
            : customer.consumerNo,
        'action': 'INVERTER_RECORD_DELETED',
        'field_name': 'pm_inverter_records',
        'old_value': inv != null
            ? '${inv.manufacturerName} | S/N: ${inv.serialNumber}'
            : targetId,
        'new_value': 'Deleted invalid serial/photo by Admin',
        'changed_by': _currentUserId,
        'source': 'SIYA ONE Inverter Data',
      });
    } catch (_) {}
  }

  /// Saves or updates GPS coordinates for a customer site directly from
  /// the Inverter Data / Data Collector flow using the existing RPC.
  Future<void> saveCustomerSiteGps({
    required String customerId,
    required double latitude,
    required double longitude,
    double? accuracyMeters,
    String source = 'gps',
  }) async {
    await client.rpc(
      'save_customer_site_gps',
      params: {
        'p_customer_id': customerId,
        'p_latitude': latitude,
        'p_longitude': longitude,
        'p_accuracy_meters': accuracyMeters,
        'p_source': source,
      },
    );
  }

  /// Downloads raw JPEG bytes for [record] directly from Supabase Storage.
  Future<Uint8List?> downloadPhotoBytes(PmInverterRecord record) async {
    final storagePath = record.photoStoragePath.trim();
    if (storagePath.isNotEmpty) {
      try {
        return await client.storage.from('customer-documents').download(storagePath);
      } catch (_) {}
    }
    final parsed = StorageUrlHelper.parseStorageUrl(record.photoFileUrl);
    if (parsed != null) {
      try {
        return await client.storage.from(parsed.bucket).download(parsed.path);
      } catch (_) {}
    }
    return null;
  }

  /// Resolves signed URLs for Excel export Photo Reference column safely.
  Future<Map<String, String>> resolveAllSignedUrls(
    List<PmCompletedInstallationItem> items,
  ) async {
    final map = <String, String>{};
    final updated = items.where((e) => e.hasInverterDetails).toList();
    if (updated.isEmpty) return map;

    const batchSize = 10;
    for (var i = 0; i < updated.length; i += batchSize) {
      final chunk = updated.sublist(
        i,
        (i + batchSize > updated.length) ? updated.length : i + batchSize,
      );
      await Future.wait(
        chunk.map((item) async {
          try {
            final url = await resolvePhotoSignedUrl(
              item.inverterRecord!,
              expiresInSeconds: 604800,
            );
            if (url != null && url.isNotEmpty) {
              map[item.customerId] = url;
            }
          } catch (_) {}
        }),
      );
    }
    return map;
  }

  RealtimeChannel subscribeToInverterUpdates(VoidCallback onAnyChange) {
    final channel = client.channel(
      'pm_inverter_live_${DateTime.now().millisecondsSinceEpoch}',
    );
    for (final table in const [
      'pm_inverter_records',
      'pm_inverter_manufacturers',
      'consumer_records',
    ]) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => onAnyChange(),
      );
    }
    channel.subscribe();
    return channel;
  }
}
