import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:siya_shared/siya_shared.dart';
import 'supabase_service.dart';

/// Database Service handling all Sub-Vendor operations, site assignments,
/// dynamic material tracking, GST calculations, and financial settlements.
class SubVendorService {
  static SupabaseClient get _client => SupabaseService.client;

  // ============================================================================
  // 1. VENDOR ACCOUNT MANAGEMENT (ADMIN)
  // ============================================================================

  /// Fetch all registered sub-vendors
  static Future<List<SubVendor>> fetchAllVendors() async {
    try {
      final response = await _client
          .from('sub_vendors')
          .select('*')
          .order('name', ascending: true);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) => SubVendor.fromJson(json as Map<String, dynamic>)).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchAllVendors: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch single sub-vendor by ID
  static Future<SubVendor?> fetchVendorById(String id) async {
    try {
      final response = await _client
          .from('sub_vendors')
          .select('*')
          .eq('id', id)
          .maybeSingle();

      if (response == null) return null;
      return SubVendor.fromJson(response as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Error in SubVendorService.fetchVendorById: $e');
      return null;
    }
  }

  /// Fetch sub-vendor profile associated with the currently signed-in user
  static Future<SubVendor?> fetchCurrentVendorProfile() async {
    final user = SupabaseService.currentUser;
    if (user == null) return null;

    try {
      // 1. Try match by auth_user_id
      final response = await _client
          .from('sub_vendors')
          .select('*')
          .eq('auth_user_id', user.id)
          .maybeSingle();

      if (response != null) {
        return SubVendor.fromJson(response as Map<String, dynamic>);
      }

      // 2. Fallback: match by email or mobile
      final profile = await SupabaseService.fetchProfile(user.id);
      final mobile = profile?['mobile'] as String?;
      final email = user.email;

      if (mobile != null && mobile.trim().isNotEmpty) {
        final byMobile = await _client
            .from('sub_vendors')
            .select('*')
            .eq('mobile', mobile.trim())
            .maybeSingle();
        if (byMobile != null) {
          return SubVendor.fromJson(byMobile as Map<String, dynamic>);
        }
      }

      if (email != null && email.trim().isNotEmpty) {
        final byEmail = await _client
            .from('sub_vendors')
            .select('*')
            .eq('email', email.trim().toLowerCase())
            .maybeSingle();
        if (byEmail != null) {
          return SubVendor.fromJson(byEmail as Map<String, dynamic>);
        }
      }

      return null;
    } catch (e) {
      debugPrint('Error in SubVendorService.fetchCurrentVendorProfile: $e');
      return null;
    }
  }

  /// Create a new Sub-Vendor account via Admin RPC
  static Future<String> createVendor({
    required String vendorCode,
    required String name,
    required String mobile,
    required String password,
    String? contactPerson,
    String? email,
    String? address,
    String? panNumber,
    String? gstNumber,
    String? bankName,
    String? accountNumber,
    String? ifscCode,
    String? upiId,
    double defaultRatePerKw = 1000.0,
    String? notes,
  }) async {
    try {
      final effectiveEmail = (email != null && email.trim().isNotEmpty)
          ? email.trim()
          : '${mobile.trim()}@vendor.siyasolar.com';

      // 1. Call admin_create_sub_vendor RPC
      try {
        final rpcResult = await _client.rpc('admin_create_sub_vendor', params: {
          'p_vendor_code': vendorCode.trim().toUpperCase(),
          'p_name': name.trim(),
          'p_mobile': mobile.trim(),
          'p_password': password.trim(),
          'p_contact_person': contactPerson?.trim().isEmpty == true ? null : contactPerson?.trim(),
          'p_email': effectiveEmail,
          'p_address': address?.trim().isEmpty == true ? null : address?.trim(),
          'p_pan_number': panNumber?.trim().isEmpty == true ? null : panNumber?.trim(),
          'p_gst_number': gstNumber?.trim().isEmpty == true ? null : gstNumber?.trim(),
          'p_bank_name': bankName?.trim().isEmpty == true ? null : bankName?.trim(),
          'p_account_number': accountNumber?.trim().isEmpty == true ? null : accountNumber?.trim(),
          'p_ifsc_code': ifscCode?.trim().isEmpty == true ? null : ifscCode?.trim(),
          'p_upi_id': upiId?.trim().isEmpty == true ? null : upiId?.trim(),
          'p_default_rate_per_kw': defaultRatePerKw,
          'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
        });

        return rpcResult.toString();
      } catch (rpcError) {
        final errStr = rpcError.toString();
        if (errStr.contains('already in use') ||
            errStr.contains('already exists') ||
            errStr.contains('Unauthorized') ||
            errStr.contains('Password must be')) {
          rethrow;
        }
        debugPrint('admin_create_sub_vendor RPC unavailable or failed, falling back to direct table insert: $rpcError');
      }

      // 2. Fallback: Direct table insert into sub_vendors
      final newVendor = SubVendor(
        id: '',
        vendorCode: vendorCode.trim().toUpperCase(),
        name: name.trim(),
        contactPerson: contactPerson?.trim(),
        mobile: mobile.trim(),
        email: effectiveEmail,
        address: address?.trim(),
        panNumber: panNumber?.trim(),
        gstNumber: gstNumber?.trim(),
        bankName: bankName?.trim(),
        accountNumber: accountNumber?.trim(),
        ifscCode: ifscCode?.trim(),
        upiId: upiId?.trim(),
        defaultRatePerKw: defaultRatePerKw,
        notes: notes?.trim(),
        createdBy: SupabaseService.currentUser?.id,
      );

      final insertData = newVendor.toJson()..remove('id');
      final res = await _client.from('sub_vendors').insert(insertData).select('id').single();
      return res['id'] as String;
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.createVendor: $e\n$stack');
      rethrow;
    }
  }

  /// Update Sub-Vendor profile
  static Future<void> updateVendor(SubVendor vendor) async {
    try {
      final updateData = vendor.toJson();
      updateData['updated_at'] = DateTime.now().toIso8601String();
      updateData['updated_by'] = SupabaseService.currentUser?.id;

      await _client
          .from('sub_vendors')
          .update(updateData)
          .eq('id', vendor.id);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.updateVendor: $e\n$stack');
      rethrow;
    }
  }

  /// Toggle vendor account active / inactive / blocked
  static Future<void> toggleVendorStatus(String vendorId, String status) async {
    try {
      // 1. Try RPC
      try {
        await _client.rpc('admin_set_vendor_status', params: {
          'p_vendor_id': vendorId,
          'p_status': status,
        });
        return;
      } catch (rpcError) {
        debugPrint('admin_set_vendor_status RPC failed, using fallback: $rpcError');
      }

      // 2. Fallback direct update
      final isActive = status.toLowerCase() == 'active';
      await _client.from('sub_vendors').update({
        'status': status,
        'is_active': isActive,
        'updated_at': DateTime.now().toIso8601String(),
        'updated_by': SupabaseService.currentUser?.id,
      }).eq('id', vendorId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.toggleVendorStatus: $e\n$stack');
      rethrow;
    }
  }

  /// Reset password OR create/link auth login account for an existing Sub-Vendor
  static Future<Map<String, dynamic>?> resetOrLinkVendorLogin({
    required String vendorId,
    String? authUserId,
    required String newPassword,
  }) async {
    try {
      try {
        final rpcRes = await _client.rpc('admin_reset_or_link_sub_vendor_login', params: {
          'p_vendor_id': vendorId,
          'p_new_password': newPassword.trim(),
        });
        if (rpcRes is Map) {
          return Map<String, dynamic>.from(rpcRes);
        }
        return null;
      } catch (rpcError) {
        final errStr = rpcError.toString();
        if (errStr.contains('Unauthorized') ||
            errStr.contains('Password must be') ||
            errStr.contains('not found')) {
          rethrow;
        }
        if (authUserId != null && authUserId.isNotEmpty) {
          await resetVendorPassword(authUserId: authUserId, newPassword: newPassword);
          return null;
        }
        rethrow;
      }
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.resetOrLinkVendorLogin: $e\n$stack');
      rethrow;
    }
  }

  /// Reset vendor password via Admin RPC
  static Future<void> resetVendorPassword({
    required String authUserId,
    required String newPassword,
  }) async {
    try {
      await _client.rpc('admin_set_user_password', params: {
        'p_target_user_id': authUserId,
        'p_new_password': newPassword.trim(),
      });
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.resetVendorPassword: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 2. SITE ASSIGNMENT MANAGEMENT
  // ============================================================================

  /// Fetch site assignments (Optionally filtered by vendorId)
  static Future<List<VendorSiteAssignment>> fetchAssignments({
    String? vendorId,
    String? status,
  }) async {
    try {
      var query = _client.from('vendor_site_assignments').select('''
        *,
        consumer_records!customer_id (
          id,
          consumer_no,
          name,
          mobile,
          address,
          status,
          system_capacity,
          total_amount,
          paid_amount,
          installation_status,
          loan_required,
          loan_status,
          loan_sub_stage,
          payment_due_date,
          additional_paid_amount
        ),
        sub_vendors!vendor_id (
          id,
          vendor_code,
          name,
          mobile
        )
      ''');

      if (vendorId != null && vendorId.isNotEmpty) {
        query = query.eq('vendor_id', vendorId);
      }

      if (status != null && status.isNotEmpty && status != 'All') {
        query = query.eq('status', status);
      }

      final response = await query.order('assigned_date', ascending: false);
      final List<dynamic> data = response as List<dynamic>;

      return data.map((json) {
        return VendorSiteAssignment.fromJson(json as Map<String, dynamic>);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchAssignments: $e\n$stack');
      rethrow;
    }
  }

  /// Assign a customer site to a sub-vendor
  static Future<VendorSiteAssignment> assignSiteToVendor({
    required String vendorId,
    required String customerId,
    required double siteCapacityKw,
    double ratePerKw = 1000.0,
    double otherExpenses = 0.0,
    String? expenseRemarks,
    String? notes,
    DateTime? assignedDate,
  }) async {
    try {
      final vendorCharges = double.parse((siteCapacityKw * ratePerKw).toStringAsFixed(2));
      final date = assignedDate ?? DateTime.now();

      final insertData = {
        'vendor_id': vendorId,
        'customer_id': customerId,
        'assigned_date': date.toIso8601String().split('T').first,
        'site_capacity_kw': siteCapacityKw,
        'rate_per_kw': ratePerKw,
        'vendor_charges': vendorCharges,
        'other_expenses': otherExpenses,
        if (expenseRemarks != null) 'expense_remarks': expenseRemarks.trim(),
        'status': 'Assigned',
        if (notes != null) 'notes': notes.trim(),
        'created_by': SupabaseService.currentUser?.id,
      };

      final response = await _client
          .from('vendor_site_assignments')
          .insert(insertData)
          .select('''
            *,
            consumer_records!customer_id (
              id, consumer_no, name, mobile, address, status, system_capacity, total_amount, paid_amount
            ),
            sub_vendors!vendor_id (
              id, vendor_code, name, mobile
            )
          ''')
          .single();

      return VendorSiteAssignment.fromJson(response as Map<String, dynamic>);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.assignSiteToVendor: $e\n$stack');
      rethrow;
    }
  }

  /// Update assignment status (e.g. 'In Progress', 'Completed', 'Settled')
  static Future<void> updateAssignmentStatus(
    String assignmentId,
    String status, {
    DateTime? completionDate,
    String? notes,
  }) async {
    try {
      final updateData = <String, dynamic>{
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
        'updated_by': SupabaseService.currentUser?.id,
      };

      if (status.toLowerCase() == 'completed' || completionDate != null) {
        updateData['completion_date'] =
            (completionDate ?? DateTime.now()).toIso8601String().split('T').first;
      }

      if (notes != null) {
        updateData['notes'] = notes.trim();
      }

      await _client
          .from('vendor_site_assignments')
          .update(updateData)
          .eq('id', assignmentId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.updateAssignmentStatus: $e\n$stack');
      rethrow;
    }
  }

  /// Soft-unassign (cancel) an active site assignment while preserving full audit history.
  static Future<void> unassignSite({
    required VendorSiteAssignment assignment,
    required String reason,
  }) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Please provide an unassignment reason.');
    }
    if (assignment.status.toLowerCase() == 'cancelled') {
      throw StateError('This site is already unassigned.');
    }

    final now = DateTime.now();
    final dateTag = now.toIso8601String().split('T').first;
    final updatedNotes = '${assignment.notes ?? ''}\n[Unassigned by Admin on $dateTag: $trimmed]'.trim();

    await _client.from('vendor_site_assignments').update({
      'status': 'Cancelled',
      'notes': updatedNotes,
      'updated_by': SupabaseService.currentUser?.id,
      'updated_at': now.toUtc().toIso8601String(),
    }).eq('id', assignment.id);

    try {
      await _client.from('sub_vendor_transaction_audit').insert({
        'vendor_id': assignment.vendorId,
        'entity_type': 'SITE_ASSIGNMENT',
        'entity_id': assignment.id,
        if (assignment.consumerNo != null && assignment.consumerNo!.trim().isNotEmpty)
          'reference_number': assignment.consumerNo!.trim(),
        'action': 'CANCEL',
        'reason': trimmed,
        'previous_values': {
          'vendor_id': assignment.vendorId,
          'vendor_name': assignment.vendorName,
          'customer_id': assignment.customerId,
          'customer_name': assignment.customerName,
          'status': assignment.status,
        },
        'new_values': {
          'status': 'Cancelled',
          'reason': trimmed,
        },
        'performed_by': SupabaseService.currentUser?.id,
      });
    } catch (e) {
      debugPrint('Notice: audit insert on unassignSite: $e');
    }
  }

  /// Approve or unlock financial entries for a site assignment
  static Future<void> approveSiteFinancials(String assignmentId, bool approved) async {
    try {
      final updateData = <String, dynamic>{
        'financial_approved': approved,
        'financial_approved_by': approved ? SupabaseService.currentUser?.id : null,
        'financial_approved_at': approved ? DateTime.now().toIso8601String() : null,
        'updated_at': DateTime.now().toIso8601String(),
        'updated_by': SupabaseService.currentUser?.id,
      };

      await _client
          .from('vendor_site_assignments')
          .update(updateData)
          .eq('id', assignmentId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.approveSiteFinancials: $e\n$stack');
      rethrow;
    }
  }

  /// Approve final settlement for a site assignment
  static Future<void> approveSiteSettlement(String assignmentId, bool approved) async {
    try {
      final updateData = <String, dynamic>{
        'settlement_approved': approved,
        'settlement_approved_by': approved ? SupabaseService.currentUser?.id : null,
        'settlement_approved_at': approved ? DateTime.now().toIso8601String() : null,
        if (approved) 'status': 'Settled',
        'updated_at': DateTime.now().toIso8601String(),
        'updated_by': SupabaseService.currentUser?.id,
      };

      await _client
          .from('vendor_site_assignments')
          .update(updateData)
          .eq('id', assignmentId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.approveSiteSettlement: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 3. DYNAMIC MATERIAL ISSUES & RETURNS (WITH 5% & 18% GST)
  // ============================================================================

  /// Fetch all material transactions for a specific site assignment
  static Future<List<VendorMaterialTransaction>> fetchSiteMaterials(String assignmentId) async {
    try {
      final response = await _client
          .from('vendor_material_transactions')
          .select('*')
          .eq('assignment_id', assignmentId)
          .order('transaction_date', ascending: true);

      final List<dynamic> data = response as List<dynamic>;
      return data
          .map((json) => VendorMaterialTransaction.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchSiteMaterials: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch all material transactions for a vendor across all their sites
  static Future<List<VendorMaterialTransaction>> fetchVendorMaterials(String vendorId) async {
    try {
      final response = await _client
          .from('vendor_material_transactions')
          .select('*')
          .eq('vendor_id', vendorId)
          .order('transaction_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data
          .map((json) => VendorMaterialTransaction.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorMaterials: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch all material transactions across ALL sub-vendors centrally
  static Future<List<VendorMaterialTransaction>> fetchAllVendorMaterials() async {
    try {
      final response = await _client
          .from('vendor_material_transactions')
          .select('*')
          .order('transaction_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data
          .map((json) => VendorMaterialTransaction.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchAllVendorMaterials: $e\n$stack');
      rethrow;
    }
  }

  /// Record a material issue or return
  static Future<VendorMaterialTransaction> recordMaterialTransaction(
    VendorMaterialTransaction tx,
  ) async {
    try {
      final insertData = tx.toJson()..remove('id');
      insertData['created_by'] = SupabaseService.currentUser?.id;

      final response = await _client
          .from('vendor_material_transactions')
          .insert(insertData)
          .select()
          .single();

      return VendorMaterialTransaction.fromJson(response as Map<String, dynamic>);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.recordMaterialTransaction: $e\n$stack');
      rethrow;
    }
  }

  /// Re-link a site material issue/return transaction to another assigned site (or customer)
  static Future<void> relinkMaterialTransactionSite({
    required String txId,
    required VendorSiteAssignment assignment,
  }) async {
    try {
      await _client.from('vendor_material_transactions').update({
        'assignment_id': assignment.id,
        'customer_id': assignment.customerId,
        'vendor_id': assignment.vendorId,
      }).eq('id', txId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.relinkMaterialTransactionSite: $e\n$stack');
      rethrow;
    }
  }

  /// Delete a material transaction (if not locked by approval)
  static Future<void> deleteMaterialTransaction(String txId) async {
    try {
      await _client
          .from('vendor_material_transactions')
          .delete()
          .eq('id', txId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.deleteMaterialTransaction: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 4. VENDOR PAYOUTS & DISBURSEMENTS
  // ============================================================================

  /// Fetch payouts for a vendor
  static Future<List<VendorPayout>> fetchVendorPayouts(String vendorId) async {
    try {
      final response = await _client
          .from('vendor_payouts')
          .select('''
            *,
            vendor_site_assignments!assignment_id (
              consumer_records!customer_id (
                consumer_no,
                name
              )
            )
          ''')
          .eq('vendor_id', vendorId)
          .order('payout_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) {
        final map = Map<String, dynamic>.from(json as Map);
        final assignment = map['vendor_site_assignments'] as Map<String, dynamic>?;
        final customer = assignment?['consumer_records'] as Map<String, dynamic>?;
        if (customer != null) {
          map['consumer_no'] = customer['consumer_no'];
          map['customer_name'] = customer['name'];
        }
        return VendorPayout.fromJson(map);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorPayouts: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch all vendor payouts across ALL sub-vendors centrally
  static Future<List<VendorPayout>> fetchAllVendorPayouts() async {
    try {
      final response = await _client
          .from('vendor_payouts')
          .select('''
            *,
            vendor_site_assignments!assignment_id (
              consumer_records!customer_id (
                consumer_no,
                name
              )
            )
          ''')
          .order('payout_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) {
        final map = Map<String, dynamic>.from(json as Map);
        final assignment = map['vendor_site_assignments'] as Map<String, dynamic>?;
        final customer = assignment?['consumer_records'] as Map<String, dynamic>?;
        if (customer != null) {
          map['consumer_no'] = customer['consumer_no'];
          map['customer_name'] = customer['name'];
        }
        return VendorPayout.fromJson(map);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchAllVendorPayouts: $e\n$stack');
      rethrow;
    }
  }

  /// Record a payout disbursement to a sub-vendor (with duplicate UTR guard & paise rounding)
  static Future<VendorPayout> recordVendorPayout(VendorPayout payout) async {
    try {
      final cleanRef = payout.referenceNumber?.trim();
      if (cleanRef != null && cleanRef.isNotEmpty) {
        final dupPayouts = await _client
            .from('vendor_payouts')
            .select('id, reference_number, status')
            .eq('vendor_id', payout.vendorId)
            .ilike('reference_number', cleanRef)
            .not('status', 'in', '("Cancelled","Rejected")');
        if ((dupPayouts as List<dynamic>).isNotEmpty) {
          throw Exception(
            'Duplicate Transaction/UTR Reference "$cleanRef" already exists in Vendor Payouts.',
          );
        }
        final dupLedger = await _client
            .from('sub_vendor_account_ledger')
            .select('id, reference_number')
            .eq('vendor_id', payout.vendorId)
            .eq('status', 'Active')
            .ilike('reference_number', cleanRef);
        if ((dupLedger as List<dynamic>).isNotEmpty) {
          throw Exception(
            'Duplicate Transaction/UTR Reference "$cleanRef" already exists in Sub-Vendor Account Ledger.',
          );
        }
      }

      final insertData = payout.toJson()..remove('id');
      insertData['amount'] = SubVendorFinancialEngine.round2(payout.amount);
      if (cleanRef != null) {
        insertData['reference_number'] = cleanRef;
      }
      insertData['created_by'] = SupabaseService.currentUser?.id;

      final response = await _client
          .from('vendor_payouts')
          .insert(insertData)
          .select()
          .single();

      return VendorPayout.fromJson(response as Map<String, dynamic>);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.recordVendorPayout: $e\n$stack');
      rethrow;
    }
  }

  /// Delete an individual vendor payout / advance record
  static Future<void> deleteVendorPayout(String payoutId) async {
    try {
      await _client.from('vendor_payouts').delete().eq('id', payoutId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.deleteVendorPayout: $e\n$stack');
      rethrow;
    }
  }

  /// Clear / delete all trial records for a specific site assignment
  static Future<void> clearSiteTrialData(String assignmentId) async {
    try {
      await _client.from('vendor_payouts').delete().eq('assignment_id', assignmentId);
      await _client.from('vendor_settlements').delete().eq('assignment_id', assignmentId);
      await _client.from('vendor_customer_payments').delete().eq('assignment_id', assignmentId);
      await _client.from('vendor_material_transactions').delete().eq('assignment_id', assignmentId);
      await _client.from('vendor_gst_recoveries').delete().eq('assignment_id', assignmentId);
      await _client.from('vendor_site_assignments').delete().eq('id', assignmentId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.clearSiteTrialData: $e\n$stack');
      rethrow;
    }
  }

  /// Reset / wipe all trial records for an entire sub-vendor (resets vendor balance to ₹0)
  static Future<void> clearVendorTrialData(String vendorId) async {
    try {
      await _client.from('vendor_payouts').delete().eq('vendor_id', vendorId);
      await _client.from('vendor_settlements').delete().eq('vendor_id', vendorId);
      await _client.from('vendor_customer_payments').delete().eq('vendor_id', vendorId);
      await _client.from('vendor_material_transactions').delete().eq('vendor_id', vendorId);
      await _client.from('vendor_gst_recoveries').delete().eq('vendor_id', vendorId);
      await _client.from('vendor_site_assignments').delete().eq('vendor_id', vendorId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.clearVendorTrialData: $e\n$stack');
      rethrow;
    }
  }

  /// Complete reset of entire Sub-Vendor trial module (all test data wiped)
  static Future<void> clearEntireSubVendorModuleTrialData() async {
    try {
      await _client.from('vendor_payouts').delete().neq('id', '00000000-0000-0000-0000-000000000000');
      await _client.from('vendor_settlements').delete().neq('id', '00000000-0000-0000-0000-000000000000');
      await _client.from('vendor_customer_payments').delete().neq('id', '00000000-0000-0000-0000-000000000000');
      await _client.from('vendor_material_transactions').delete().neq('id', '00000000-0000-0000-0000-000000000000');
      await _client.from('vendor_gst_recoveries').delete().neq('id', '00000000-0000-0000-0000-000000000000');
      await _client.from('vendor_site_assignments').delete().neq('id', '00000000-0000-0000-0000-000000000000');
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.clearEntireSubVendorModuleTrialData: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 5. FINANCIAL CALCULATIONS & SUMMARY ENGINE
  // ============================================================================

  /// Calculates dynamic financial details for a single site assignment
  static Future<SiteFinancialDetail> getSiteFinancialDetail(
    VendorSiteAssignment assignment,
  ) async {
    try {
      final results = await Future.wait([
        fetchSiteMaterials(assignment.id),
        fetchVendorPayouts(assignment.vendorId),
        fetchCustomerPayments(assignmentId: assignment.id),
        fetchVendorGstRecoveries(assignment.vendorId),
        fetchAssignments(vendorId: assignment.vendorId),
        () async {
          try {
            final moRes = await _client
                .from('sub_vendor_material_outwards')
                .select('*, sub_vendor_material_outward_items(*)')
                .eq('assignment_id', assignment.id)
                .eq('status', 'Active');
            return (moRes as List<dynamic>)
                .map((e) => SubVendorMaterialOutward.fromJson(e as Map<String, dynamic>))
                .toList();
          } catch (_) {
            return <SubVendorMaterialOutward>[];
          }
        }(),
      ]);
      final materials = results[0] as List<VendorMaterialTransaction>;
      final payouts = results[1] as List<VendorPayout>;
      final customerPayments = results[2] as List<VendorCustomerPayment>;
      final gstRecoveries = results[3] as List<VendorGstRecovery>;
      final vendorAssignments = results[4] as List<VendorSiteAssignment>;
      final siteOutwards = results[5] as List<SubVendorMaterialOutward>;
      final bool isSingleActiveSite = SubVendorFinancialEngine.filterActiveAssignments(
            vendorAssignments,
            vendorId: assignment.vendorId,
          ).length ==
          1;
      final combinedSiteMaterials = [
        ...materials,
        ...SubVendorFinancialEngine.outwardItemsAsSiteTransactions(
          siteOutwards,
          assignmentIdFilter: assignment.id,
        ),
      ];
      return SiteFinancialDetail.compute(
        assignment: assignment,
        materials: combinedSiteMaterials,
        payouts: payouts
            .where((p) =>
                (p.assignmentId == assignment.id ||
                    (isSingleActiveSite && p.assignmentId == null)) &&
                SubVendorFinancialEngine.isDisbursedPayout(p))
            .toList(),
        customerPayments: customerPayments,
        gstRecoveries: gstRecoveries,
        includeUnlinkedPayouts: isSingleActiveSite,
      );
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.getSiteFinancialDetail: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch active unallocated Material Outwards & non-duplicated direct ledger payments/advances
  /// for a sub-vendor (or all vendors if vendorId is null/empty).
  static Future<Map<String, double>> fetchVendorCentralLedgerExtras({
    String? vendorId,
    Set<String> knownRawIds = const {},
  }) async {
    int outwardCostP = 0;
    int directPaymentsP = 0;
    int directAdvancesGivenP = 0;
    int directAdvanceRefundsP = 0;

    final Set<String> outwardIds = {};
    final Set<String> outwardNumbers = {};
    try {
      var moQuery = _client
          .from('sub_vendor_material_outwards')
          .select('id, vendor_id, outward_number, total_value, status, assignment_id')
          .eq('status', 'Active');
      if (vendorId != null && vendorId.isNotEmpty) {
        moQuery = moQuery.eq('vendor_id', vendorId);
      }
      final moRes = await moQuery;
      for (final row in (moRes as List<dynamic>)) {
        final map = row as Map<String, dynamic>;
        final id = map['id'] as String? ?? '';
        final outNo = (map['outward_number'] as String? ?? '').trim().toUpperCase();
        if (id.isNotEmpty) outwardIds.add(id);
        if (outNo.isNotEmpty) outwardNumbers.add(outNo);
        // Only count unallocated outwards (assignment_id IS NULL) in central cost
        if (map['assignment_id'] == null) {
          outwardCostP += SubVendorFinancialEngine.toPaise(
              (map['total_value'] as num?)?.toDouble() ?? 0.0);
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchVendorCentralLedgerExtras outwards ($e)');
    }

    try {
      var ledgerQuery = _client
          .from('sub_vendor_account_ledger')
          .select('id, vendor_id, transaction_type, reference_number, credit_amount, debit_amount, reference_id, status')
          .eq('status', 'Active');
      if (vendorId != null && vendorId.isNotEmpty) {
        ledgerQuery = ledgerQuery.eq('vendor_id', vendorId);
      }
      final ledgerRes = await ledgerQuery;
      final Set<String> allKnownRefs = {...knownRawIds, ...outwardIds};
      for (final row in (ledgerRes as List<dynamic>)) {
        final map = row as Map<String, dynamic>;
        final rowId = (map['id'] as String? ?? '');
        if (rowId.startsWith('cp_') ||
            rowId.startsWith('cpt_') ||
            rowId.startsWith('a_coll_') ||
            rowId.startsWith('vp_') ||
            rowId.startsWith('vmt_') ||
            rowId.startsWith('mo_')) {
          continue;
        }
        final refId = map['reference_id'] as String?;
        if (refId != null && allKnownRefs.contains(refId)) continue;
        final tType = (map['transaction_type'] as String? ?? '').toUpperCase();
        final refNo = (map['reference_number'] as String? ?? '').trim().toUpperCase();
        if (tType == 'MATERIAL_OUTWARD' && refNo.isNotEmpty && outwardNumbers.contains(refNo)) {
          continue;
        }
        final credit = (map['credit_amount'] as num?)?.toDouble() ?? 0.0;
        final debit = (map['debit_amount'] as num?)?.toDouble() ?? 0.0;
        if (tType == 'MATERIAL_PAYMENT') {
          directPaymentsP += SubVendorFinancialEngine.toPaise(credit > 0.001 ? credit : debit);
        } else if (tType == 'ADVANCE_GIVEN') {
          directAdvancesGivenP += SubVendorFinancialEngine.toPaise(debit > 0.001 ? debit : credit);
        } else if (tType == 'ADVANCE_REFUND') {
          directAdvanceRefundsP += SubVendorFinancialEngine.toPaise(credit > 0.001 ? credit : debit);
        } else if (tType == 'MATERIAL_OUTWARD') {
          outwardCostP += SubVendorFinancialEngine.toPaise(debit > 0.001 ? debit : credit);
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchVendorCentralLedgerExtras ledger ($e)');
    }

    return {
      'materialOutwardCost': SubVendorFinancialEngine.fromPaise(outwardCostP),
      'directVendorPayments': SubVendorFinancialEngine.fromPaise(directPaymentsP),
      'directAdvancesGiven': SubVendorFinancialEngine.fromPaise(directAdvancesGivenP),
      'directAdvanceRefunds': SubVendorFinancialEngine.fromPaise(directAdvanceRefundsP),
    };
  }

  /// Fetch centralized unallocated Outwards & non-duplicated direct ledger payments/advances
  /// grouped by vendorId across ALL sub-vendors in just two queries.
  static Future<Map<String, Map<String, double>>> fetchAllVendorCentralLedgerExtras({
    Set<String> knownRawIds = const {},
  }) async {
    final Map<String, Map<String, double>> byVendor = {};
    final Set<String> outwardIds = {};
    final Set<String> outwardVendorKeys = {};

    Map<String, double> _bucket(String vid) => byVendor.putIfAbsent(vid, () => {
      'materialOutwardCost': 0.0,
      'directVendorPayments': 0.0,
      'directAdvancesGiven': 0.0,
      'directAdvanceRefunds': 0.0,
    });

    try {
      final moRes = await _client
          .from('sub_vendor_material_outwards')
          .select('id, vendor_id, outward_number, total_value, status, assignment_id')
          .eq('status', 'Active');
      for (final row in (moRes as List<dynamic>)) {
        final map = row as Map<String, dynamic>;
        final vid = map['vendor_id'] as String? ?? '';
        final id = map['id'] as String? ?? '';
        final outNo = (map['outward_number'] as String? ?? '').trim().toUpperCase();
        if (vid.isEmpty) continue;
        if (id.isNotEmpty) outwardIds.add(id);
        if (outNo.isNotEmpty) outwardVendorKeys.add('$vid::$outNo');
        // Only count unallocated outwards (assignment_id IS NULL) in central cost
        if (map['assignment_id'] == null) {
          final b = _bucket(vid);
          b['materialOutwardCost'] = (b['materialOutwardCost'] ?? 0.0) +
              ((map['total_value'] as num?)?.toDouble() ?? 0.0);
        } else {
          // Still track the outward for deduplication even when site-allocated
          _bucket(vid);
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchAllVendorCentralLedgerExtras outwards ($e)');
    }

    try {
      final ledgerRes = await _client
          .from('sub_vendor_account_ledger')
          .select('id, vendor_id, transaction_type, reference_number, credit_amount, debit_amount, reference_id, status')
          .eq('status', 'Active');
      final Set<String> allKnownRefs = {...knownRawIds, ...outwardIds};
      for (final row in (ledgerRes as List<dynamic>)) {
        final map = row as Map<String, dynamic>;
        final vid = map['vendor_id'] as String? ?? '';
        if (vid.isEmpty) continue;
        final rowId = (map['id'] as String? ?? '');
        if (rowId.startsWith('cp_') ||
            rowId.startsWith('cpt_') ||
            rowId.startsWith('a_coll_') ||
            rowId.startsWith('vp_') ||
            rowId.startsWith('vmt_') ||
            rowId.startsWith('mo_')) {
          continue;
        }
        final refId = map['reference_id'] as String?;
        if (refId != null && allKnownRefs.contains(refId)) continue;
        final tType = (map['transaction_type'] as String? ?? '').toUpperCase();
        final refNo = (map['reference_number'] as String? ?? '').trim().toUpperCase();
        if (tType == 'MATERIAL_OUTWARD' && refNo.isNotEmpty && outwardVendorKeys.contains('$vid::$refNo')) {
          continue;
        }
        final credit = (map['credit_amount'] as num?)?.toDouble() ?? 0.0;
        final debit = (map['debit_amount'] as num?)?.toDouble() ?? 0.0;
        final b = _bucket(vid);
        if (tType == 'MATERIAL_PAYMENT') {
          b['directVendorPayments'] = SubVendorFinancialEngine.round2(
              (b['directVendorPayments'] ?? 0.0) + (credit > 0.001 ? credit : debit));
        } else if (tType == 'ADVANCE_GIVEN') {
          b['directAdvancesGiven'] = SubVendorFinancialEngine.round2(
              (b['directAdvancesGiven'] ?? 0.0) + (debit > 0.001 ? debit : credit));
        } else if (tType == 'ADVANCE_REFUND') {
          b['directAdvanceRefunds'] = SubVendorFinancialEngine.round2(
              (b['directAdvanceRefunds'] ?? 0.0) + (credit > 0.001 ? credit : debit));
        } else if (tType == 'MATERIAL_OUTWARD') {
          b['materialOutwardCost'] = SubVendorFinancialEngine.round2(
              (b['materialOutwardCost'] ?? 0.0) + (debit > 0.001 ? debit : credit));
        }
      }
    } catch (e) {
      debugPrint('Notice: fetchAllVendorCentralLedgerExtras ledger ($e)');
    }

    return byVendor;
  }

  /// Calculates full financial summary for a sub-vendor (centralized with Outwards & Direct Ledger Entries)
  static Future<VendorFinancialSummary> getVendorFinancialSummary(String vendorId) async {
    try {
      final results = await Future.wait([
        fetchVendorById(vendorId),
        fetchAssignments(vendorId: vendorId),
        fetchVendorMaterials(vendorId),
        fetchVendorPayouts(vendorId),
        fetchCustomerPayments(vendorId: vendorId),
        fetchVendorGstRecoveries(vendorId),
        // Also fetch active material outwards so allocated ones get per-site expansion
        () async {
          try {
            final moRes = await _client
                .from('sub_vendor_material_outwards')
                .select('*, sub_vendor_material_outward_items(*)')
                .eq('vendor_id', vendorId)
                .eq('status', 'Active');
            return (moRes as List<dynamic>)
                .map((e) => SubVendorMaterialOutward.fromJson(e as Map<String, dynamic>))
                .toList();
          } catch (_) {
            return <SubVendorMaterialOutward>[];
          }
        }(),
      ]);
      final vendor = results[0] as SubVendor?;
      final assignments = results[1] as List<VendorSiteAssignment>;
      final materials = results[2] as List<VendorMaterialTransaction>;
      final payouts = results[3] as List<VendorPayout>;
      final customerPayments = results[4] as List<VendorCustomerPayment>;
      final gstRecoveries = results[5] as List<VendorGstRecovery>;
      final materialOutwards = results[6] as List<SubVendorMaterialOutward>;

      final extras = await fetchVendorCentralLedgerExtras(
        vendorId: vendorId,
        knownRawIds: {
          ...assignments.map((a) => a.id),
          ...materials.map((m) => m.id),
          ...payouts.map((p) => p.id),
          ...customerPayments.map((c) => c.id),
        },
      );

      return VendorFinancialSummary.compute(
        vendorId: vendorId,
        vendorCode: vendor?.vendorCode ?? 'VND',
        vendorName: vendor?.name ?? 'Sub-Vendor',
        assignments: assignments,
        allMaterials: materials,
        allPayouts: payouts,
        customerPayments: customerPayments,
        gstRecoveries: gstRecoveries,
        materialOutwards: materialOutwards,
        extraMaterialOutwardCost: extras['materialOutwardCost'] ?? 0.0,
        extraDirectVendorPayments: extras['directVendorPayments'] ?? 0.0,
        extraDirectAdvancesGiven: extras['directAdvancesGiven'] ?? 0.0,
        extraDirectAdvanceRefunds: extras['directAdvanceRefunds'] ?? 0.0,
      );
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.getVendorFinancialSummary: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 6. CUSTOMER PAYMENT & BANK LOAN DISBURSEMENT TRACKING
  // ============================================================================

  /// Fetch customer payment transactions (Cash / Bank Loan credits),
  /// merging non-duplicate CRM `customer_payment_transactions` for assigned sites.
  static Future<List<VendorCustomerPayment>> fetchCustomerPayments({
    String? assignmentId,
    String? vendorId,
    String? customerId,
    String? paymentType,
    List<VendorSiteAssignment>? assignments,
  }) async {
    try {
      var query = _client.from('vendor_customer_payments').select('''
        *,
        consumer_records!customer_id (
          id,
          consumer_no,
          name,
          mobile,
          address
        ),
        sub_vendors!vendor_id (
          id,
          vendor_code,
          name,
          mobile
        )
      ''');

      if (assignmentId != null && assignmentId.isNotEmpty) {
        query = query.eq('assignment_id', assignmentId);
      }
      if (vendorId != null && vendorId.isNotEmpty) {
        query = query.eq('vendor_id', vendorId);
      }
      if (customerId != null && customerId.isNotEmpty) {
        query = query.eq('customer_id', customerId);
      }
      if (paymentType != null && paymentType.isNotEmpty && paymentType != 'All') {
        query = query.eq('payment_type', paymentType.toUpperCase());
      }

      final response = await query.order('payment_date', ascending: false);
      final List<dynamic> data = response as List<dynamic>;

      final payments = data.map((json) {
        return VendorCustomerPayment.fromJson(json as Map<String, dynamic>);
      }).toList();

      if (paymentType != null && paymentType.isNotEmpty && paymentType != 'All') {
        return payments;
      }

      try {
        final siteList = assignments ?? await fetchAssignments(vendorId: vendorId);
        final targetSites = siteList.where((a) {
          if (a.status.toLowerCase() == 'cancelled') return false;
          if (assignmentId != null && assignmentId.isNotEmpty && a.id != assignmentId) return false;
          if (customerId != null && customerId.isNotEmpty && a.customerId != customerId) return false;
          return true;
        }).toList();

        final customerIds = targetSites
            .map((a) => a.customerId)
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();

        if (customerIds.isNotEmpty) {
          final List<Map<String, dynamic>> cptRows = [];
          for (var i = 0; i < customerIds.length; i += 40) {
            final chunk = customerIds.sublist(
              i,
              i + 40 > customerIds.length ? customerIds.length : i + 40,
            );
            final chunkRes = await _client
                .from('customer_payment_transactions')
                .select('id, customer_id, amount, payment_date, payment_mode, payment_type, additional_category, reference_number, remarks, status, deleted, verification_status, created_at')
                .inFilter('customer_id', chunk)
                .order('payment_date', ascending: false);
            cptRows.addAll(
              (chunkRes as List<dynamic>).map((e) => Map<String, dynamic>.from(e as Map)),
            );
          }
          return SubVendorCustomerReceivablesSummary.mergeCrmTransactions(
            existingPayments: payments,
            crmRows: cptRows,
            activeSites: targetSites,
          );
        }
      } catch (cptErr) {
        debugPrint('Notice: Admin CPT merge skipped ($cptErr)');
      }

      return SubVendorFinancialEngine.deduplicateById(payments, (e) => e.id);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchCustomerPayments: $e\n$stack');
      return [];
    }
  }

  /// Fetch Customer Margin Money Receipts (`customer_documents`) for assigned sites.
  static Future<List<CustomerMarginReceipt>> fetchMarginReceipts({
    List<VendorSiteAssignment>? assignments,
  }) async {
    try {
      final siteList = assignments ?? await fetchAssignments();
      final activeSites = SubVendorFinancialEngine.filterActiveAssignments(siteList);
      final customerIds = activeSites
          .map((a) => a.customerId)
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();
      if (customerIds.isEmpty) return [];

      final custNameMap = <String, String>{
        for (final a in activeSites)
          if (a.customerId.isNotEmpty && (a.customerName?.isNotEmpty ?? false))
            a.customerId: a.customerName!,
      };

      final receipts = <CustomerMarginReceipt>[];
      for (var i = 0; i < customerIds.length; i += 40) {
        final chunk = customerIds.sublist(
          i,
          i + 40 > customerIds.length ? customerIds.length : i + 40,
        );
        final rows = await _client
            .from('customer_documents')
            .select('id, customer_id, consumer_no, document_name, file_url, extracted_data, created_at')
            .eq('document_type', 'Customer Margin Money Receipt')
            .inFilter('customer_id', chunk)
            .order('created_at', ascending: false);
        for (final row in (rows as List<dynamic>)) {
          final map = Map<String, dynamic>.from(row as Map);
          final parsed = SubVendorCustomerReceivablesSummary.parseMarginReceiptDocumentRow(
            map,
            fallbackCustomerName: custNameMap[map['customer_id']?.toString() ?? ''],
          );
          if (parsed != null) receipts.add(parsed);
        }
      }
      return receipts;
    } catch (e, stack) {
      debugPrint('Notice: Admin fetchMarginReceipts ($e)\n$stack');
      return [];
    }
  }

  /// Check if reference number (UTR/Txn ID) already exists for this site assignment
  static Future<bool> checkDuplicateUtr({
    required String assignmentId,
    required String referenceNumber,
    String? excludePaymentId,
  }) async {
    final cleanRef = referenceNumber.trim();
    if (cleanRef.isEmpty) return false;

    try {
      var query = _client
          .from('vendor_customer_payments')
          .select('id')
          .eq('assignment_id', assignmentId)
          .eq('reference_number', cleanRef);

      if (excludePaymentId != null && excludePaymentId.isNotEmpty) {
        query = query.neq('id', excludePaymentId);
      }

      final response = await query;
      final List<dynamic> list = response as List<dynamic>;
      return list.isNotEmpty;
    } catch (e) {
      debugPrint('Error in SubVendorService.checkDuplicateUtr: $e');
      return false;
    }
  }

  /// Record a customer payment (Cash installment or Bank Loan credit)
  static Future<VendorCustomerPayment> recordCustomerPayment(
    VendorCustomerPayment payment,
  ) async {
    try {
      // Check duplicate UTR if present
      if (payment.referenceNumber != null && payment.referenceNumber!.trim().isNotEmpty) {
        final isDup = await checkDuplicateUtr(
          assignmentId: payment.assignmentId,
          referenceNumber: payment.referenceNumber!,
        );
        if (isDup) {
          throw Exception('Duplicate Transaction/UTR number "${payment.referenceNumber}" already exists for this site!');
        }
      }

      final insertData = payment.toJson()..remove('id');
      insertData['created_by'] = SupabaseService.currentUser?.id;
      insertData['created_at'] = DateTime.now().toUtc().toIso8601String();
      if (payment.status == 'Approved') {
        insertData['approved_by'] = SupabaseService.currentUser?.id;
        insertData['approved_at'] = DateTime.now().toUtc().toIso8601String();
      }

      final response = await _client
          .from('vendor_customer_payments')
          .insert(insertData)
          .select()
          .single();

      return VendorCustomerPayment.fromJson(response as Map<String, dynamic>);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.recordCustomerPayment: $e\n$stack');
      rethrow;
    }
  }

  /// Delete customer payment record (Admin only)
  static Future<void> deleteCustomerPayment(String paymentId) async {
    try {
      await _client
          .from('vendor_customer_payments')
          .delete()
          .eq('id', paymentId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.deleteCustomerPayment: $e\n$stack');
      rethrow;
    }
  }

  /// Update Site Payment & Loan Configuration (Payment Type, Sanction Amount, Bank, etc.)
  /// Update site capacity (kW), per-kW rate, and computed vendor charges on a site assignment
  static Future<void> updateSiteCapacityAndCharges({
    required String assignmentId,
    required double siteCapacityKw,
    required double ratePerKw,
    double? otherExpenses,
  }) async {
    if (siteCapacityKw <= 0) {
      throw ArgumentError('Site capacity must be greater than 0 kW.');
    }
    if (ratePerKw < 0) {
      throw ArgumentError('Rate per kW cannot be negative.');
    }
    try {
      final vendorCharges = double.parse((siteCapacityKw * ratePerKw).toStringAsFixed(2));
      final updateData = <String, dynamic>{
        'site_capacity_kw': siteCapacityKw,
        'rate_per_kw': ratePerKw,
        'vendor_charges': vendorCharges,
        if (otherExpenses != null && otherExpenses >= 0) 'other_expenses': otherExpenses,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'updated_by': SupabaseService.currentUser?.id,
      };

      await _client
          .from('vendor_site_assignments')
          .update(updateData)
          .eq('id', assignmentId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.updateSiteCapacityAndCharges: $e\n$stack');
      rethrow;
    }
  }

  /// Update customer payment configuration, capacity & loan tracking for a site assignment.
  /// Delegates to [updateSiteQuotation] so all app modules remain synchronized.
  static Future<void> updateSitePaymentConfig({
    required String assignmentId,
    required String paymentType,
    required double totalCustomerSiteAmount,
    double? siteCapacityKw,
    double? ratePerKw,
    String? loanBankName,
    String? loanApplicationId,
    double? loanAppliedAmount,
    double? loanSanctionedAmount,
    String? refQuotationNo,
    DateTime? quotationDate,
  }) async {
    await updateSiteQuotation(
      assignmentId: assignmentId,
      quotationTotalAmount: totalCustomerSiteAmount,
      paymentType: paymentType,
      siteCapacityKw: siteCapacityKw,
      ratePerKw: ratePerKw,
      loanBankName: loanBankName,
      loanApplicationId: loanApplicationId,
      loanAppliedAmount: loanAppliedAmount,
      loanSanctionedAmount: loanSanctionedAmount,
      refQuotationNo: refQuotationNo,
      quotationDate: quotationDate,
      auditAction: 'SITE_CONFIG_AND_QUOTATION_UPDATED',
    );
  }

  /// Edit Sub-Vendor site quotation and propagate changes across the entire app:
  /// - `vendor_site_assignments` (quotation total/taxable/gst, 90:10 loan, outstanding)
  /// - `consumer_records` (total_amount, pending_amount, payment_status, capacity, loan)
  /// - `customer_quotations` (grand_total, total_system_cost, gst_amount, loan split)
  /// - `customer_documents` (Bank Loan Quotation extracted metadata)
  /// - `vendor_settlements` (unapproved draft settlements)
  /// - `sub_vendor_transaction_audit` & `sub_vendor_notifications` (triggers Realtime)
  static Future<SubVendorQuotationSyncResult> updateSiteQuotation({
    required String assignmentId,
    required double quotationTotalAmount,
    String? paymentType,
    double? siteCapacityKw,
    double? ratePerKw,
    double? vendorCharges,
    double? customTaxableAmount,
    double? customGstAmount,
    String? refQuotationNo,
    DateTime? quotationDate,
    String? loanBankName,
    String? loanApplicationId,
    double? loanAppliedAmount,
    double? loanSanctionedAmount,
    String? remarks,
    String auditAction = 'QUOTATION_UPDATED',
  }) async {
    try {
      final existing = await _client
          .from('vendor_site_assignments')
          .select('*')
          .eq('id', assignmentId)
          .single();

      final vendorId = existing['vendor_id']?.toString() ?? '';
      final customerId = existing['customer_id']?.toString();
      final consumerNo = existing['consumer_no']?.toString() ?? '';
      final customerName = existing['customer_name']?.toString() ?? 'Customer Site';
      final oldTotal = ((existing['quotation_total_amount'] as num?)?.toDouble() ??
              (existing['total_customer_site_amount'] as num?)?.toDouble() ??
              0.0);
      final storedPaid = (existing['customer_paid_amount'] as num?)?.toDouble() ?? 0.0;
      final totCustRecv = (existing['total_customer_received'] as num?)?.toDouble() ?? 0.0;
      final paid = storedPaid > totCustRecv ? storedPaid : totCustRecv;
      final existingCapacity = (existing['site_capacity_kw'] as num?)?.toDouble();
      final existingRate = (existing['rate_per_kw'] as num?)?.toDouble();
      final existingVendorCharges = (existing['vendor_charges'] as num?)?.toDouble();
      final existingLoanSanctioned = (existing['loan_sanctioned_amount'] as num?)?.toDouble();

      final effectiveCapacity = siteCapacityKw ?? existingCapacity;
      final effectiveRate = ratePerKw ?? existingRate;
      final double? effectiveVendorCharges;
      if (vendorCharges != null) {
        effectiveVendorCharges = vendorCharges;
      } else if (effectiveCapacity != null && effectiveCapacity > 0 && effectiveRate != null && effectiveRate > 0) {
        effectiveVendorCharges = SubVendorFinancialEngine.round2(effectiveCapacity * effectiveRate);
      } else {
        effectiveVendorCharges = existingVendorCharges;
      }

      final sync = SubVendorQuotationSyncHelper.compute(
        quotationTotalAmount: quotationTotalAmount,
        paymentType: paymentType ?? (existing['payment_type']?.toString() ?? 'cash'),
        siteCapacityKw: effectiveCapacity,
        ratePerKw: effectiveRate,
        vendorCharges: effectiveVendorCharges,
        customerPaidAmount: paid,
        customTaxableAmount: customTaxableAmount,
        customGstAmount: customGstAmount,
        refQuotationNo: refQuotationNo ?? existing['ref_quotation_no']?.toString(),
        quotationDate: quotationDate,
        loanBankName: loanBankName,
        loanApplicationId: loanApplicationId,
        loanAppliedAmount: loanAppliedAmount,
        loanSanctionedAmount: loanSanctionedAmount ?? existingLoanSanctioned,
      );

      final userId = SupabaseService.currentUser?.id;
      final nowUtc = DateTime.now().toUtc();

      // 1. Update vendor_site_assignments
      final assignmentUpdate = sync.toAssignmentUpdateMap(timestamp: nowUtc);
      if (userId != null) assignmentUpdate['updated_by'] = userId;
      await _client
          .from('vendor_site_assignments')
          .update(assignmentUpdate)
          .eq('id', assignmentId);

      // 2. Sync consumer_records
      try {
        final consumerUpdate = sync.toConsumerRecordUpdateMap(timestamp: nowUtc);
        if (userId != null) consumerUpdate['updated_by'] = userId;
        if (customerId != null && customerId.isNotEmpty) {
          await _client.from('consumer_records').update(consumerUpdate).eq('id', customerId);
        } else if (consumerNo.trim().isNotEmpty) {
          await _client.from('consumer_records').update(consumerUpdate).eq('consumer_no', consumerNo.trim());
        }
      } catch (e) {
        debugPrint('App-wide sync consumer_records skipped/error: $e');
      }

      // 3. Sync customer_quotations
      try {
        final quotationUpdate = sync.toCustomerQuotationUpdateMap(timestamp: nowUtc);
        if (customerId != null && customerId.isNotEmpty) {
          await _client.from('customer_quotations').update(quotationUpdate).eq('customer_id', customerId);
        } else if (consumerNo.trim().isNotEmpty) {
          await _client.from('customer_quotations').update(quotationUpdate).eq('consumer_no', consumerNo.trim());
        }
      } catch (e) {
        debugPrint('App-wide sync customer_quotations skipped/error: $e');
      }

      // 4. Sync customer_documents (Bank Loan Quotation metadata)
      if (customerId != null && customerId.isNotEmpty) {
        try {
          final docs = await _client
              .from('customer_documents')
              .select('id, extracted_data')
              .eq('customer_id', customerId)
              .eq('document_type', 'Bank Loan Quotation');
          for (final doc in (docs as List)) {
            final docId = doc['id']?.toString();
            if (docId == null || docId.isEmpty) continue;
            final extracted = doc['extracted_data'] is Map
                ? Map<String, dynamic>.from(doc['extracted_data'] as Map)
                : <String, dynamic>{};
            extracted['grand_total'] = sync.quotationTotalAmount;
            if (sync.refQuotationNo != null && sync.refQuotationNo!.trim().isNotEmpty) {
              extracted['quotation_no'] = sync.refQuotationNo!.trim();
            }
            if (sync.isBankLoan) {
              extracted['bank_loan_amount'] = sync.expectedLoanAmount;
            }
            if (sync.siteCapacityKw != null && sync.siteCapacityKw! > 0) {
              extracted['system_capacity'] = '${sync.siteCapacityKw} kW';
            }
            await _client
                .from('customer_documents')
                .update({'extracted_data': extracted})
                .eq('id', docId);
          }
        } catch (e) {
          debugPrint('App-wide sync customer_documents skipped/error: $e');
        }
      }

      // 5. Sync unapproved draft vendor_settlements
      try {
        await _client
            .from('vendor_settlements')
            .update(sync.toUnapprovedSettlementUpdateMap(timestamp: nowUtc))
            .eq('assignment_id', assignmentId)
            .eq('is_approved', false);
      } catch (e) {
        debugPrint('App-wide sync vendor_settlements skipped/error: $e');
      }

      // 6. Audit Log + Sub-Vendor Realtime Notification
      if (vendorId.isNotEmpty) {
        try {
          await _client.from('sub_vendor_transaction_audit').insert({
            'vendor_id': vendorId,
            'entity_type': 'SITE_QUOTATION',
            'entity_id': assignmentId,
            'action': auditAction,
            'new_data': {
              'old_quotation_total': oldTotal,
              'new_quotation_total': sync.quotationTotalAmount,
              'taxable_amount': sync.taxableAmount,
              'gst_amount': sync.gstAmount,
              'payment_type': sync.normalizedPaymentType,
              if (sync.refQuotationNo != null) 'ref_quotation_no': sync.refQuotationNo,
              if (remarks != null && remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
            },
            'performed_by': userId,
          });
        } catch (_) {}

        try {
          final diffText = (sync.quotationTotalAmount - oldTotal).abs() >= 0.01
              ? 'revised from ${SubVendorFinancialEngine.formatCurrency(oldTotal)} to ${SubVendorFinancialEngine.formatCurrency(sync.quotationTotalAmount)}'
              : 'updated to ${SubVendorFinancialEngine.formatCurrency(sync.quotationTotalAmount)}';
          await _client.from('sub_vendor_notifications').insert({
            'vendor_id': vendorId,
            'title': 'Site Quotation Updated',
            'message':
                '$customerName (${consumerNo.isNotEmpty ? consumerNo : 'Site'}): Quotation $diffText (Taxable ${SubVendorFinancialEngine.formatCurrency(sync.taxableAmount)} + GST ${SubVendorFinancialEngine.formatCurrency(sync.gstAmount)}).',
            'category': 'GENERAL',
            'is_read': false,
          });
        } catch (_) {}
      }

      return sync;
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.updateSiteQuotation: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 7. SUB-VENDOR FINAL SETTLEMENT & PAYOUT CALCULATOR
  // ============================================================================

  /// Calculates dynamic final settlement for a site assignment
  static Future<SubVendorSettlement> calculateSiteSettlement({
    required VendorSiteAssignment assignment,
    SubVendorSettlementMode settlementMode = SubVendorSettlementMode.netBalance,
    double expectedLoanPercent = 90.0,
    bool use7030GstRule = true,
    double outputGstRate = 13.8,
    double fixedAgreedFee = 0.0,
    double vendorProfitSharePercent = 70.0,
    double approvedAdjustments = 0.0,
    String? adjustmentRemarks,
  }) async {
    try {
      final results = await Future.wait([
        fetchSiteMaterials(assignment.id),
        fetchVendorPayouts(assignment.vendorId),
        fetchCustomerPayments(assignmentId: assignment.id),
        fetchVendorGstRecoveries(assignment.vendorId),
        fetchAssignments(vendorId: assignment.vendorId),
        () async {
          try {
            final moRes = await _client
                .from('sub_vendor_material_outwards')
                .select('*, sub_vendor_material_outward_items(*)')
                .eq('assignment_id', assignment.id)
                .eq('status', 'Active');
            return (moRes as List<dynamic>)
                .map((e) => SubVendorMaterialOutward.fromJson(e as Map<String, dynamic>))
                .toList();
          } catch (_) {
            return <SubVendorMaterialOutward>[];
          }
        }(),
      ]);
      final materials = results[0] as List<VendorMaterialTransaction>;
      final payouts = results[1] as List<VendorPayout>;
      final payments = results[2] as List<VendorCustomerPayment>;
      final gstRecoveries = results[3] as List<VendorGstRecovery>;
      final vendorAssignments = results[4] as List<VendorSiteAssignment>;
      final siteOutwards = results[5] as List<SubVendorMaterialOutward>;
      final bool isSingleActiveSite = SubVendorFinancialEngine.filterActiveAssignments(
            vendorAssignments,
            vendorId: assignment.vendorId,
          ).length ==
          1;

      return SubVendorSettlement.compute(
        assignment: assignment,
        materials: materials,
        materialOutwards: siteOutwards,
        previousPayouts: payouts
            .where((p) =>
                (p.assignmentId == assignment.id ||
                    (isSingleActiveSite && p.assignmentId == null)) &&
                SubVendorFinancialEngine.isDisbursedPayout(p))
            .toList(),
        customerPayments: payments,
        gstRecoveries: gstRecoveries,
        includeUnlinkedPayouts: isSingleActiveSite,
        settlementMode: settlementMode,
        expectedLoanPercent: expectedLoanPercent,
        use7030GstRule: use7030GstRule,
        outputGstRate: outputGstRate,
        fixedAgreedFee: fixedAgreedFee,
        vendorProfitSharePercent: vendorProfitSharePercent,
        approvedAdjustments: approvedAdjustments,
        adjustmentRemarks: adjustmentRemarks,
      );
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.calculateSiteSettlement: $e\n$stack');
      rethrow;
    }
  }

  /// Fetch saved settlement from database if exists
  static Future<SubVendorSettlement?> fetchSavedSettlement(String assignmentId) async {
    try {
      final res = await _client
          .from('vendor_settlements')
          .select('*')
          .eq('assignment_id', assignmentId)
          .maybeSingle();

      if (res == null) return null;
      return SubVendorSettlement.fromJson(res as Map<String, dynamic>);
    } catch (e) {
      debugPrint('SubVendorService.fetchSavedSettlement: $e');
      return null;
    }
  }

  /// Save or Approve a final settlement record
  static Future<SubVendorSettlement> saveOrApproveSettlement(
    SubVendorSettlement settlement, {
    bool approve = false,
  }) async {
    try {
      final data = settlement.toJson();
      data.remove('id');
      data['updated_at'] = DateTime.now().toUtc().toIso8601String();
      data['created_by'] = SupabaseService.currentUser?.id;

      if (approve) {
        data['status'] = 'Approved';
        data['is_approved'] = true;
        data['approved_by'] = SupabaseService.currentUser?.id;
        data['approved_at'] = DateTime.now().toUtc().toIso8601String();
      }

      // Upsert using unique constraint on assignment_id
      final res = await _client
          .from('vendor_settlements')
          .upsert(data, onConflict: 'assignment_id')
          .select()
          .single();

      // If approved, update assignment settlement flag
      if (approve) {
        await approveSiteSettlement(settlement.assignmentId, true);
      }

      return SubVendorSettlement.fromJson(res as Map<String, dynamic>);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.saveOrApproveSettlement: $e\n$stack');
      rethrow;
    }
  }

  // ============================================================================
  // 6. CONTRACTUAL SUB-VENDOR GST RECOVERIES (ADMIN CONTROLLED)
  // ============================================================================

  /// Fetch all contractual GST recoveries across all sub-vendors
  static Future<List<VendorGstRecovery>> fetchAllVendorGstRecoveries() async {
    try {
      final response = await _client
          .from('vendor_gst_recoveries')
          .select('''
            *,
            vendor_site_assignments (
              id,
              consumer_records (id, name, consumer_no)
            ),
            sub_vendors (id, name, vendor_code)
          ''')
          .order('recovery_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) {
        final m = Map<String, dynamic>.from(json as Map);
        final vsa = m['vendor_site_assignments'] as Map<String, dynamic>?;
        if (vsa != null && vsa['consumer_records'] != null) {
          m['consumer_records'] = vsa['consumer_records'];
        }
        return VendorGstRecovery.fromJson(m);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchAllVendorGstRecoveries: $e\n$stack');
      return [];
    }
  }

  /// Fetch all contractual GST recoveries for a vendor
  static Future<List<VendorGstRecovery>> fetchVendorGstRecoveries(String vendorId) async {
    try {
      final response = await _client
          .from('vendor_gst_recoveries')
          .select('''
            *,
            vendor_site_assignments (
              id,
              consumer_records (id, name, consumer_no)
            ),
            sub_vendors (id, name, vendor_code)
          ''')
          .eq('vendor_id', vendorId)
          .order('recovery_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) {
        final m = Map<String, dynamic>.from(json as Map);
        final vsa = m['vendor_site_assignments'] as Map<String, dynamic>?;
        if (vsa != null && vsa['consumer_records'] != null) {
          m['consumer_records'] = vsa['consumer_records'];
        }
        return VendorGstRecovery.fromJson(m);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorGstRecoveries: $e\n$stack');
      return [];
    }
  }

  /// Record an Admin-approved contractual GST recovery
  static Future<VendorGstRecovery> recordVendorGstRecovery(
    VendorGstRecovery recovery,
  ) async {
    try {
      final insertData = recovery.toJson()..remove('id');
      insertData['created_by'] = SupabaseService.currentUser?.id;
      insertData['created_at'] = DateTime.now().toUtc().toIso8601String();

      final response = await _client
          .from('vendor_gst_recoveries')
          .insert(insertData)
          .select()
          .single();

      return VendorGstRecovery.fromJson(response as Map<String, dynamic>);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.recordVendorGstRecovery: $e\n$stack');
      rethrow;
    }
  }

  /// Update contractual GST recovery status ('Approved', 'Collected', 'Pending')
  static Future<void> updateVendorGstRecoveryStatus(
    String recoveryId,
    String status, {
    DateTime? paymentDate,
  }) async {
    try {
      final updateData = <String, dynamic>{
        'recovery_status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (paymentDate != null) {
        updateData['payment_date'] = paymentDate.toIso8601String().split('T').first;
      }

      await _client
          .from('vendor_gst_recoveries')
          .update(updateData)
          .eq('id', recoveryId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.updateVendorGstRecoveryStatus: $e\n$stack');
      rethrow;
    }
  }

  /// Delete contractual GST recovery record (Admin only)
  static Future<void> deleteVendorGstRecovery(String recoveryId) async {
    try {
      await _client
          .from('vendor_gst_recoveries')
          .delete()
          .eq('id', recoveryId);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.deleteVendorGstRecovery: $e\n$stack');
      rethrow;
    }
  }
}

