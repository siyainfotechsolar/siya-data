import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:siya_shared/siya_shared.dart';
import 'supabase_service.dart';

/// Mobile Database Service handling Sub-Vendor data fetching, site assignments,
/// dynamic material transactions, GST calculations, and financial settlements.
class SubVendorService {
  static SupabaseClient? get _client {
    try {
      return SupabaseService.client;
    } catch (_) {
      return null;
    }
  }

  // ============================================================================
  // 1. SUB-VENDOR PROFILE RESOLUTION
  // ============================================================================

  /// Fetch sub-vendor profile associated with the currently signed-in user
  static Future<SubVendor?> fetchCurrentVendorProfile() async {
    final client = _client;
    if (client == null) return null;
    final user = SupabaseService.currentUser;
    if (user == null) return null;

    try {
      // 1. Try match by auth_user_id
      final response = await client
          .from('sub_vendors')
          .select('*')
          .eq('auth_user_id', user.id)
          .maybeSingle();

      if (response != null) {
        return SubVendor.fromJson(response as Map<String, dynamic>);
      }

      // 2. Fallback: match by email or mobile
      final userEmail = user.email;
      if (userEmail != null && userEmail.trim().isNotEmpty) {
        final byEmail = await client
            .from('sub_vendors')
            .select('*')
            .eq('email', userEmail.trim().toLowerCase())
            .maybeSingle();
        if (byEmail != null) {
          return SubVendor.fromJson(byEmail as Map<String, dynamic>);
        }
      }

      // 3. Fallback: match by profiles.mobile
      final profileRes = await client
          .from('profiles')
          .select('mobile')
          .eq('id', user.id)
          .maybeSingle();
      final mobile = profileRes?['mobile'] as String?;
      if (mobile != null && mobile.trim().isNotEmpty) {
        final byMobile = await client
            .from('sub_vendors')
            .select('*')
            .eq('mobile', mobile.trim())
            .maybeSingle();
        if (byMobile != null) {
          return SubVendor.fromJson(byMobile as Map<String, dynamic>);
        }
      }

      return null;
    } catch (e) {
      debugPrint('Error in SubVendorService.fetchCurrentVendorProfile: $e');
      return null;
    }
  }

  // ============================================================================
  // 2. SITE ASSIGNMENTS
  // ============================================================================

