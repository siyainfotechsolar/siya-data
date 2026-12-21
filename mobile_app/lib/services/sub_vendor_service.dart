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

  static String _lastTenDigits(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  /// Paginates PostgREST queries in 1000-row batches so no records are silently dropped.
  static Future<List<Map<String, dynamic>>> _fetchAllPages(
    Future<List<dynamic>> Function(int from, int to) pageLoader, {
    int pageSize = 1000,
  }) async {
    final List<Map<String, dynamic>> all = [];
    int offset = 0;
    while (true) {
      final page = await pageLoader(offset, offset + pageSize - 1);
      for (final row in page) {
        all.add(Map<String, dynamic>.from(row as Map));
      }
      if (page.length < pageSize) break;
      offset += pageSize;
    }
    return all;
  }

  // ============================================================================
  // 1. SUB-VENDOR PROFILE RESOLUTION
  // ============================================================================

  /// Fetch sub-vendor profile associated with the currently signed-in user.
  /// Resolves auth_user_id -> email -> normalized 10-digit mobile via
  /// SECURITY DEFINER RPC `get_or_link_my_sub_vendor()` first, falling back cleanly.
  static Future<SubVendor?> fetchCurrentVendorProfile({
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return null;
    final user = SupabaseService.currentUser;
    if (user == null) return null;

    try {
      // 0. Preferred: SECURITY DEFINER RPC (bypasses RLS catch-22 on unlinked rows & self-links)
      try {
        final rpcRes = await client.rpc('get_or_link_my_sub_vendor');
        if (rpcRes is List && rpcRes.isNotEmpty) {
          return SubVendor.fromJson(Map<String, dynamic>.from(rpcRes.first as Map));
        }
        if (rpcRes is Map && rpcRes.isNotEmpty) {
          return SubVendor.fromJson(Map<String, dynamic>.from(rpcRes));
        }
      } catch (rpcErr) {
        debugPrint('Notice: get_or_link_my_sub_vendor fallback ($rpcErr)');
      }

      // 1. Try match by auth_user_id
      final byUid = await client
          .from('sub_vendors')
          .select('*')
          .eq('auth_user_id', user.id)
          .limit(1);
      if ((byUid as List).isNotEmpty) {
        return SubVendor.fromJson(Map<String, dynamic>.from(byUid.first as Map));
      }

      // 2. Fallback: case-insensitive email match
      final userEmail = user.email?.trim() ?? '';
      if (userEmail.isNotEmpty) {
        final byEmail = await client
            .from('sub_vendors')
            .select('*')
            .ilike('email', userEmail)
            .limit(1);
        if ((byEmail as List).isNotEmpty) {
          return SubVendor.fromJson(Map<String, dynamic>.from(byEmail.first as Map));
        }
      }

      // 3. Fallback: match by normalized profiles.mobile
      final profileRes = await client
          .from('profiles')
          .select('mobile')
          .eq('id', user.id)
          .maybeSingle();
      final normMobile = _lastTenDigits(profileRes?['mobile']?.toString() ?? '');
      if (normMobile.length == 10) {
        final byMobile = await client
            .from('sub_vendors')
            .select('*')
            .ilike('mobile', '%$normMobile')
            .limit(1);
        if ((byMobile as List).isNotEmpty) {
          return SubVendor.fromJson(Map<String, dynamic>.from(byMobile.first as Map));
        }
      }

      return null;
    } catch (e) {
      debugPrint('Error in SubVendorService.fetchCurrentVendorProfile: $e');
      if (rethrowOnError) rethrow;
      return null;
    }
  }

  // ============================================================================
  // 2. SITE ASSIGNMENTS
  // ============================================================================

  /// Fetch site assignments for a specific sub-vendor (enforced by RLS, paginated)
  static Future<List<VendorSiteAssignment>> fetchAssignments({
    required String vendorId,
    String? status,
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      final data = await _fetchAllPages((from, to) {
        var query = client
            .from('vendor_site_assignments')
            .select('*, consumer_records!customer_id(*)')
            .eq('vendor_id', vendorId);
        if (status != null && status != 'All') {
          query = query.eq('status', status);
        }
        return query.order('assigned_date', ascending: false).range(from, to);
      });

      return data.map((map) {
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
      if (rethrowOnError) rethrow;
      return [];
    }
  }

  // ============================================================================
  // 3. DYNAMIC MATERIAL TRANSACTIONS (ISSUES & RETURNS)
  // ============================================================================

  /// Fetch dynamic material transactions for a vendor or specific site (paginated)
  static Future<List<VendorMaterialTransaction>> fetchVendorMaterials(
    String vendorId, {
    String? assignmentId,
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      final data = await _fetchAllPages((from, to) {
        var query = client
            .from('vendor_material_transactions')
            .select('*, customer:consumer_records(name, consumer_no)')
            .eq('vendor_id', vendorId);
        if (assignmentId != null && assignmentId.isNotEmpty) {
          query = query.eq('assignment_id', assignmentId);
        }
        return query.order('transaction_date', ascending: false).range(from, to);
      });

      return data.map((map) {
        if (map['customer'] != null && map['customer'] is Map) {
          final cust = map['customer'] as Map;
          map['customer_name'] = cust['name'] ?? cust['customer_name'];
          map['consumer_number'] = cust['consumer_no'] ?? cust['consumer_number'];
        }
        return VendorMaterialTransaction.fromJson(map);
      }).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorMaterials: $e\n$stack');
      if (rethrowOnError) rethrow;
      return [];
    }
  }

  /// Fetch Material Outward Dispatches (Active + Cancelled for audit transparency, paginated)
  static Future<List<SubVendorMaterialOutward>> fetchVendorMaterialOutwards(
    String vendorId, {
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      final data = await _fetchAllPages((from, to) async {
        try {
          return await client
              .from('sub_vendor_material_outwards')
              .select('*, sub_vendor_material_outward_items(*), vendor_site_assignments(id, customer_id, payment_type, loan_bank_name, consumer_records(name, consumer_no))')
              .eq('vendor_id', vendorId)
              .order('outward_date', ascending: false)
              .range(from, to);
        } catch (_) {
          return await client
              .from('sub_vendor_material_outwards')
              .select('*, sub_vendor_material_outward_items(*)')
              .eq('vendor_id', vendorId)
              .order('outward_date', ascending: false)
              .range(from, to);
        }
      });

      return data.map((map) => SubVendorMaterialOutward.fromJson(map)).toList();
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchVendorMaterialOutwards: $e\n$stack');
      if (rethrowOnError) rethrow;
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
    List<VendorMaterialTransaction>? preloadedSiteMaterials,
    bool includeSiteMaterials = false,
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      final data = await _fetchAllPages((from, to) {
        return client
            .from('sub_vendor_account_ledger')
            .select('*')
            .eq('vendor_id', vendorId)
            .order('transaction_date', ascending: true)
            .order('created_at', ascending: true)
            .range(from, to);
      });
      final directRows = data
          .map((e) => SubVendorFinancialEngine.normalizeLedgerEntryPolarity(
                SubVendorAccountLedgerEntry.fromJson(e),
              ))
          .toList();

      final outwards = preloadedOutwards ?? await fetchVendorMaterialOutwards(vendorId, rethrowOnError: rethrowOnError);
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
        final base = 'Material Outward Dispatch (${o.totalItems} items, Qty: ${o.totalQuantity})';
        final part = (o.customerName != null && o.customerName!.trim().isNotEmpty)
            ? '$base | Site: ${o.customerName}'
            : base;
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
          particulars: part,
          taxableAmount: o.subtotal,
          gstAmount: o.totalGst,
          cgstAmount: o.totalCgst,
          sgstAmount: o.totalSgst,
          igstAmount: o.totalIgst,
          remarks: o.remarks,
          status: o.status,
          createdAt: o.createdAt ?? o.outwardDate,
          updatedAt: o.updatedAt,
        ));
        mirroredRefIds.add(o.id);
      }

      if (includeSiteMaterials) {
        final siteMaterials = preloadedSiteMaterials ?? await fetchVendorMaterials(vendorId, rethrowOnError: rethrowOnError);
        for (final vmt in siteMaterials) {
          if (!vmt.isActive || vmt.isReceiptAck) continue;
          if (vmt.totalAmount <= 0) continue;
          final synthId = 'vmt_${vmt.id}';
          if (mirroredRefIds.contains(vmt.id) || combined.any((e) => e.id == synthId)) {
            continue;
          }
          combined.add(SubVendorAccountLedgerEntry(
            id: synthId,
            vendorId: vmt.vendorId,
            vendorName: '',
            transactionDate: vmt.transactionDate,
            transactionType: vmt.isReturn ? 'MATERIAL_PAYMENT' : 'MATERIAL_OUTWARD',
            category: 'MATERIAL',
            creditAmount: vmt.isReturn ? vmt.totalAmount : 0.0,
            debitAmount: vmt.isReturn ? 0.0 : vmt.totalAmount,
            referenceNumber: vmt.challanNumber ?? vmt.invoiceNumber ?? 'SITE-${vmt.assignmentId.length >= 8 ? vmt.assignmentId.substring(0, 8) : vmt.assignmentId}',
            referenceId: vmt.id,
            paymentMode: 'Inventory',
            particulars: vmt.isReturn
                ? 'Site Material Return: ${vmt.itemName} (${vmt.quantity} ${vmt.unit})'
                : 'Site Material Given: ${vmt.itemName} (${vmt.quantity} ${vmt.unit})',
            taxableAmount: vmt.taxableAmount,
            gstAmount: vmt.gstAmount,
            remarks: vmt.remarks,
            status: 'Active',
            createdAt: vmt.createdAt ?? vmt.transactionDate,
          ));
          mirroredRefIds.add(vmt.id);
        }
      }

      final deduped = SubVendorFinancialEngine.deduplicateById(combined, (e) => e.id)
        ..sort((a, b) {
          final dCmp = SubVendorFinancialEngine.normalizeDate(a.transactionDate)
              .compareTo(SubVendorFinancialEngine.normalizeDate(b.transactionDate));
          if (dCmp != 0) return dCmp;
          return (a.createdAt ?? a.transactionDate).compareTo(b.createdAt ?? b.transactionDate);
        });

      int runningPaise = 0;
      for (var i = 0; i < deduped.length; i++) {
        final e = deduped[i];
        if (e.isActive) {
          runningPaise += SubVendorFinancialEngine.toPaise(e.creditAmount) -
              SubVendorFinancialEngine.toPaise(e.debitAmount);
        }
        deduped[i] = e.copyWith(runningBalance: SubVendorFinancialEngine.fromPaise(runningPaise));
      }

      return deduped;
    } catch (e) {
      debugPrint('Notice: fetchVendorLedgerEntries check ($e)');
      if (rethrowOnError) rethrow;
      return [];
    }
  }

  // ============================================================================
  // 5. FINANCIAL CALCULATIONS & SUMMARIES
  // ============================================================================

  /// Fetch GST recoveries (Approved / Collected) for a Sub-Vendor.
  static Future<List<VendorGstRecovery>> fetchVendorGstRecoveries(String vendorId) async {
    final client = _client;
    if (client == null) return [];
    try {
      final gstRes = await client
          .from('vendor_gst_recoveries')
          .select('*')
          .eq('vendor_id', vendorId);
      return (gstRes as List<dynamic>)
          .map((e) => VendorGstRecovery.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Notice: fetchVendorGstRecoveries check ($e)');
      return [];
    }
  }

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

      gstRecoveries = await fetchVendorGstRecoveries(vendorId);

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

      ledgerEntries = await fetchVendorLedgerEntries(
        vendorId,
        preloadedOutwards: materialOutwards,
      );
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
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    try {
      final data = await _fetchAllPages((from, to) {
        var query = client
            .from('vendor_customer_payments')
            .select('*, customer:consumer_records(name, consumer_no)')
            .eq('vendor_id', vendorId);
        if (assignmentId != null && assignmentId.isNotEmpty) {
          query = query.eq('assignment_id', assignmentId);
        }
        return query.order('payment_date', ascending: false).range(from, to);
      });

      final payments = data.map((map) {
        if (map['customer'] != null && map['customer'] is Map) {
          final cust = map['customer'] as Map;
          map['customer_name'] = cust['name'] ?? cust['customer_name'];
          map['consumer_no'] ??= cust['consumer_no'] ?? cust['consumer_number'];
        }
        return VendorCustomerPayment.fromJson(map);
      }).toList();

      // Also merge non-duplicate valid CRM customer_payment_transactions for assigned sites
      List<VendorCustomerPayment> mergedPayments = payments;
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
          final List<Map<String, dynamic>> cptRows = [];
          for (var i = 0; i < customerIds.length; i += 40) {
            final chunk = customerIds.sublist(
              i,
              i + 40 > customerIds.length ? customerIds.length : i + 40,
            );
            final chunkData = await _fetchAllPages((from, to) {
              return client
                  .from('customer_payment_transactions')
                  .select('*')
                  .inFilter('customer_id', chunk)
                  .order('payment_date', ascending: false)
                  .range(from, to);
            });
            cptRows.addAll(chunkData);
          }

          mergedPayments = SubVendorCustomerReceivablesSummary.mergeCrmTransactions(
            existingPayments: payments,
            crmRows: cptRows,
            activeSites: targetSites,
          );
        }
      } catch (cptErr) {
        debugPrint('Notice: CRM customer_payment_transactions merge skipped ($cptErr)');
      }

      return SubVendorFinancialEngine.deduplicateById(mergedPayments, (e) => e.id);
    } catch (e, stack) {
      debugPrint('Error in SubVendorService.fetchCustomerPayments: $e\n$stack');
      if (rethrowOnError) rethrow;
      return [];
    }
  }

  /// Fetch Customer Quotations (`customer_quotations` & `customer_documents`) scoped
  /// strictly to the vendor's active assigned or PM Surya Ghar customers (read-only).
  static Future<List<SolarQuotation>> fetchQuotationsForSites({
    required List<VendorSiteAssignment> assignments,
    String? subVendorId,
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    final activeSites = SubVendorFinancialEngine.filterActiveAssignments(assignments);
    final customerIds = activeSites
        .map((a) => a.customerId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final consumerNos = activeSites
        .map((a) => (a.consumerNo ?? '').trim())
        .where((c) => c.isNotEmpty)
        .toSet();

    final custNameMap = <String, String>{
      for (final a in activeSites)
        if (a.customerId.isNotEmpty && (a.customerName?.isNotEmpty ?? false))
          a.customerId: a.customerName!,
    };
    final capacityMap = <String, String>{
      for (final a in activeSites)
        if (a.customerId.isNotEmpty && a.siteCapacityKw > 0)
          a.customerId: '${a.siteCapacityKw.toStringAsFixed(a.siteCapacityKw % 1 == 0 ? 0 : 1)} kW',
    };

    if (subVendorId != null && subVendorId.isNotEmpty) {
      try {
        final pmRows = await client
            .from('pm_surya_ghar_registrations')
            .select('customer_id, consumer_no, system_capacity, consumer_records(name)')
            .eq('sub_vendor_id', subVendorId)
            .eq('is_active', true);
        for (final raw in (pmRows as List<dynamic>)) {
          final m = Map<String, dynamic>.from(raw as Map);
          final cid = m['customer_id']?.toString() ?? '';
          final cno = m['consumer_no']?.toString().trim() ?? '';
          final crMap = m['consumer_records'] is Map ? m['consumer_records'] as Map : null;
          final cname = crMap?['name']?.toString().trim() ?? '';
          final cap = m['system_capacity']?.toString().trim() ?? '';
          if (cid.isNotEmpty) {
            customerIds.add(cid);
            if (cname.isNotEmpty) custNameMap.putIfAbsent(cid, () => cname);
            if (cap.isNotEmpty) capacityMap.putIfAbsent(cid, () => cap);
          }
          if (cno.isNotEmpty) consumerNos.add(cno);
        }
      } catch (e) {
        debugPrint('Notice: fetchQuotationsForSites PM linkage ($e)');
      }
    }

    if (customerIds.isEmpty && consumerNos.isEmpty) return [];

    final List<SolarQuotation> results = [];
    final seen = <String>{};

    void addUnique(SolarQuotation q) {
      final key = '${q.quotationNo.trim().toUpperCase()}_${ConsumerNoNormalizer.normalize(q.consumerNo)}';
      if (seen.add(key)) {
        results.add(q);
      }
    }

    try {
      final custIdList = customerIds.toList();
      for (var i = 0; i < custIdList.length; i += 40) {
        final chunk = custIdList.sublist(
          i,
          i + 40 > custIdList.length ? custIdList.length : i + 40,
        );
        try {
          final qRows = await _fetchAllPages((from, to) {
            return client
                .from('customer_quotations')
                .select('*')
                .inFilter('customer_id', chunk)
                .order('created_at', ascending: false)
                .range(from, to);
          });
          for (final r in qRows) {
            addUnique(SolarQuotation.fromJson(r));
          }
        } catch (e) {
          debugPrint('Notice: customer_quotations chunk ($e)');
        }

        try {
          final docRows = await _fetchAllPages((from, to) {
            return client
                .from('customer_documents')
                .select('id, customer_id, consumer_no, document_type, document_name, file_url, extracted_data, created_at')
                .inFilter('document_type', ['Bank Loan Quotation', 'Solar Quotation'])
                .inFilter('customer_id', chunk)
                .order('created_at', ascending: false)
                .range(from, to);
          });
          for (final row in docRows) {
            final cid = row['customer_id']?.toString() ?? '';
            final parsed = SubVendorCustomerReceivablesSummary.parseQuotationDocumentRow(
              row,
              fallbackCustomerName: custNameMap[cid],
              fallbackCapacity: capacityMap[cid],
            );
            if (parsed != null) addUnique(parsed);
          }
        } catch (e) {
          debugPrint('Notice: quotation docs chunk ($e)');
        }
      }

      if (consumerNos.isNotEmpty) {
        final consList = consumerNos.toList();
        for (var i = 0; i < consList.length; i += 40) {
          final chunk = consList.sublist(
            i,
            i + 40 > consList.length ? consList.length : i + 40,
          );
          try {
            final qRows = await _fetchAllPages((from, to) {
              return client
                  .from('customer_quotations')
                  .select('*')
                  .inFilter('consumer_no', chunk)
                  .order('created_at', ascending: false)
                  .range(from, to);
            });
            for (final r in qRows) {
              addUnique(SolarQuotation.fromJson(r));
            }
          } catch (_) {}
          try {
            final docRows = await _fetchAllPages((from, to) {
              return client
                  .from('customer_documents')
                  .select('id, customer_id, consumer_no, document_type, document_name, file_url, extracted_data, created_at')
                  .inFilter('document_type', ['Bank Loan Quotation', 'Solar Quotation'])
                  .inFilter('consumer_no', chunk)
                  .order('created_at', ascending: false)
                  .range(from, to);
            });
            for (final row in docRows) {
              final cid = row['customer_id']?.toString() ?? '';
              final parsed = SubVendorCustomerReceivablesSummary.parseQuotationDocumentRow(
                row,
                fallbackCustomerName: custNameMap[cid],
                fallbackCapacity: capacityMap[cid],
              );
              if (parsed != null) addUnique(parsed);
            }
          } catch (_) {}
        }
      }

      final merged = SubVendorCustomerReceivablesSummary.withMissingSiteQuotations(
        existing: results,
        assignments: activeSites,
      );
      merged.sort((a, b) => b.quotationDate.compareTo(a.quotationDate));
      return merged;
    } catch (e, stack) {
      debugPrint('Notice: fetchQuotationsForSites ($e)\n$stack');
      if (rethrowOnError) rethrow;
      return [];
    }
  }

  /// Fetch Customer Margin Money Receipts (`customer_documents`) scoped strictly
  /// to the vendor's active assigned or PM Surya Ghar customers.
  static Future<List<CustomerMarginReceipt>> fetchMarginReceiptsForSites({
    required List<VendorSiteAssignment> assignments,
    String? subVendorId,
    bool rethrowOnError = false,
  }) async {
    final client = _client;
    if (client == null) return [];
    final activeSites = SubVendorFinancialEngine.filterActiveAssignments(assignments);
    final customerIds = activeSites
        .map((a) => a.customerId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final consumerNos = activeSites
        .map((a) => (a.consumerNo ?? '').trim())
        .where((c) => c.isNotEmpty)
        .toSet();

    final custNameMap = <String, String>{
      for (final a in activeSites)
        if (a.customerId.isNotEmpty && (a.customerName?.isNotEmpty ?? false))
          a.customerId: a.customerName!,
    };

    if (subVendorId != null && subVendorId.isNotEmpty) {
      try {
        final pmRows = await client
            .from('pm_surya_ghar_registrations')
            .select('customer_id, consumer_no, consumer_records(name)')
            .eq('sub_vendor_id', subVendorId)
            .eq('is_active', true);
        for (final raw in (pmRows as List<dynamic>)) {
          final m = Map<String, dynamic>.from(raw as Map);
          final cid = m['customer_id']?.toString() ?? '';
          final cno = m['consumer_no']?.toString().trim() ?? '';
          final crMap = m['consumer_records'] is Map ? m['consumer_records'] as Map : null;
          final cname = crMap?['name']?.toString().trim() ?? '';
          if (cid.isNotEmpty) {
            customerIds.add(cid);
            if (cname.isNotEmpty) custNameMap.putIfAbsent(cid, () => cname);
          }
          if (cno.isNotEmpty) consumerNos.add(cno);
        }
      } catch (_) {}
    }

    if (customerIds.isEmpty && consumerNos.isEmpty) return [];

    try {
      final List<CustomerMarginReceipt> receipts = [];
      final seen = <String>{};

      void addRow(Map<String, dynamic> row) {
        final parsed = SubVendorCustomerReceivablesSummary.parseMarginReceiptDocumentRow(
          row,
          fallbackCustomerName: custNameMap[row['customer_id']?.toString() ?? ''],
        );
        if (parsed == null) return;
        final key = '${parsed.receiptNo.trim().toUpperCase()}_${ConsumerNoNormalizer.normalize(parsed.consumerNo)}';
        if (seen.add(key)) {
          receipts.add(parsed);
        }
      }

      final custIdList = customerIds.toList();
      for (var i = 0; i < custIdList.length; i += 40) {
        final chunk = custIdList.sublist(
          i,
          i + 40 > custIdList.length ? custIdList.length : i + 40,
        );
        final rows = await _fetchAllPages((from, to) {
          return client
              .from('customer_documents')
              .select('id, customer_id, consumer_no, document_name, file_url, extracted_data, created_at')
              .eq('document_type', 'Customer Margin Money Receipt')
              .inFilter('customer_id', chunk)
              .order('created_at', ascending: false)
              .range(from, to);
        });
        for (final row in rows) {
          addRow(row);
        }
      }

      final consList = consumerNos.toList();
      for (var i = 0; i < consList.length; i += 40) {
        final chunk = consList.sublist(
          i,
          i + 40 > consList.length ? consList.length : i + 40,
        );
        final rows = await _fetchAllPages((from, to) {
          return client
              .from('customer_documents')
              .select('id, customer_id, consumer_no, document_name, file_url, extracted_data, created_at')
              .eq('document_type', 'Customer Margin Money Receipt')
              .inFilter('consumer_no', chunk)
              .order('created_at', ascending: false)
              .range(from, to);
        });
        for (final row in rows) {
          addRow(row);
        }
      }

      final merged = SubVendorCustomerReceivablesSummary.withMissingSiteMarginReceipts(
        existing: receipts,
        assignments: activeSites,
      );
      merged.sort((a, b) => b.receiptDate.compareTo(a.receiptDate));
      return merged;
    } catch (e, stack) {
      debugPrint('Notice: fetchMarginReceiptsForSites ($e)\n$stack');
      if (rethrowOnError) rethrow;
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
    if (rpcRes?['id'] != null) {
      try {
        await client.from('sub_vendor_material_outwards').update({
          'tax_supply_type': normSupply,
          'gst_mode': normMode,
          'gst_invoice_issued': gstInvoiceIssued,
          if (assignmentId != null && assignmentId.isNotEmpty) 'assignment_id': assignmentId,
          if (customerId != null && customerId.isNotEmpty) 'customer_id': customerId,
        }).eq('id', outwardId);
      } catch (_) {}
    }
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
