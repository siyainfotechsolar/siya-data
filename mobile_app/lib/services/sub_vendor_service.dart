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

  /// Fetch active Material Outward Dispatches (with line items) for this sub-vendor
  static Future<List<SubVendorMaterialOutward>> fetchVendorMaterialOutwards(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      final response = await client
          .from('sub_vendor_material_outwards')
          .select('*, sub_vendor_material_outward_items(*)')
          .eq('vendor_id', vendorId)
          .eq('status', 'Active')
          .order('outward_date', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      return data
          .map((json) => SubVendorMaterialOutward.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorMaterialOutwards: $e\n$stack');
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

  /// Fetch active passbook ledger entries (Advances, Direct Material Payments, Refunds)
  static Future<List<SubVendorAccountLedgerEntry>> fetchVendorLedgerEntries(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      final response = await client
          .from('sub_vendor_account_ledger')
          .select('*')
          .eq('vendor_id', vendorId)
          .eq('status', 'Active')
          .order('transaction_date', ascending: false)
          .order('created_at', ascending: false);
      final List<dynamic> data = response as List<dynamic>;
      return data
          .map((e) => SubVendorAccountLedgerEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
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
            final status = (row['status'] as String? ?? 'Valid').trim();
            final deleted = row['deleted'] == true;
            final verStatus = (row['verification_status'] as String? ?? 'Pending').trim();
            if (status != 'Valid' || deleted || verStatus == 'Rejected' || verStatus == 'Void') {
              continue;
            }
            final amt = (row['amount'] as num?)?.toDouble() ?? 0.0;
            final custId = row['customer_id']?.toString() ?? '';
            final a = assignByCustomer[custId];
            if (amt <= 0 || a == null) continue;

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
                status: 'Approved',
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
}
