import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/app_notification.dart';
import '../models/pm_surya_ghar.dart';
import '../utils/consumer_no_utils.dart';
import 'pm_surya_ghar_engine.dart';

class PmDuplicateCheckResult {
  final bool hasRegistrationConflict;
  final bool hasConsumerRecord;
  final String? existingCustomerId;
  final String? existingCustomerName;
  final String? existingMobile;
  final PmSuryaGharRegistration? existingRegistration;

  const PmDuplicateCheckResult({
    this.hasRegistrationConflict = false,
    this.hasConsumerRecord = false,
    this.existingCustomerId,
    this.existingCustomerName,
    this.existingMobile,
    this.existingRegistration,
  });
}

class PmStaffOption {
  final String id;
  final String fullName;
  final String email;
  final String role;

  const PmStaffOption({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
  });

  factory PmStaffOption.fromJson(Map<String, dynamic> json) {
    final full = json['full_name']?.toString().trim() ?? '';
    final email = json['email']?.toString() ?? '';
    return PmStaffOption(
      id: json['id']?.toString() ?? '',
      fullName: full.isNotEmpty ? full : email,
      email: email,
      role: json['role']?.toString() ?? 'staff',
    );
  }
}

class PmSuryaGharRepository {
  final SupabaseClient client;

  const PmSuryaGharRepository(this.client);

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
    } catch (_) {}
    return client.auth.currentUser?.email ?? 'Staff';
  }

  // ---------------------------------------------------------------------------
  // 1. MASTER DATA: BRANCHES, VILLAGES, STAFF & BRANCH ACCESS
  // ---------------------------------------------------------------------------

  Future<List<PmBranch>> fetchBranches({bool activeOnly = true}) async {
    var q = client.from('branches').select('*');
    if (activeOnly) {
      q = q.eq('is_active', true);
    }
    final res = await q.order('name', ascending: true);
    return (res as List)
        .map((e) => PmBranch.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<PmBranch> createBranch({
    required String name,
    String? code,
    String discomName = 'MSEDCL',
    String? district,
    String state = 'Maharashtra',
  }) async {
    final res = await client
        .from('branches')
        .insert({
          'name': name.trim(),
          'code': code?.trim().isEmpty == true ? null : code?.trim(),
          'discom_name': discomName.trim().isEmpty ? 'MSEDCL' : discomName.trim(),
          'district': district?.trim().isEmpty == true ? null : district?.trim(),
          'state': state.trim().isEmpty ? 'Maharashtra' : state.trim(),
          'created_by': _currentUserId,
        })
        .select()
        .single();
    return PmBranch.fromJson(Map<String, dynamic>.from(res));
  }

  Future<void> updateBranch({
    required String id,
    required String name,
    String? code,
    String discomName = 'MSEDCL',
    String? district,
    bool isActive = true,
  }) async {
    await client.from('branches').update({
      'name': name.trim(),
      'code': code?.trim().isEmpty == true ? null : code?.trim(),
      'discom_name': discomName.trim().isEmpty ? 'MSEDCL' : discomName.trim(),
      'district': district?.trim().isEmpty == true ? null : district?.trim(),
      'is_active': isActive,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  Future<List<PmVillage>> fetchVillages({String? branchId, bool activeOnly = true}) async {
    var q = client.from('villages').select('*');
    if (branchId != null && branchId.isNotEmpty) {
      q = q.eq('branch_id', branchId);
    }
    if (activeOnly) {
      q = q.eq('is_active', true);
    }
    final res = await q.order('name', ascending: true);
    return (res as List)
        .map((e) => PmVillage.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<PmVillage> quickAddVillage({
    required String branchId,
    required String name,
    String? taluka,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw Exception('Village name is required.');
    }
    try {
      final res = await client.rpc(
        'quick_add_pm_village',
        params: {
          'p_branch_id': branchId,
          'p_name': cleanName,
          if (taluka != null && taluka.trim().isNotEmpty) 'p_taluka': taluka.trim(),
        },
      );
      if (res is Map) {
        return PmVillage.fromJson(Map<String, dynamic>.from(res));
      }
      if (res is List && res.isNotEmpty) {
        return PmVillage.fromJson(Map<String, dynamic>.from(res.first as Map));
      }
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (!msg.contains('quick_add_pm_village')) {
        rethrow;
      }
    }
    return createVillage(branchId: branchId, name: cleanName, taluka: taluka);
  }

  Future<PmVillage> createVillage({
    required String branchId,
    required String name,
    String? taluka,
    String? district,
    String? pincode,
  }) async {
    final res = await client
        .from('villages')
        .insert({
          'branch_id': branchId,
          'name': name.trim(),
          'taluka': taluka?.trim().isEmpty == true ? null : taluka?.trim(),
          'district': district?.trim().isEmpty == true ? null : district?.trim(),
          'pincode': pincode?.trim().isEmpty == true ? null : pincode?.trim(),
          'created_by': _currentUserId,
        })
        .select()
        .single();
    return PmVillage.fromJson(Map<String, dynamic>.from(res));
  }

  Future<void> updateVillage({
    required String id,
    required String branchId,
    required String name,
    String? taluka,
    String? district,
    String? pincode,
    bool isActive = true,
  }) async {
    await client.from('villages').update({
      'branch_id': branchId,
      'name': name.trim(),
      'taluka': taluka?.trim().isEmpty == true ? null : taluka?.trim(),
      'district': district?.trim().isEmpty == true ? null : district?.trim(),
      'pincode': pincode?.trim().isEmpty == true ? null : pincode?.trim(),
      'is_active': isActive,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  Future<List<PmStaffOption>> fetchStaffOptions() async {
    final res = await client
        .from('profiles')
        .select('id, full_name, email, role, is_active')
        .eq('is_active', true)
        .order('full_name', ascending: true);
    return (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((m) {
          final role = (m['role'] ?? '').toString().toLowerCase();
          return role != 'sub_vendor' && role != 'vendor';
        })
        .map(PmStaffOption.fromJson)
        .toList();
  }

  Future<List<PmStaffBranchAccess>> fetchStaffBranchAccess([String? userId]) async {
    var q = client.from('staff_branch_access').select('*');
    if (userId != null && userId.isNotEmpty) {
      q = q.eq('user_id', userId);
    }
    final res = await q;
    return (res as List)
        .map((e) => PmStaffBranchAccess.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> setStaffBranches({
    required String userId,
    required List<String> branchIds,
    bool canEdit = true,
  }) async {
    await client.from('staff_branch_access').delete().eq('user_id', userId);
    if (branchIds.isEmpty) return;
    final rows = branchIds
        .toSet()
        .map((bid) => {
              'user_id': userId,
              'branch_id': bid,
              'can_view': true,
              'can_edit': canEdit,
              'assigned_by': _currentUserId,
            })
        .toList();
    await client.from('staff_branch_access').insert(rows);
  }

  // ---------------------------------------------------------------------------
  // 2. PORTAL AVAILABILITY
  // ---------------------------------------------------------------------------

  Future<PmPortalSettings> fetchPortalSettings() async {
    try {
      final res = await client
          .from('pm_surya_ghar_settings')
          .select('*')
          .eq('id', 'default')
          .maybeSingle();
      if (res != null) {
        return PmPortalSettings.fromJson(Map<String, dynamic>.from(res));
      }
    } catch (e) {
      debugPrint('fetchPortalSettings notice: $e');
    }
    return const PmPortalSettings();
  }

  Future<List<Map<String, dynamic>>> fetchPortalHistory() async {
    final res = await client
        .from('pm_portal_availability_history')
        .select('*')
        .order('changed_at', ascending: false)
        .limit(50);
    return (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> adminSetPortalStatus({
    required String newStatus,
    String? remarks,
  }) async {
    final res = await client.rpc('admin_set_pm_portal_status', params: {
      'p_new_status': newStatus,
      'p_remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
    });
    if (res is Map) {
      return Map<String, dynamic>.from(res);
    }
    return {'new_status': newStatus};
  }

  // ---------------------------------------------------------------------------
  // 3. REGISTRATIONS & DUPLICATE PREVENTION / RESOLUTION
  // ---------------------------------------------------------------------------

  Future<List<PmSuryaGharRegistration>> fetchRegistrations() async {
    final res = await client
        .from('pm_surya_ghar_registrations')
        .select(
          '*, consumer_records!inner(id, name, mobile, consumer_no, address, village_city, system_capacity, assigned_staff, total_amount, paid_amount, pending_amount, loan_required, loan_status, loan_sanctioned_amount, deleted, is_merged)',
        )
        .eq('is_active', true)
        .order('updated_at', ascending: false);

    return (res as List)
        .map((e) => PmSuryaGharRegistration.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<PmDuplicateCheckResult> checkConsumerNoDuplicate(
    String rawConsumerNo, {
    String? excludeRegistrationId,
  }) async {
    final norm = ConsumerNoNormalizer.normalize(rawConsumerNo);
    if (norm.isEmpty) return const PmDuplicateCheckResult();

    // 1. Check existing PM Surya Ghar registrations
    final regRes = await client
        .from('pm_surya_ghar_registrations')
        .select(
          '*, consumer_records!inner(id, name, mobile, consumer_no, paid_amount)',
        )
        .eq('normalized_consumer_no', norm)
        .eq('is_active', true)
        .maybeSingle();

    if (regRes != null) {
      final reg = PmSuryaGharRegistration.fromJson(Map<String, dynamic>.from(regRes));
      if (excludeRegistrationId == null || reg.id != excludeRegistrationId) {
        return PmDuplicateCheckResult(
          hasRegistrationConflict: true,
          hasConsumerRecord: true,
          existingCustomerId: reg.customerId,
          existingCustomerName: reg.customerName,
          existingMobile: reg.mobile,
          existingRegistration: reg,
        );
      }
    }

    // 2. Check existing consumer_records via normalized RPC
    try {
      final rpcRes = await client.rpc(
        'match_consumer_records_by_normalized_no',
        params: {'normalized_nos': [norm]},
      );
      if (rpcRes is List && rpcRes.isNotEmpty) {
        final cr = Map<String, dynamic>.from(rpcRes.first as Map);
        return PmDuplicateCheckResult(
          hasRegistrationConflict: false,
          hasConsumerRecord: true,
          existingCustomerId: cr['id']?.toString(),
          existingCustomerName: cr['name']?.toString(),
          existingMobile: cr['mobile']?.toString(),
        );
      }
    } catch (_) {}

    return const PmDuplicateCheckResult();
  }

  Future<PmSuryaGharRegistration> createRegistration({
    required String customerName,
    required String mobile,
    required String consumerNo,
    required String discomName,
    required String branchId,
    required String branchName,
    required String villageId,
    required String villageName,
    required String fullAddress,
    required String systemCapacity,
    DateTime? documentReceivedDate,
    DateTime? leadDate,
    String? assignedStaffId,
    String? assignedStaffName,
    String? salesPersonId,
    String? salesPersonName,
    String? subVendorId,
    String? subVendorName,
    String? sourceType,
    required String paymentType,
    String? remarks,
    String? linkExistingCustomerId,
    double? quotationAmount,
    double? customerAdvance,
    String? cashPaymentRemarks,
    String? bankName,
    DateTime? loanApplicationDate,
    String? loanApplicationStatus,
    double? appliedLoanAmount,
    String? loanRemarks,
  }) async {
    final actorName = await _resolveActorName();
    final norm = ConsumerNoNormalizer.normalize(consumerNo);

    String customerId;
    if (linkExistingCustomerId != null && linkExistingCustomerId.isNotEmpty) {
      customerId = linkExistingCustomerId;
      await client.from('consumer_records').update({
        'name': customerName.trim(),
        'mobile': mobile.trim(),
        'address': fullAddress.trim(),
        'village_city': villageName.trim(),
        'system_capacity': systemCapacity.trim(),
        'assigned_staff': assignedStaffName?.trim(),
        'updated_by': _currentUserId,
      }).eq('id', customerId);
    } else {
      final crInsert = await client
          .from('consumer_records')
          .insert({
            'consumer_no': consumerNo.trim(),
            'name': customerName.trim(),
            'mobile': mobile.trim(),
            'address': fullAddress.trim(),
            'village_city': villageName.trim(),
            'site_type': 'Subsidy',
            'system_capacity': systemCapacity.trim(),
            'assigned_staff': assignedStaffName?.trim(),
            'loan_required': paymentType == PmPaymentType.loan ? 'Yes' : 'No',
            'total_amount': paymentType == PmPaymentType.cash ? (quotationAmount ?? 0.0) : 0.0,
            'remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
            'created_by': _currentUserId,
            'updated_by': _currentUserId,
          })
          .select('id')
          .single();
      customerId = crInsert['id'].toString();
    }

    final regRes = await client
        .from('pm_surya_ghar_registrations')
        .insert({
          'customer_id': customerId,
          'consumer_no': consumerNo.trim(),
          'normalized_consumer_no': norm,
          'discom_name': discomName.trim().isEmpty ? 'MSEDCL' : discomName.trim(),
          'branch_id': branchId,
          'branch_name': branchName.trim(),
          'village_id': villageId,
          'village_name': villageName.trim(),
          'full_address': fullAddress.trim(),
          'system_capacity': systemCapacity.trim(),
          'document_received_date': documentReceivedDate?.toIso8601String().split('T').first,
          'lead_date': (leadDate ?? DateTime.now()).toIso8601String().split('T').first,
          'assigned_staff_id': assignedStaffId?.isEmpty == true ? null : assignedStaffId,
          'assigned_staff_name': assignedStaffName?.trim().isEmpty == true ? null : assignedStaffName?.trim(),
          if (salesPersonId != null && salesPersonId.isNotEmpty) 'sales_person_id': salesPersonId,
          if (salesPersonName != null && salesPersonName.trim().isNotEmpty)
            'sales_person_name': salesPersonName.trim(),
          if (subVendorId != null && subVendorId.isNotEmpty) 'sub_vendor_id': subVendorId,
          if (subVendorName != null && subVendorName.trim().isNotEmpty) 'sub_vendor_name': subVendorName.trim(),
          'source_type': sourceType ??
              (subVendorId != null && subVendorId.isNotEmpty
                  ? PmLeadSource.subVendor
                  : (salesPersonId != null && salesPersonId.isNotEmpty
                      ? PmLeadSource.salesPerson
                      : PmLeadSource.office)),
          'payment_type': paymentType,
          'registration_status': documentReceivedDate != null
              ? PmRegistrationStatus.documentsReceived
              : PmRegistrationStatus.documentsPending,
          'quotation_amount': paymentType == PmPaymentType.cash ? quotationAmount : null,
          'customer_advance': paymentType == PmPaymentType.cash ? customerAdvance : null,
          'cash_payment_status': (paymentType == PmPaymentType.cash &&
                  quotationAmount != null &&
                  quotationAmount > 0 &&
                  (customerAdvance ?? 0) >= quotationAmount)
              ? 'Paid'
              : ((paymentType == PmPaymentType.cash && (customerAdvance ?? 0) > 0)
                  ? 'Partially Paid'
                  : 'Pending'),
          'cash_payment_remarks': paymentType == PmPaymentType.cash ? cashPaymentRemarks?.trim() : null,
          'bank_name': paymentType == PmPaymentType.loan ? bankName?.trim() : null,
          'loan_application_date': paymentType == PmPaymentType.loan
              ? loanApplicationDate?.toIso8601String().split('T').first
              : null,
          'loan_application_status': paymentType == PmPaymentType.loan
              ? (loanApplicationStatus ?? 'Pending')
              : 'Pending',
          'applied_loan_amount': paymentType == PmPaymentType.loan ? appliedLoanAmount : null,
          'loan_remarks': paymentType == PmPaymentType.loan ? loanRemarks?.trim() : null,
          'remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
          'created_by': _currentUserId,
          'created_by_name': actorName,
          'updated_by': _currentUserId,
          'updated_by_name': actorName,
        })
        .select(
          '*, consumer_records!inner(id, name, mobile, consumer_no, address, village_city, system_capacity, assigned_staff, total_amount, paid_amount, pending_amount, loan_required, loan_status, loan_sanctioned_amount, deleted, is_merged)',
        )
        .single();

    final created = PmSuryaGharRegistration.fromJson(Map<String, dynamic>.from(regRes));

    if (paymentType == PmPaymentType.cash && (customerAdvance ?? 0) > 0) {
      await client.rpc('pm_sync_cash_advance_payment', params: {
        'p_registration_id': created.id,
        'p_advance_amount': customerAdvance,
        'p_payment_mode': 'Cash',
        'p_remarks': cashPaymentRemarks ?? 'Initial Cash Advance',
      });
    }

    return created;
  }

  Future<void> updateRegistrationDetails({
    required PmSuryaGharRegistration current,
    required String customerName,
    required String mobile,
    required String discomName,
    required String branchId,
    required String branchName,
    required String villageId,
    required String villageName,
    required String fullAddress,
    required String systemCapacity,
    DateTime? documentReceivedDate,
    DateTime? leadDate,
    String? assignedStaffId,
    String? assignedStaffName,
    String? salesPersonId,
    String? salesPersonName,
    String? subVendorId,
    String? subVendorName,
    String? sourceType,
    required String paymentType,
    String? remarks,
  }) async {
    final actorName = await _resolveActorName();

    await client.from('consumer_records').update({
      'name': customerName.trim(),
      'mobile': mobile.trim(),
      'address': fullAddress.trim(),
      'village_city': villageName.trim(),
      'system_capacity': systemCapacity.trim(),
      'assigned_staff': assignedStaffName?.trim(),
      'updated_by': _currentUserId,
    }).eq('id', current.customerId);

    await client.from('pm_surya_ghar_registrations').update({
      'discom_name': discomName.trim().isEmpty ? 'MSEDCL' : discomName.trim(),
      'branch_id': branchId,
      'branch_name': branchName.trim(),
      'village_id': villageId,
      'village_name': villageName.trim(),
      'full_address': fullAddress.trim(),
      'system_capacity': systemCapacity.trim(),
      'document_received_date': documentReceivedDate?.toIso8601String().split('T').first,
      'assigned_staff_id': assignedStaffId?.isEmpty == true ? null : assignedStaffId,
      'assigned_staff_name': assignedStaffName?.trim().isEmpty == true ? null : assignedStaffName?.trim(),
      if (salesPersonId != null)
        'sales_person_id': salesPersonId.isEmpty ? null : salesPersonId,
      if (salesPersonName != null)
        'sales_person_name': salesPersonName.trim().isEmpty ? null : salesPersonName.trim(),
      if (sourceType != null && sourceType.isNotEmpty) 'source_type': sourceType,
      'payment_type': paymentType,
      'remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
      'updated_by': _currentUserId,
      'updated_by_name': actorName,
    }).eq('id', current.id);
  }

  Future<void> updateWorkflowStatus({
    required PmSuryaGharRegistration registration,
    required String newStatus,
    String? remarks,
    String? portalRegistrationId,
    DateTime? registrationDate,
    String? registrationProofUrl,
    String? finalRemarks,
  }) async {
    final actorName = await _resolveActorName();

    if (newStatus == PmRegistrationStatus.registeredSuccessfully) {
      final settings = await fetchPortalSettings();
      final err = PmSuryaGharEngine.validateRegistrationCompletion(
        portalStatus: settings.portalStatus,
        portalRegistrationId: portalRegistrationId ?? registration.portalRegistrationId,
        registrationDate: registrationDate ?? registration.registrationDate,
        registrationProofUrl: registrationProofUrl ?? registration.registrationProofUrl,
      );
      if (err != null) {
        throw Exception(err);
      }
    }

    final payload = <String, dynamic>{
      'registration_status': newStatus,
      'updated_by': _currentUserId,
      'updated_by_name': actorName,
      if (remarks != null) 'remarks': remarks.trim(),
      if (portalRegistrationId != null) 'portal_registration_id': portalRegistrationId.trim(),
      if (registrationDate != null)
        'registration_date': registrationDate.toIso8601String().split('T').first,
      if (registrationProofUrl != null) 'registration_proof_url': registrationProofUrl.trim(),
      if (finalRemarks != null) 'final_remarks': finalRemarks.trim(),
    };

    if (newStatus == PmRegistrationStatus.registeredSuccessfully) {
      payload['registered_by'] = _currentUserId;
      payload['registered_by_name'] = actorName;
    }

    await client.from('pm_surya_ghar_registrations').update(payload).eq('id', registration.id);
  }

  /// Approves a verified lead from Office, advancing it to Ready for Registration
  /// (when portal is Open) or Waiting for Portal (when Closed/Paused).
  Future<void> approveLead({
    required PmSuryaGharRegistration registration,
    String? remarks,
  }) async {
    final settings = await fetchPortalSettings();
    final nextStatus = settings.isPortalOpen
        ? PmRegistrationStatus.readyForRegistration
        : PmRegistrationStatus.waitingForPortal;
    await updateWorkflowStatus(
      registration: registration,
      newStatus: nextStatus,
      remarks: remarks?.trim().isNotEmpty == true ? remarks!.trim() : 'Lead approved by Office',
    );
  }

  /// Assign or reassign Office Staff to a PM Surya Ghar lead.
  Future<void> assignStaffToLead({
    required String registrationId,
    String? assignedStaffId,
    String? assignedStaffName,
  }) async {
    final actorName = await _resolveActorName();
    await client.from('pm_surya_ghar_registrations').update({
      'assigned_staff_id': assignedStaffId?.isEmpty == true ? null : assignedStaffId,
      'assigned_staff_name': assignedStaffName?.trim().isEmpty == true ? null : assignedStaffName?.trim(),
      'updated_by': _currentUserId,
      'updated_by_name': actorName,
    }).eq('id', registrationId);
  }

  // ---------------------------------------------------------------------------
  // 4. CASH & LOAN MANAGEMENT (STRICTLY SEPARATE, NO DUPLICATE PAYMENTS)
  // ---------------------------------------------------------------------------

  Future<void> updateCashDetails({
    required PmSuryaGharRegistration registration,
    double? quotationAmount,
    double? customerAdvance,
    required String paymentStatus,
    String? paymentRemarks,
  }) async {
    final actorName = await _resolveActorName();

    await client.from('pm_surya_ghar_registrations').update({
      'payment_type': PmPaymentType.cash,
      'quotation_amount': quotationAmount,
      'customer_advance': customerAdvance,
      'cash_payment_status': paymentStatus,
      'cash_payment_remarks': paymentRemarks?.trim().isEmpty == true ? null : paymentRemarks?.trim(),
      'updated_by': _currentUserId,
      'updated_by_name': actorName,
    }).eq('id', registration.id);

    if ((customerAdvance ?? 0) > 0) {
      await client.rpc('pm_sync_cash_advance_payment', params: {
        'p_registration_id': registration.id,
        'p_advance_amount': customerAdvance,
        'p_payment_mode': 'Cash',
        'p_remarks': paymentRemarks ?? 'PM Surya Ghar Cash Advance',
      });
    }
  }

  /// Record an additional cash payment into existing `customer_payment_transactions`.
  Future<void> recordCashPaymentTransaction({
    required PmSuryaGharRegistration registration,
    required double amount,
    required String paymentMode,
    required DateTime paymentDate,
    String? referenceNumber,
    String? remarks,
  }) async {
    if (amount <= 0) throw Exception('Amount must be greater than zero.');
    final actorName = await _resolveActorName();

    // Prevent accidental duplicate payment entry on identical reference number
    if (referenceNumber != null && referenceNumber.trim().isNotEmpty) {
      final dup = await client
          .from('customer_payment_transactions')
          .select('id')
          .eq('customer_id', registration.customerId)
          .eq('reference_number', referenceNumber.trim())
          .eq('deleted', false)
          .maybeSingle();
      if (dup != null) {
        throw Exception('A payment with reference "${referenceNumber.trim()}" already exists.');
      }
    }

    await client.from('customer_payment_transactions').insert({
      'customer_id': registration.customerId,
      'consumer_no': registration.consumerNo,
      'amount': amount,
      'payment_date': paymentDate.toIso8601String().split('T').first,
      'payment_mode': paymentMode,
      'reference_number': referenceNumber?.trim().isEmpty == true ? null : referenceNumber?.trim(),
      'received_by': actorName,
      'remarks': remarks?.trim().isEmpty == true ? 'PM Surya Ghar Cash Payment' : remarks?.trim(),
      'payment_type': 'Payment',
      'status': 'Valid',
      'verification_status': 'Verified',
      'sync_status': 'Synced',
      'created_by': _currentUserId,
      'created_by_name': actorName,
    });
  }

  Future<List<Map<String, dynamic>>> fetchCustomerPaymentTransactions(String customerId) async {
    final res = await client
        .from('customer_payment_transactions')
        .select('*')
        .eq('customer_id', customerId)
        .eq('deleted', false)
        .order('payment_date', ascending: false);
    return (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> updateLoanDetails({
    required PmSuryaGharRegistration registration,
    String? bankName,
    DateTime? loanApplicationDate,
    required String loanApplicationStatus,
    double? appliedLoanAmount,
    required String loanSanctionStatus,
    double? sanctionedAmount,
    required String disbursementStatus,
    double? disbursedAmount,
    String? loanRemarks,
  }) async {
    final actorName = await _resolveActorName();

    // Note: Sanction and Disbursement remain strictly distinct fields.
    await client.from('pm_surya_ghar_registrations').update({
      'payment_type': PmPaymentType.loan,
      'bank_name': bankName?.trim().isEmpty == true ? null : bankName?.trim(),
      'loan_application_date': loanApplicationDate?.toIso8601String().split('T').first,
      'loan_application_status': loanApplicationStatus,
      'applied_loan_amount': appliedLoanAmount,
      'loan_sanction_status': loanSanctionStatus,
      'sanctioned_amount': sanctionedAmount,
      'disbursement_status': disbursementStatus,
      'disbursed_amount': disbursedAmount,
      'loan_remarks': loanRemarks?.trim().isEmpty == true ? null : loanRemarks?.trim(),
      'updated_by': _currentUserId,
      'updated_by_name': actorName,
    }).eq('id', registration.id);
  }

  // ---------------------------------------------------------------------------
  // 5. DUPLICATE CASES (SUBMIT & ADMIN RESOLVE)
  // ---------------------------------------------------------------------------

  Future<void> submitDuplicateCase({
    required PmDuplicateCheckResult conflict,
    required String consumerNo,
    required String proposedName,
    String? proposedMobile,
    String? proposedBranchId,
    String? proposedVillageId,
    String? reason,
    Map<String, dynamic> proposedPayload = const {},
  }) async {
    final actorName = await _resolveActorName();
    await client.from('pm_duplicate_cases').insert({
      'existing_customer_id': conflict.existingCustomerId,
      'existing_registration_id': conflict.existingRegistration?.id,
      'consumer_no': consumerNo.trim(),
      'normalized_consumer_no': ConsumerNoNormalizer.normalize(consumerNo),
      'proposed_customer_name': proposedName.trim(),
      'proposed_mobile': proposedMobile?.trim(),
      'proposed_branch_id': proposedBranchId,
      'proposed_village_id': proposedVillageId,
      'proposed_payload': proposedPayload,
      'reason': reason?.trim().isEmpty == true ? 'Duplicate Consumer Number review requested' : reason?.trim(),
      'status': 'Pending Review',
      'submitted_by': _currentUserId,
      'submitted_by_name': actorName,
    });
  }

  Future<List<PmDuplicateCase>> fetchDuplicateCases({String? status}) async {
    var q = client.from('pm_duplicate_cases').select('*');
    if (status != null && status.isNotEmpty) {
      q = q.eq('status', status);
    }
    final res = await q.order('created_at', ascending: false);
    return (res as List)
        .map((e) => PmDuplicateCase.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> resolveDuplicateCase({
    required PmDuplicateCase dupCase,
    required String resolutionStatus, // 'Linked Existing', 'Merged', 'Rejected', 'Approved Separate'
    String? resolutionNotes,
  }) async {
    final actorName = await _resolveActorName();
    await client.from('pm_duplicate_cases').update({
      'status': resolutionStatus,
      'reviewed_by': _currentUserId,
      'reviewed_by_name': actorName,
      'resolution_notes': resolutionNotes?.trim(),
      'resolved_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', dupCase.id);
  }

  // ---------------------------------------------------------------------------
  // 6. ALL-IN-ONE BULK DOCUMENT UPLOAD, CLASSIFICATION, VERIFICATION & HISTORY
  // ---------------------------------------------------------------------------

  Future<List<PmCustomerDocument>> fetchCustomerDocuments(String customerId) async {
    final res = await client
        .from('customer_documents')
        .select('*')
        .eq('customer_id', customerId)
        .eq('module_tag', 'pm_surya_ghar')
        .eq('is_current', true)
        .order('created_at', ascending: false);
    return (res as List)
        .map((e) => PmCustomerDocument.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<PmDocumentHistoryEntry>> fetchDocumentHistory(String customerId) async {
    final res = await client
        .from('customer_document_history')
        .select('*')
        .eq('customer_id', customerId)
        .order('acted_at', ascending: false);
    return (res as List)
        .map((e) => PmDocumentHistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<PmCustomerDocument> uploadCustomerDocument({
    required String customerId,
    required String consumerNo,
    required String fileName,
    required Uint8List bytes,
    String documentType = PmDocumentType.unclassified,
  }) async {
    final validationError = PmSuryaGharEngine.validateDocumentFile(
      fileName: fileName,
      byteLength: bytes.length,
    );
    if (validationError != null) {
      throw Exception(validationError);
    }

    final actorName = await _resolveActorName();
    final ext = fileName.split('.').last.toLowerCase();
    final mimeType = PmDocumentType.mimeTypeForExtension(ext);
    final sanitized = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_');
    final storagePath =
        'pm_surya_ghar/$customerId/${DateTime.now().millisecondsSinceEpoch}_$sanitized';

    await client.storage.from('customer-documents').uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );

    final publicUrl = client.storage.from('customer-documents').getPublicUrl(storagePath);

    final inserted = await client
        .from('customer_documents')
        .insert({
          'customer_id': customerId,
          'consumer_no': consumerNo,
          'document_type': documentType,
          'document_name': fileName,
          'file_url': publicUrl,
          'storage_path': storagePath,
          'mime_type': mimeType,
          'file_size': bytes.length,
          'source': 'PM Surya Ghar Upload',
          'module_tag': 'pm_surya_ghar',
          'verification_status': PmDocVerificationStatus.received,
          'is_current': true,
          'version_number': 1,
          'uploaded_by': _currentUserId,
          'uploaded_by_name': actorName,
        })
        .select()
        .single();

    final doc = PmCustomerDocument.fromJson(Map<String, dynamic>.from(inserted));

    await client.from('customer_document_history').insert({
      'document_id': doc.id,
      'customer_id': customerId,
      'action': 'UPLOADED',
      'new_document_type': documentType,
      'new_status': PmDocVerificationStatus.received,
      'file_name': fileName,
      'file_url': publicUrl,
      'acted_by': _currentUserId,
      'acted_by_name': actorName,
    });

    return doc;
  }

  Future<void> classifyDocument({
    required PmCustomerDocument doc,
    required String newDocumentType,
  }) async {
    final actorName = await _resolveActorName();
    await client.from('customer_documents').update({
      'document_type': newDocumentType,
    }).eq('id', doc.id);

    await client.from('customer_document_history').insert({
      'document_id': doc.id,
      'customer_id': doc.customerId,
      'action': 'CLASSIFIED',
      'previous_document_type': doc.documentType,
      'new_document_type': newDocumentType,
      'file_name': doc.documentName,
      'acted_by': _currentUserId,
      'acted_by_name': actorName,
    });
  }

  Future<PmCustomerDocument> replaceDocument({
    required PmCustomerDocument oldDoc,
    required String fileName,
    required Uint8List bytes,
    String? remarks,
  }) async {
    final validationError = PmSuryaGharEngine.validateDocumentFile(
      fileName: fileName,
      byteLength: bytes.length,
    );
    if (validationError != null) {
      throw Exception(validationError);
    }

    final actorName = await _resolveActorName();
    final ext = fileName.split('.').last.toLowerCase();
    final mimeType = PmDocumentType.mimeTypeForExtension(ext);
    final sanitized = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_');
    final storagePath =
        'pm_surya_ghar/${oldDoc.customerId}/${DateTime.now().millisecondsSinceEpoch}_v${oldDoc.versionNumber + 1}_$sanitized';

    await client.storage.from('customer-documents').uploadBinary(
          storagePath,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: false),
        );

    final publicUrl = client.storage.from('customer-documents').getPublicUrl(storagePath);

    final inserted = await client
        .from('customer_documents')
        .insert({
          'customer_id': oldDoc.customerId,
          'consumer_no': oldDoc.consumerNo,
          'document_type': oldDoc.documentType,
          'document_name': fileName,
          'file_url': publicUrl,
          'storage_path': storagePath,
          'mime_type': mimeType,
          'file_size': bytes.length,
          'source': 'PM Surya Ghar Replacement',
          'module_tag': 'pm_surya_ghar',
          'verification_status': PmDocVerificationStatus.received,
          'is_current': true,
          'version_number': oldDoc.versionNumber + 1,
          'uploaded_by': _currentUserId,
          'uploaded_by_name': actorName,
        })
        .select()
        .single();

    final newDoc = PmCustomerDocument.fromJson(Map<String, dynamic>.from(inserted));

    await client.from('customer_documents').update({
      'is_current': false,
      'replaced_by_id': newDoc.id,
    }).eq('id', oldDoc.id);

    await client.from('customer_document_history').insert({
      'document_id': newDoc.id,
      'customer_id': oldDoc.customerId,
      'action': 'REPLACED',
      'previous_document_type': oldDoc.documentType,
      'new_document_type': newDoc.documentType,
      'previous_status': oldDoc.verificationStatus,
      'new_status': PmDocVerificationStatus.received,
      'file_name': fileName,
      'file_url': publicUrl,
      'remarks': remarks?.trim().isEmpty == true
          ? 'Replaced v${oldDoc.versionNumber} (${oldDoc.documentName})'
          : remarks?.trim(),
      'acted_by': _currentUserId,
      'acted_by_name': actorName,
    });

    return newDoc;
  }

  Future<void> verifyDocument({
    required PmCustomerDocument doc,
    required String verificationStatus,
    String? verificationRemarks,
  }) async {
    final actorName = await _resolveActorName();
    await client.from('customer_documents').update({
      'verification_status': verificationStatus,
      'verification_remarks': verificationRemarks?.trim().isEmpty == true
          ? null
          : verificationRemarks?.trim(),
      'verified_by': _currentUserId,
      'verified_by_name': actorName,
      'verified_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', doc.id);

    final action = switch (verificationStatus) {
      PmDocVerificationStatus.verified => 'VERIFIED',
      PmDocVerificationStatus.rejected => 'REJECTED',
      PmDocVerificationStatus.reuploadRequired => 'REUPLOAD_REQUESTED',
      _ => 'STATUS_UPDATED',
    };

    await client.from('customer_document_history').insert({
      'document_id': doc.id,
      'customer_id': doc.customerId,
      'action': action,
      'new_document_type': doc.documentType,
      'previous_status': doc.verificationStatus,
      'new_status': verificationStatus,
      'file_name': doc.documentName,
      'remarks': verificationRemarks?.trim(),
      'acted_by': _currentUserId,
      'acted_by_name': actorName,
    });
  }

  Future<String> resolveAccessibleFileUrl(PmCustomerDocument doc) async {
    if (doc.storagePath != null && doc.storagePath!.isNotEmpty) {
      try {
        return await client.storage
            .from('customer-documents')
            .createSignedUrl(doc.storagePath!, 300);
      } catch (_) {}
    }
    return doc.fileUrl;
  }

  // ---------------------------------------------------------------------------
  // 7. AUDIT HISTORIES & CENTRALIZED NOTIFICATIONS
  // ---------------------------------------------------------------------------

  Future<List<PmStatusHistoryEntry>> fetchStatusHistory(String registrationId) async {
    final res = await client
        .from('pm_registration_status_history')
        .select('*')
        .eq('registration_id', registrationId)
        .order('changed_at', ascending: false);
    return (res as List)
        .map((e) => PmStatusHistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<PmPaymentTypeHistoryEntry>> fetchPaymentTypeHistory(String registrationId) async {
    final res = await client
        .from('pm_payment_type_history')
        .select('*')
        .eq('registration_id', registrationId)
        .order('changed_at', ascending: false);
    return (res as List)
        .map((e) => PmPaymentTypeHistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<AppNotificationItem>> fetchNotifications({
    String? moduleFilter = 'pm_surya_ghar',
    int limit = 50,
  }) async {
    final uid = _currentUserId;
    if (uid == null) return [];
    var q = client
        .from('app_notifications')
        .select('*')
        .eq('recipient_user_id', uid);
    if (moduleFilter != null && moduleFilter.isNotEmpty) {
      q = q.eq('module_name', moduleFilter);
    }
    final res = await q.order('created_at', ascending: false).limit(limit);
    return (res as List)
        .map((e) => AppNotificationItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> markNotificationRead(String notificationId) async {
    await client.from('app_notifications').update({
      'is_read': true,
      'read_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', notificationId);
  }

  Future<void> markAllNotificationsRead({String? moduleFilter = 'pm_surya_ghar'}) async {
    final uid = _currentUserId;
    if (uid == null) return;
    var q = client
        .from('app_notifications')
        .update({
          'is_read': true,
          'read_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('recipient_user_id', uid)
        .eq('is_read', false);
    if (moduleFilter != null && moduleFilter.isNotEmpty) {
      q = q.eq('module_name', moduleFilter);
    }
    await q;
  }

  /// Subscribe to live Postgres changes for PM Surya Ghar tables.
  RealtimeChannel subscribeToPmUpdates(VoidCallback onAnyChange) {
    final channel = client.channel('pm_surya_ghar_live_${DateTime.now().millisecondsSinceEpoch}');
    for (final table in const [
      'pm_surya_ghar_registrations',
      'pm_surya_ghar_settings',
      'customer_documents',
      'app_notifications',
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