  /// Fetch site assignments for a specific sub-vendor (enforced by RLS)
  static Future<List<VendorSiteAssignment>> fetchAssignments({
    required String vendorId,
    String? status,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      var query = client
          .from('vendor_site_assignments')
          .select('*, consumer_records!customer_id(*)')
          .eq('vendor_id', vendorId);

      if (status != null && status != 'All') {
        query = query.eq('status', status);
      }

      final response = await query.order('assigned_date', ascending: false);
      final List<dynamic> data = response as List<dynamic>;

      return data.map((json) {
        final map = Map<String, dynamic>.from(json as Map);
        if (map['consumer_records'] == null && map['customer'] is Map) {
          map['consumer_records'] = map['customer'];
        }
        final cust = map['consumer_records'] as Map?;
        if (cust != null) {
          map['customer_name'] ??= cust['name'] ?? cust['customer_name'];
          map['consumer_no'] ??= cust['consumer_no'] ?? cust['consumer_number'];
          map['customer_address'] ??= cust['address'];
          map['customer_mobile'] ??= cust['mobile'] ?? cust['mobile_number'];
        }
        return VendorSiteAssignment.fromJson(map);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchAssignments: $e\n$stack');
      return [];
    }
  }

  // ============================================================================
  // 3. DYNAMIC MATERIAL TRANSACTIONS (ISSUES & RETURNS)
  // ============================================================================

  /// Fetch dynamic material transactions for a vendor or specific site
  static Future<List<VendorMaterialTransaction>> fetchVendorMaterials(
    String vendorId, {
    String? assignmentId,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      var query = client
          .from('vendor_material_transactions')
          .select('*, customer:consumer_records(name, consumer_no)')
          .eq('vendor_id', vendorId);

      if (assignmentId != null && assignmentId.isNotEmpty) {
        query = query.eq('assignment_id', assignmentId);
      }

      final response = await query.order('transaction_date', ascending: false);
      final List<dynamic> data = response as List<dynamic>;

      return data.map((json) {
        final map = Map<String, dynamic>.from(json as Map);
        if (map['customer'] != null && map['customer'] is Map) {
          final cust = map['customer'] as Map;
          map['customer_name'] = cust['name'] ?? cust['customer_name'];
          map['consumer_number'] = cust['consumer_no'] ?? cust['consumer_number'];
        }
        return VendorMaterialTransaction.fromJson(map);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorMaterials: $e\n$stack');
      return [];
    }
  }

  /// Fetch Material Outward Dispatches (both Active and Cancelled for Spec 15 audit transparency)
  /// with linked Site / Consumer info when available.
  static Future<List<SubVendorMaterialOutward>> fetchVendorMaterialOutwards(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      dynamic response;
      try {
        response = await client
            .from('sub_vendor_material_outwards')
            .select('*, sub_vendor_material_outward_items(*), vendor_site_assignments(id, customer_id, payment_type, loan_bank_name, consumer_records(name, consumer_no))')
            .eq('vendor_id', vendorId)
            .order('outward_date', ascending: false);
      } catch (_) {
        response = await client
            .from('sub_vendor_material_outwards')
            .select('*, sub_vendor_material_outward_items(*)')
            .eq('vendor_id', vendorId)
            .order('outward_date', ascending: false);
      }

      final List<dynamic> data = response as List<dynamic>;
      return data
          .map((json) => SubVendorMaterialOutward.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorMaterialOutwards: $e\n$stack');
      return [];
    }
  }

  /// Fetch company bank accounts for Bank Master Ledger visibility (read-only).
  static Future<List<CompanyBankAccount>> fetchCompanyBankAccounts() async {
    final client = _client;
    if (client == null) return [];
    try {
      final res = await client
          .from('company_bank_accounts')
          .select('*')
          .eq('is_active', true)
          .order('is_default', ascending: false)
          .order('bank_name', ascending: true);
      return (res as List<dynamic>)
          .map((e) => CompanyBankAccount.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchCompanyBankAccounts ($e)');
      return [];
    }
  }

  // ============================================================================
  // 4. VENDOR PAYOUTS
  // ============================================================================

  /// Fetch vendor payouts/disbursements
  static Future<List<VendorPayout>> fetchVendorPayouts(
    String vendorId, {
    String? assignmentId,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      var query = client
          .from('vendor_payouts')
          .select('*')
          .eq('vendor_id', vendorId);

      if (assignmentId != null && assignmentId.isNotEmpty) {
        query = query.eq('assignment_id', assignmentId);
      }

      final response = await query.order('payout_date', ascending: false);
      final List<dynamic> data = response as List<dynamic>;

      return data.map((json) => VendorPayout.fromJson(json as Map<String, dynamic>)).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorPayouts: $e\n$stack');
      return [];
    }
  }

  /// Fetch passbook ledger entries (Active + Cancelled for Spec 15 & Sync parity),
  /// merging non-mirrored Active outwards cleanly without double-counting.
  static Future<List<SubVendorAccountLedgerEntry>> fetchVendorLedgerEntries(
    String vendorId, {
    List<SubVendorMaterialOutward>? preloadedOutwards,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      final response = await client
          .from('sub_vendor_account_ledger')
          .select('*')
          .eq('vendor_id', vendorId)
          .order('transaction_date', ascending: true)
          .order('created_at', ascending: true);
      final List<dynamic> data = response as List<dynamic>;
      final directRows = data
          .map((e) => SubVendorFinancialEngine.normalizeLedgerEntryPolarity(
                SubVendorAccountLedgerEntry.fromJson(Map<String, dynamic>.from(e as Map)),
              ))
          .toList();

      final outwards = preloadedOutwards ?? await fetchVendorMaterialOutwards(vendorId);
      final Set<String> mirroredRefIds = {
        for (final e in directRows)
          if (e.referenceId != null && e.referenceId!.isNotEmpty) e.referenceId!,
      };
      final Set<String> mirroredRefNos = {
        for (final e in directRows)
          if (e.transactionType.toUpperCase() == 'MATERIAL_OUTWARD' && e.referenceNumber.trim().isNotEmpty)
            e.referenceNumber.trim().toUpperCase(),
      };

      final List<SubVendorAccountLedgerEntry> combined = List.from(directRows);
      for (final o in outwards) {
        if (!o.isActive) continue;
        final refUp = o.outwardNumber.trim().toUpperCase();
        if (mirroredRefIds.contains(o.id) || (refUp.isNotEmpty && mirroredRefNos.contains(refUp))) {
          continue;
        }
        if (o.totalValue <= 0) continue;
        combined.add(SubVendorAccountLedgerEntry(
          id: 'mo_${o.id}',
          vendorId: o.vendorId,
          vendorName: o.vendorName,
          transactionDate: o.outwardDate,
          transactionType: 'MATERIAL_OUTWARD',
          category: 'MATERIAL',
          debitAmount: o.totalValue,
          referenceNumber: o.outwardNumber,
          referenceId: o.id,
          paymentMode: 'Inventory',
          particulars: 'Material Outward Dispatch (${o.totalItems} items, Qty: ${o.totalQuantity})',
          remarks: o.remarks,
          status: o.status,
          createdAt: o.createdAt ?? o.outwardDate,
          updatedAt: o.updatedAt,
        ));
      }

      combined.sort((a, b) {
        final dCmp = SubVendorFinancialEngine.normalizeDate(a.transactionDate)
            .compareTo(SubVendorFinancialEngine.normalizeDate(b.transactionDate));
        if (dCmp != 0) return dCmp;
        return (a.createdAt ?? a.transactionDate).compareTo(b.createdAt ?? b.transactionDate);
      });

      int runningPaise = 0;
      for (var i = 0; i < combined.length; i++) {
        final e = combined[i];
        if (e.isActive) {
          runningPaise += SubVendorFinancialEngine.toPaise(e.creditAmount) -
              SubVendorFinancialEngine.toPaise(e.debitAmount);
        }
        combined[i] = e.copyWith(runningBalance: SubVendorFinancialEngine.fromPaise(runningPaise));
      }

      return combined;
    } catch (e) {
      debugPrint('Notice: fetchVendorLedgerEntries check ($e)');
      return [];
    }
  }

  // ============================================================================
  // 5. FINANCIAL CALCULATIONS & SUMMARIES
  // ============================================================================

  /// Fetch comprehensive financial summary for a Sub-Vendor
  static Future<VendorFinancialSummary> fetchVendorSummary(String vendorId) async {
    final client = _client;
    SubVendor? vendorObj;
    if (client != null) {
      try {
        final vendor = await client
            .from('sub_vendors')
            .select('*')
            .eq('id', vendorId)
            .maybeSingle();

        vendorObj = vendor != null ? SubVendor.fromJson(vendor as Map<String, dynamic>) : null;
      } catch (e) {
        debugPrint('Error fetching vendor: $e');
      }
    }
    final assignments = await fetchAssignments(vendorId: vendorId);
    final materials = await fetchVendorMaterials(vendorId);
    final payouts = await fetchVendorPayouts(vendorId);

    List<VendorCustomerPayment> customerPayments = [];
    List<VendorGstRecovery> gstRecoveries = [];
    List<SubVendorMaterialOutward> materialOutwards = [];
    List<SubVendorAccountLedgerEntry> ledgerEntries = [];

    if (client != null) {
      customerPayments = await fetchCustomerPayments(
        vendorId,
        assignments: assignments,
      );

      try {
        final gstRes = await client
            .from('vendor_gst_recoveries')
            .select('*')
            .eq('vendor_id', vendorId);
        gstRecoveries = (gstRes as List<dynamic>)
            .map((e) => VendorGstRecovery.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('Notice: fetchVendorSummary gst recoveries check ($e)');
      }

      try {
        final moRes = await client
            .from('sub_vendor_material_outwards')
            .select('*, sub_vendor_material_outward_items(*)')
            .eq('vendor_id', vendorId)
            .eq('status', 'Active');
        materialOutwards = (moRes as List<dynamic>)
            .map((e) => SubVendorMaterialOutward.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('Notice: fetchVendorSummary outwards check ($e)');
      }

      ledgerEntries = await fetchVendorLedgerEntries(vendorId);
    }

    return VendorFinancialSummary.compute(
      vendorId: vendorId,
      vendorCode: vendorObj?.vendorCode ?? 'VND',
      vendorName: vendorObj?.name ?? 'Vendor',
      assignments: assignments,
      allMaterials: materials,
      allPayouts: payouts,
      customerPayments: customerPayments,
      gstRecoveries: gstRecoveries,
      materialOutwards: materialOutwards,
      accountLedgerEntries: ledgerEntries,
    );
  }

  /// Update assignment status by Sub-Vendor (e.g. 'In Progress', 'Completed')
  /// Backend RLS ensures sub-vendor can only update if not financial_approved
  static Future<void> updateAssignmentStatus({
    required String assignmentId,
    required String status,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final updateData = <String, dynamic>{
        'status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (status == 'Completed') {
        updateData['completion_date'] = DateTime.now().toIso8601String().substring(0, 10);
      }

      await client
          .from('vendor_site_assignments')
          .update(updateData)
          .eq('id', assignmentId);
    } catch (e) {
      debugPrint('Error updating assignment status: $e');
      rethrow;
    }
  }

  // ============================================================================
  // 6. CUSTOMER PAYMENT & BANK LOAN DISBURSEMENT TRACKING (READ-ONLY)
  // ============================================================================

  /// Fetch customer payments for assigned sites (Sub-Vendor View Only),
  /// merging non-duplicate CRM `customer_payment_transactions` for assigned customers.
  static Future<List<VendorCustomerPayment>> fetchCustomerPayments(
    String vendorId, {
    String? assignmentId,
    List<VendorSiteAssignment>? assignments,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      var query = client
          .from('vendor_customer_payments')
          .select('*, customer:consumer_records(name, consumer_no)')
          .eq('vendor_id', vendorId);

      if (assignmentId != null && assignmentId.isNotEmpty) {
        query = query.eq('assignment_id', assignmentId);
      }

      final response = await query.order('payment_date', ascending: false);
      final List<dynamic> data = response as List<dynamic>;

      final payments = data.map((json) {
        final map = Map<String, dynamic>.from(json as Map);
        if (map['customer'] != null && map['customer'] is Map) {
          final cust = map['customer'] as Map;
          map['customer_name'] = cust['name'] ?? cust['customer_name'];
          map['consumer_no'] ??= cust['consumer_no'] ?? cust['consumer_number'];
        }
        return VendorCustomerPayment.fromJson(map);
      }).toList();

      // Also merge non-duplicate valid CRM customer_payment_transactions for assigned sites
      try {
        final siteList = assignments ?? await fetchAssignments(vendorId: vendorId);
        final targetSites = (assignmentId != null && assignmentId.isNotEmpty)
            ? siteList.where((a) => a.id == assignmentId && a.status.toLowerCase() != 'cancelled').toList()
            : siteList.where((a) => a.status.toLowerCase() != 'cancelled').toList();

        final customerIds = targetSites
            .map((a) => a.customerId)
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();

        if (customerIds.isNotEmpty) {
          final assignByCustomer = <String, VendorSiteAssignment>{
            for (final a in targetSites) a.customerId: a,
          };
          final cptRes = await client
              .from('customer_payment_transactions')
              .select('id, customer_id, amount, payment_date, payment_mode, payment_type, reference_number, remarks, status, deleted, verification_status, created_at')
              .inFilter('customer_id', customerIds)
              .order('payment_date', ascending: false);

          for (final raw in (cptRes as List<dynamic>)) {
            final row = Map<String, dynamic>.from(raw as Map);
            final statusRaw = (row['status'] as String? ?? 'Valid').trim();
            final deleted = row['deleted'] == true;
            final verStatus = (row['verification_status'] as String? ?? 'Pending').trim();
            final amt = (row['amount'] as num?)?.toDouble() ?? 0.0;
            final custId = row['customer_id']?.toString() ?? '';
            final a = assignByCustomer[custId];
            if (amt <= 0 || a == null) continue;

            // Reflect Admin additions, edits, and cancellations transparently (read-only).
            final String resolvedStatus;
            if (deleted || statusRaw.toLowerCase() == 'cancelled') {
              resolvedStatus = 'Cancelled';
            } else if (verStatus.toLowerCase() == 'rejected') {
              resolvedStatus = 'Rejected';
            } else if (verStatus.toLowerCase() == 'void' || statusRaw.toLowerCase() == 'void') {
              resolvedStatus = 'Void';
            } else if (verStatus.toLowerCase() == 'verified' ||
                verStatus.toLowerCase() == 'approved') {
              resolvedStatus = 'Approved';
            } else if (statusRaw.toLowerCase() == 'valid') {
              resolvedStatus = verStatus.isNotEmpty ? verStatus : 'Valid';
            } else {
              resolvedStatus = statusRaw;
            }

            final pDate = row['payment_date'] != null
                ? DateTime.tryParse(row['payment_date'].toString()) ?? DateTime.now()
                : DateTime.now();
            final ref = (row['reference_number']?.toString() ?? '').trim();

            final isDuplicate = payments.any((existing) {
              if (existing.assignmentId != a.id) return false;
              final eRef = (existing.referenceNumber ?? '').trim();
              if (ref.isNotEmpty && eRef.isNotEmpty && eRef.toUpperCase() == ref.toUpperCase()) {
                return true;
              }
              return (existing.amount - amt).abs() < 0.01 &&
                  existing.paymentDate.difference(pDate).inDays.abs() <= 1;
            });
            if (isDuplicate) continue;

            final rawPType = (row['payment_type']?.toString() ?? 'Payment').toLowerCase();
            final isLoan = rawPType.contains('loan') || rawPType.contains('bank');
            payments.add(
              VendorCustomerPayment(
                id: 'cpt_${row['id']}',
                assignmentId: a.id,
                vendorId: vendorId,
                customerId: custId,
                paymentType: isLoan ? 'BANK_LOAN' : 'CASH',
                paymentStage: isLoan ? 'LOAN_CREDIT' : 'PARTIAL',
                amount: amt,
                paymentDate: pDate,
                paymentMode: row['payment_mode']?.toString() ?? 'Bank Transfer',
                referenceNumber: ref.isNotEmpty ? ref : null,
                bankName: isLoan ? a.loanBankName : null,
                loanApplicationId: isLoan ? a.loanApplicationId : null,
                remarks: row['remarks']?.toString(),
                status: resolvedStatus,
                customerName: a.customerName,
                consumerNo: a.consumerNo,
              ),
            );
          }
          payments.sort((x, y) => y.paymentDate.compareTo(x.paymentDate));
        }
      } catch (cptErr) {
        debugPrint('Notice: CRM customer_payment_transactions merge skipped ($cptErr)');
      }

      return payments;
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchCustomerPayments: $e\n$stack');
      return [];
    }
  }

  // ============================================================================
  // 7. SUB-VENDOR FINAL SETTLEMENT STATEMENT (READ-ONLY)
  // ============================================================================

  /// Fetch approved settlement statement for a site (Sub-Vendor View Only)
  static Future<SubVendorSettlement?> fetchSiteSettlement(String assignmentId) async {
    final client = _client;
    if (client == null) return null;
    try {
      final res = await client
          .from('vendor_settlements')
          .select('*')
          .eq('assignment_id', assignmentId)
          .maybeSingle();

      if (res == null) return null;
      return SubVendorSettlement.fromJson(res as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Error in SubVendorService.fetchSiteSettlement: $e');
      return null;
    }
  }

  // ============================================================================
  // 8. SUB VENDOR PORTAL: LAST LOGIN, NOTIFICATIONS, QUERIES, AUDIT, ATTACHMENTS
  // ============================================================================
  static Future<void> recordLastLogin() async {
    final client = _client;
    if (client == null) return;
    try {
      await client.rpc('record_sub_vendor_login');
    } catch (_) {}
  }

  static Future<List<SubVendorNotification>> fetchNotifications(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      final res = await client
          .from('sub_vendor_notifications')
          .select('*')
          .eq('vendor_id', vendorId)
          .order('created_at', ascending: false)
          .limit(150);
      return (res as List<dynamic>)
          .map((e) => SubVendorNotification.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchNotifications ($e)');
      return [];
    }
  }

  static Future<void> markNotificationRead(String notificationId) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('sub_vendor_notifications').update({
        'is_read': true,
        'read_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', notificationId);
    } catch (_) {}
  }

  static Future<void> markAllNotificationsRead(String vendorId) async {
    final client = _client;
    if (client == null) return;
    try {
      await client
          .from('sub_vendor_notifications')
          .update({'is_read': true, 'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('vendor_id', vendorId)
          .eq('is_read', false);
    } catch (_) {}
  }

  static Future<List<SubVendorQuery>> fetchQueries(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      final res = await client
          .from('sub_vendor_queries')
          .select('*, sub_vendor_query_messages(*)')
          .eq('vendor_id', vendorId)
          .order('updated_at', ascending: false);
      return (res as List<dynamic>)
          .map((e) => SubVendorQuery.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchQueries ($e)');
      return [];
    }
  }

  static Future<void> submitQuery({
    required String category,
    required String subject,
    required String description,
    String? referenceNumber,
  }) async {
    final client = _client;
    if (client == null) throw StateError('Not connected');
    await client.rpc('submit_sub_vendor_query', params: {
      'p_category': category,
      'p_subject': subject,
      'p_description': description,
      if (referenceNumber != null && referenceNumber.trim().isNotEmpty)
        'p_reference_number': referenceNumber.trim(),
    });
  }

  static Future<void> addQueryMessage({
    required String queryId,
    required String vendorId,
    required String vendorName,
    required String message,
  }) async {
    final client = _client;
    if (client == null) return;
    await client.from('sub_vendor_query_messages').insert({
      'query_id': queryId,
      'vendor_id': vendorId,
      'sender_role': 'sub_vendor',
      'sender_id': SupabaseService.currentUser?.id,
      'sender_name': vendorName,
      'message': message.trim(),
    });
  }

  static Future<List<SubVendorTransactionAudit>> fetchTransactionAudits(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      final res = await client
          .from('sub_vendor_transaction_audit')
          .select('*')
          .eq('vendor_id', vendorId)
          .order('created_at', ascending: false)
          .limit(200);
      return (res as List<dynamic>)
          .map((e) => SubVendorTransactionAudit.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchTransactionAudits ($e)');
      return [];
    }
  }

  static Future<String?> getSignedAttachmentUrl(String storagePath) async {
    final client = _client;
    if (client == null) return null;
    if (storagePath.startsWith('http')) return storagePath;
    return await client.storage.from('sub-vendor-documents').createSignedUrl(storagePath, 3600);
  }

  // ============================================================================
  // 8. ADMIN MOBILE ENTRY HELPERS (SUB-VENDORS, MATERIAL OUTWARD & SITE ISSUES)
  // ============================================================================

  /// Fetch all Sub-Vendors for Admin selection on Android.
  static Future<List<SubVendor>> fetchAllVendors() async {
    final client = _client;
    if (client == null) return [];
    try {
      final res = await client
          .from('sub_vendors')
          .select('*')
          .order('name', ascending: true);
      return (res as List<dynamic>)
          .map((e) => SubVendor.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Error in SubVendorService.fetchAllVendors: $e');
      rethrow;
    }
  }

  /// Fetch active Material Master items from `solar_cost_material_master`.
  static Future<List<MaterialMasterItem>> fetchMaterialMasterCatalog() async {
    final client = _client;
    if (client == null) return [];
    try {
      final res = await client
          .from('solar_cost_material_master')
          .select('*')
          .eq('is_active', true)
          .order('display_order', ascending: true);
      return (res as List<dynamic>)
          .map((e) => MaterialMasterItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchMaterialMasterCatalog ($e)');
      return [];
    }
  }

  /// Record a multi-item Sub-Vendor Material Outward dispatch from Admin Mobile App
  /// using the exact atomic Postgres RPC `record_sub_vendor_material_outward`.
  static Future<SubVendorMaterialOutward> recordAdminMaterialOutward({
    required String vendorId,
    required String vendorName,
    required DateTime outwardDate,
    String? remarks,
    required List<SubVendorMaterialOutwardItem> items,
    String? assignmentId,
    String? customerId,
    String? customerName,
    String? consumerNo,
    String taxSupplyType = 'INTRA_STATE',
    String gstMode = 'EXCLUSIVE',
    bool gstInvoiceIssued = false,
  }) async {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase is not initialized.');
    }
    if (items.isEmpty) {
      throw ArgumentError('Material Outward entry must contain at least one item.');
    }

    final normSupply = taxSupplyType.trim().toUpperCase() == 'INTER_STATE' ? 'INTER_STATE' : 'INTRA_STATE';
    final normMode = gstMode.trim().toUpperCase() == 'INCLUSIVE' ? 'INCLUSIVE' : 'EXCLUSIVE';

    final normalizedItems = items.map((item) {
      final calc = SubVendorFinancialEngine.calculateOutwardRow(
        quantity: item.quantity,
        ratePerUnit: item.unitRate,
        gstPercentage: item.gstPercentage,
        gstMode: item.gstMode.isNotEmpty ? item.gstMode : normMode,
        taxSupplyType: normSupply,
        taxCategory: item.taxPercentageOrCategory,
      );
      return SubVendorMaterialOutwardItem(
        id: item.id,
        outwardId: item.outwardId,
        materialId: item.materialId,
        itemCode: item.itemCode,
        materialName: item.materialName.trim(),
        unit: item.unit.trim().isEmpty ? 'NOS' : item.unit.trim(),
        quantity: calc.quantity,
        unitRate: calc.ratePerUnit,
        gstMode: calc.gstMode,
        taxSupplyType: calc.taxSupplyType,
        taxCategory: calc.taxCategory,
        baseAmount: calc.baseAmount,
        gstPercentage: calc.gstPercentage,
        gstAmount: calc.gstAmount,
        cgstPercentage: calc.cgstPercentage,
        cgstAmount: calc.cgstAmount,
        sgstPercentage: calc.sgstPercentage,
        sgstAmount: calc.sgstAmount,
        igstPercentage: calc.igstPercentage,
        igstAmount: calc.igstAmount,
        totalPrice: calc.finalAmount,
      );
    }).toList();

    final totals = SubVendorFinancialEngine.calculateOutwardTotals(normalizedItems);
    final userId = SupabaseService.currentUser?.id;

    final itemsPayload = normalizedItems.map((i) => {
          'material_id': i.materialId,
          if (i.itemCode != null && i.itemCode!.trim().isNotEmpty) 'item_code': i.itemCode!.trim(),
          'material_name': i.materialName,
          'unit': i.unit,
          'quantity': i.quantity,
          'unit_rate': i.unitRate,
          'gst_mode': i.gstMode,
          'tax_supply_type': i.taxSupplyType,
          'tax_category': i.taxCategory,
          'base_amount': i.baseAmount,
          'gst_percentage': i.gstPercentage,
          'gst_amount': i.gstAmount,
          'cgst_percentage': i.cgstPercentage,
          'cgst_amount': i.cgstAmount,
          'sgst_percentage': i.sgstPercentage,
          'sgst_amount': i.sgstAmount,
          'igst_percentage': i.igstPercentage,
          'igst_amount': i.igstAmount,
          'total_price': i.totalPrice,
        }).toList();

    final rpcParams = <String, dynamic>{
      'p_vendor_id': vendorId,
      'p_outward_date': outwardDate.toIso8601String().split('T').first,
      'p_remarks': remarks?.trim().isEmpty == true ? null : remarks?.trim(),
      'p_items': itemsPayload,
      'p_created_by': userId,
      'p_tax_supply_type': normSupply,
      'p_gst_mode': normMode,
      'p_gst_invoice_issued': gstInvoiceIssued,
    };
    if (assignmentId != null && assignmentId.isNotEmpty) {
      rpcParams['p_assignment_id'] = assignmentId;
    }

    dynamic rpcRes;
    try {
      rpcRes = await client.rpc('record_sub_vendor_material_outward', params: rpcParams);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('PGRST202') || msg.contains('Could not find the function') || msg.contains('does not exist')) {
        rpcParams.remove('p_tax_supply_type');
        rpcParams.remove('p_gst_mode');
        rpcParams.remove('p_gst_invoice_issued');
        try {
          rpcRes = await client.rpc('record_sub_vendor_material_outward', params: rpcParams);
        } catch (_) {
          rpcParams.remove('p_assignment_id');
          rpcRes = await client.rpc('record_sub_vendor_material_outward', params: rpcParams);
        }
      } else {
        rethrow;
      }
    }

    final outwardId = rpcRes?['id']?.toString() ?? 'out_${DateTime.now().millisecondsSinceEpoch}';
    final outwardNumber = rpcRes?['outward_number']?.toString() ?? 'OUT-${DateTime.now().millisecondsSinceEpoch}';
    return SubVendorMaterialOutward(
      id: outwardId,
      outwardNumber: outwardNumber,
      vendorId: vendorId,
      vendorName: vendorName,
      outwardDate: SubVendorFinancialEngine.normalizeDate(outwardDate),
      taxSupplyType: normSupply,
      gstMode: normMode,
      totalItems: normalizedItems.length,
      totalQuantity: totals.totalQuantity,
      subtotal: totals.subtotal,
      totalCgst: totals.totalCgst,
      totalSgst: totals.totalSgst,
      totalIgst: totals.totalIgst,
      totalGst: totals.totalGst,
      totalValue: totals.grandTotal,
      gstInvoiceIssued: gstInvoiceIssued,
      remarks: remarks,
      status: 'Active',
      items: normalizedItems.map((i) => i.copyWith(outwardId: outwardId)).toList(),
      createdAt: DateTime.now(),
      assignmentId: assignmentId,
      customerId: rpcRes?['customer_id']?.toString() ?? customerId,
      customerName: rpcRes?['customer_name']?.toString() ?? customerName,
      consumerNo: rpcRes?['consumer_no']?.toString() ?? consumerNo,
    );
  }

  /// Record a direct site material issue or return into `vendor_material_transactions`.
  static Future<VendorMaterialTransaction> recordAdminSiteMaterialTransaction(
    VendorMaterialTransaction tx,
  ) async {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase is not initialized.');
    }
    final payload = tx.toJson()..remove('id');
    payload['created_by'] = SupabaseService.currentUser?.id;
    final res = await client
        .from('vendor_material_transactions')
        .insert(payload)
        .select()
        .single();
    return VendorMaterialTransaction.fromJson(Map<String, dynamic>.from(res));
  }
}

extension _OutwardItemCat on SubVendorMaterialOutwardItem {
  String get taxPercentageOrCategory =>
      gstPercentage <= 0 && taxCategory.toUpperCase() == 'TAXABLE' ? taxCategory : taxCategory;
}
