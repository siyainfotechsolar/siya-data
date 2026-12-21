/// Canonical table list and payload matching logic for Sub-Vendor Realtime sync.
///
/// Kept free of `supabase_flutter` so both unit tests and cross-platform apps
/// share identical Realtime subscription rules.
class SubVendorRealtimeConfig {
  /// Sub-Vendor primary profile table (`id` equals vendorId).
  static const String vendorRecordTable = 'sub_vendors';

  /// Tables scoped by a `vendor_id` column.
  static const List<String> vendorScopedTables = [
    'vendor_site_assignments',
    'vendor_material_transactions',
    'sub_vendor_material_outwards',
    'vendor_payouts',
    'vendor_gst_recoveries',
    'sub_vendor_account_ledger',
    'sub_vendor_notifications',
    'sub_vendor_queries',
    'sub_vendor_query_messages',
    'vendor_customer_payments',
    'sub_vendor_transaction_audit',
  ];

  /// Supporting CRM / item / bank tables linked indirectly without `vendor_id`.
  static const List<String> globalLinkedTables = [
    'sub_vendor_material_outward_items',
    'customer_payment_transactions',
    'consumer_records',
    'customer_quotations',
    'customer_documents',
    'msedcl_name_change_applications',
    'company_bank_accounts',
    'app_notifications',
  ];

  /// Every table monitored for Sub-Vendor Portal & Admin Sub-Vendor live sync.
  static List<String> get allTables => [
        vendorRecordTable,
        ...vendorScopedTables,
        ...globalLinkedTables,
      ];

  /// Determines whether a Postgres change payload should trigger a reload for [vendorId].
  ///
  /// If [vendorId] is `null` (Admin view across all vendors), always returns `true`.
  /// When [vendorId] is specified, listens cleanly across INSERT, UPDATE (including
  /// site reassignment away from a vendor), and DELETE events. Notice RLS already
  /// restricts rows sent over Supabase Realtime to only the authenticated vendor.
  static bool shouldReloadForPayload({
    required String table,
    required Map<String, dynamic> newRecord,
    required Map<String, dynamic> oldRecord,
    String? vendorId,
  }) {
    if (vendorId == null || vendorId.trim().isEmpty) {
      return true;
    }

    if (table == vendorRecordTable) {
      final newId = newRecord['id']?.toString();
      final oldId = oldRecord['id']?.toString();
      if (newId == null && oldId == null) return true;
      return newId == vendorId || oldId == vendorId;
    }

    if (table == 'app_notifications') {
      final newVid = newRecord['recipient_vendor_id']?.toString();
      final oldVid = oldRecord['recipient_vendor_id']?.toString();
      if (newVid == null && oldVid == null) return true;
      return newVid == vendorId || oldVid == vendorId;
    }

    if (table == 'msedcl_name_change_applications') {
      final newVid = newRecord['sub_vendor_id']?.toString();
      final oldVid = oldRecord['sub_vendor_id']?.toString();
      if (newVid == null && oldVid == null) return true;
      return newVid == vendorId || oldVid == vendorId;
    }

    if (vendorScopedTables.contains(table)) {
      final newVid = newRecord['vendor_id']?.toString();
      final oldVid = oldRecord['vendor_id']?.toString();
      // If Postgres DELETE payload carries PK only without replica identity full,
      // RLS has already authorized this row for the current vendor -> reload safely.
      if (newVid == null && oldVid == null) return true;
      return newVid == vendorId || oldVid == vendorId;
    }

    return true;
  }
}
