import 'sub_vendor_portal_models.dart';

/// Canonical SIYA ONE Notification Types (Section 3 of spec).
class AppNotificationTypes {
  static const String newRecord = 'NEW_RECORD';
  static const String updatedRecord = 'UPDATED_RECORD';
  static const String paymentReceived = 'PAYMENT_RECEIVED';
  static const String paymentPending = 'PAYMENT_PENDING';
  static const String materialDispatched = 'MATERIAL_DISPATCHED';
  static const String materialReceived = 'MATERIAL_RECEIVED';
  static const String siteAssigned = 'SITE_ASSIGNED';
  static const String taskAssigned = 'TASK_ASSIGNED';
  static const String gstUpdate = 'GST_UPDATE';
  static const String ledgerUpdate = 'LEDGER_UPDATE';
  static const String importantAlert = 'IMPORTANT_ALERT';
  static const String adminAnnouncement = 'ADMIN_ANNOUNCEMENT';

  static const List<String> all = [
    newRecord,
    updatedRecord,
    paymentReceived,
    paymentPending,
    materialDispatched,
    materialReceived,
    siteAssigned,
    taskAssigned,
    gstUpdate,
    ledgerUpdate,
    importantAlert,
    adminAnnouncement,
  ];

  static String label(String type) {
    switch (type.toUpperCase()) {
      case newRecord:
        return 'New Record';
      case updatedRecord:
        return 'Updated Record';
      case paymentReceived:
        return 'Payment Received';
      case paymentPending:
        return 'Payment Pending';
      case materialDispatched:
        return 'Material Dispatched';
      case materialReceived:
        return 'Material Received';
      case siteAssigned:
        return 'Site Assigned';
      case taskAssigned:
        return 'Task Assigned';
      case gstUpdate:
        return 'GST Update';
      case ledgerUpdate:
        return 'Ledger Update';
      case importantAlert:
        return 'Important Alert';
      case adminAnnouncement:
        return 'Admin Announcement';
      default:
        return type.replaceAll('_', ' ');
    }
  }
}

/// Canonical SIYA ONE Notification Module Names (Section 1 of spec).
class AppNotificationModules {
  static const String customerMaster = 'customer_master';
  static const String newCustomer = 'new_customer';
  static const String pmSuryaGhar = 'pm_surya_ghar';
  static const String siteAssignment = 'site_assignment';
  static const String subVendor = 'sub_vendor';
  static const String materialOutward = 'material_outward';
  static const String materialTracking = 'material_tracking';
  static const String materialReceiptReturn = 'material_receipt_return';
  static const String customerPayments = 'customer_payments';
  static const String marginReceipt = 'margin_receipt';
  static const String customerCash = 'customer_cash';
  static const String loanAccount = 'loan_account';
  static const String subVendorPayments = 'sub_vendor_payments';
  static const String advanceDeposit = 'advance_deposit';
  static const String gst = 'gst';
  static const String ledger = 'ledger';
  static const String reports = 'reports';
  static const String tasks = 'tasks';
  static const String leads = 'leads';
  static const String invoices = 'invoices';
  static const String msedclChangeOfName = 'msedcl_change_of_name';
  static const String systemAnnouncement = 'system_announcement';

  static const List<String> all = [
    customerMaster,
    newCustomer,
    pmSuryaGhar,
    siteAssignment,
    subVendor,
    materialOutward,
    materialTracking,
    materialReceiptReturn,
    customerPayments,
    marginReceipt,
    customerCash,
    loanAccount,
    subVendorPayments,
    advanceDeposit,
    gst,
    ledger,
    reports,
    tasks,
    leads,
    invoices,
    msedclChangeOfName,
    systemAnnouncement,
  ];

  static String label(String module) {
    switch (module.toLowerCase()) {
      case customerMaster:
        return 'Customer Master';
      case newCustomer:
        return 'New Customer Entry';
      case pmSuryaGhar:
        return 'PM Surya Ghar';
      case siteAssignment:
        return 'Site Assignment';
      case subVendor:
        return 'Sub Vendor Management';
      case materialOutward:
        return 'Material Outward';
      case materialTracking:
        return 'Material Tracking';
      case materialReceiptReturn:
        return 'Material Received / Return';
      case customerPayments:
        return 'Customer Payments';
      case marginReceipt:
        return 'Margin Receipt';
      case customerCash:
        return 'Customer Cash Collection';
      case loanAccount:
        return 'Loan Account';
      case subVendorPayments:
        return 'Sub Vendor Payments';
      case advanceDeposit:
        return 'Advance / Deposit';
      case gst:
        return 'Input GST / Output GST';
      case ledger:
        return 'Ledger';
      case reports:
        return 'Reports';
      case tasks:
        return 'Tasks';
      case leads:
        return 'Leads';
      case invoices:
        return 'Invoices';
      case msedclChangeOfName:
        return 'MSEDCL Change of Name';
      case systemAnnouncement:
        return 'Announcement';
      default:
        return module.replaceAll('_', ' ');
    }
  }

  /// Maps notification module name to the RBAC permission key in `profiles.permissions`.
  static String? permissionKeyForModule(String module) {
    switch (module.toLowerCase()) {
      case customerMaster:
      case newCustomer:
      case msedclChangeOfName:
        return 'customer';
      case pmSuryaGhar:
        return 'pm_surya_ghar';
      case siteAssignment:
      case subVendor:
      case materialOutward:
      case materialTracking:
      case materialReceiptReturn:
      case subVendorPayments:
      case advanceDeposit:
      case gst:
      case ledger:
        return 'sub_vendor';
      case customerPayments:
      case marginReceipt:
      case customerCash:
        return 'payment';
      case loanAccount:
        return 'loan';
      case reports:
        return 'reports';
      case invoices:
        return 'invoices';
      case tasks:
        return 'followup';
      case leads:
        return 'leads';
      case systemAnnouncement:
        return null; // Accessible to every signed-in user
      default:
        return 'customer';
    }
  }
}

/// Privacy helper ensuring lock-screen push previews never expose raw financial
/// amounts, phone numbers, or bank account identifiers.
class NotificationPrivacyHelper {
  static final RegExp _currencyOrLongDigits = RegExp(
    r'(₹\s*[\d,]+(?:\.\d+)?|Rs\.?\s*[\d,]+(?:\.\d+)?|\b\d{9,18}\b)',
    caseSensitive: false,
  );

  static String buildSafePushPreview({
    required String moduleName,
    required String notificationType,
    String? referenceLabel,
  }) {
    final mod = AppNotificationModules.label(moduleName);
    final ref = referenceLabel?.trim();
    final safeRef = (ref != null && ref.isNotEmpty && !_currencyOrLongDigits.hasMatch(ref))
        ? ref.substring(0, ref.length > 28 ? 28 : ref.length)
        : null;

    if (notificationType == AppNotificationTypes.adminAnnouncement) {
      return 'New announcement in SIYA ONE. Tap to read.';
    }
    if (safeRef != null) {
      return '$mod update ($safeRef). Open SIYA ONE to view details.';
    }
    return 'New $mod notification in SIYA ONE. Tap to open.';
  }

  /// Redacts sensitive digits/amounts if raw message is passed through fallback previewer.
  static String sanitizeTextForLockScreen(String text) {
    return text.replaceAll(_currencyOrLongDigits, '[Protected]').trim();
  }
}

/// Permission helper checking whether a signed-in user may open a notification route.
class NotificationPermissionHelper {
  static bool canAccess({
    required String role,
    required String moduleName,
    Map<String, dynamic>? permissions,
  }) {
    final normalizedRole = role.trim().toLowerCase();
    if (normalizedRole == 'admin' ||
        normalizedRole == 'super_admin' ||
        normalizedRole == 'owner') {
      return true;
    }

    if (normalizedRole == 'sub_vendor' || normalizedRole == 'vendor') {
      return const {
        AppNotificationModules.siteAssignment,
        AppNotificationModules.subVendor,
        AppNotificationModules.pmSuryaGhar,
        AppNotificationModules.materialOutward,
        AppNotificationModules.materialTracking,
        AppNotificationModules.materialReceiptReturn,
        AppNotificationModules.customerPayments,
        AppNotificationModules.marginReceipt,
        AppNotificationModules.customerCash,
        AppNotificationModules.loanAccount,
        AppNotificationModules.subVendorPayments,
        AppNotificationModules.advanceDeposit,
        AppNotificationModules.gst,
        AppNotificationModules.ledger,
        AppNotificationModules.reports,
        AppNotificationModules.msedclChangeOfName,
        AppNotificationModules.systemAnnouncement,
      }.contains(moduleName.toLowerCase());
    }

    // Staff permission gate
    final permKey = AppNotificationModules.permissionKeyForModule(moduleName);
    if (permKey == null) return true;
    // Empty map ({}) explicitly means "No Access" -> fail closed instead of falling back
    if (permissions != null) {
      final actions = permissions[permKey];
      return actions is List && actions.isNotEmpty;
    }

    switch (normalizedRole) {
      case 'installation_staff':
        return permKey == 'installation' || permKey == 'customer';
      case 'loan_staff':
        return permKey == 'loan' ||
            permKey == 'customer' ||
            permKey == 'followup' ||
            permKey == 'pm_surya_ghar';
      case 'sales':
      case 'sales_person':
        return permKey == 'leads' ||
            permKey == 'customer' ||
            permKey == 'followup' ||
            permKey == 'pm_surya_ghar';
      case 'accounts':
        return permKey == 'payment' ||
            permKey == 'subsidy' ||
            permKey == 'customer' ||
            permKey == 'invoices' ||
            permKey == 'pm_surya_ghar';
      case 'office_staff':
      case 'staff':
        return permKey == 'customer' ||
            permKey == 'pm_surya_ghar' ||
            permKey == 'loan' ||
            permKey == 'installation' ||
            permKey == 'payment' ||
            permKey == 'followup' ||
            permKey == 'leads';
      case 'viewer':
        return permKey == 'customer' ||
            permKey == 'pm_surya_ghar' ||
            permKey == 'reports' ||
            permKey == 'followup';
      default:
        // Fail closed for unrecognized or missing roles
        return false;
    }
  }
}

/// Centralized notification model across Android App, Admin Web Panel & Sub-Vendor Portal.
class AppNotificationItem {
  final String id;
  final String? recipientUserId;
  final String recipientRole;
  final String? recipientVendorId;
  final String notificationType;
  final String moduleName;
  final String title;
  final String message;
  final String pushPreview;
  final String? referenceType;
  final String? referenceId;
  final String? referenceLabel;
  final String routeTarget;
  final Map<String, dynamic> metadata;
  final String? senderUserId;
  final String senderName;
  final String? eventKey;
  final bool isRead;
  final DateTime? readAt;
  final String deliveryStatus;
  final int pushAttempts;
  final String? lastError;
  final DateTime? deliveredAt;
  final DateTime createdAt;
  final bool isLegacySubVendorSource;

  const AppNotificationItem({
    required this.id,
    this.recipientUserId,
    required this.recipientRole,
    this.recipientVendorId,
    required this.notificationType,
    required this.moduleName,
    required this.title,
    required this.message,
    required this.pushPreview,
    this.referenceType,
    this.referenceId,
    this.referenceLabel,
    required this.routeTarget,
    this.metadata = const {},
    this.senderUserId,
    required this.senderName,
    this.eventKey,
    this.isRead = false,
    this.readAt,
    this.deliveryStatus = 'in_app_only',
    this.pushAttempts = 0,
    this.lastError,
    this.deliveredAt,
    required this.createdAt,
    this.isLegacySubVendorSource = false,
  });

  factory AppNotificationItem.fromJson(Map<String, dynamic> json) {
    final module = (json['module_name'] ?? json['route_target'] ?? 'system_announcement').toString();
    final type = (json['notification_type'] ?? AppNotificationTypes.updatedRecord).toString();
    final refLabel = json['reference_label']?.toString();
    final rawMeta = json['metadata'];
    return AppNotificationItem(
      id: (json['id'] ?? '').toString(),
      recipientUserId: json['recipient_user_id']?.toString(),
      recipientRole: (json['recipient_role'] ?? 'staff').toString(),
      recipientVendorId: json['recipient_vendor_id']?.toString(),
      notificationType: type,
      moduleName: module,
      title: (json['title'] ?? 'SIYA ONE Update').toString(),
      message: (json['message'] ?? '').toString(),
      pushPreview: (json['push_preview']?.toString().trim().isNotEmpty ?? false)
          ? json['push_preview'].toString()
          : NotificationPrivacyHelper.buildSafePushPreview(
              moduleName: module,
              notificationType: type,
              referenceLabel: refLabel,
            ),
      referenceType: json['reference_type']?.toString(),
      referenceId: json['reference_id']?.toString(),
      referenceLabel: refLabel,
      routeTarget: (json['route_target'] ?? module).toString(),
      metadata: rawMeta is Map ? Map<String, dynamic>.from(rawMeta) : const {},
      senderUserId: json['sender_user_id']?.toString(),
      senderName: (json['sender_name'] ?? 'System').toString(),
      eventKey: json['event_key']?.toString(),
      isRead: json['is_read'] == true,
      readAt: json['read_at'] != null ? DateTime.tryParse(json['read_at'].toString()) : null,
      deliveryStatus: (json['delivery_status'] ?? 'in_app_only').toString(),
      pushAttempts: (json['push_attempts'] as num?)?.toInt() ?? 0,
      lastError: json['last_error']?.toString(),
      deliveredAt: json['delivered_at'] != null ? DateTime.tryParse(json['delivered_at'].toString()) : null,
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  /// Adapts a legacy `sub_vendor_notifications` row for seamless unified rendering.
  factory AppNotificationItem.fromSubVendorNotification(SubVendorNotification n) {
    final module = _mapLegacyCategoryToModule(n.category);
    final type = _mapLegacyCategoryToType(n.category);
    return AppNotificationItem(
      id: n.id,
      recipientRole: 'sub_vendor',
      recipientVendorId: n.vendorId,
      notificationType: type,
      moduleName: module,
      title: n.title,
      message: n.message,
      pushPreview: NotificationPrivacyHelper.buildSafePushPreview(
        moduleName: module,
        notificationType: type,
      ),
      referenceType: n.referenceType,
      referenceId: n.referenceId,
      routeTarget: module,
      senderName: 'Admin',
      eventKey: 'svn_${n.id}',
      isRead: n.isRead,
      readAt: n.readAt,
      createdAt: n.createdAt,
      isLegacySubVendorSource: true,
    );
  }

  static String _mapLegacyCategoryToModule(String category) {
    switch (category.toUpperCase()) {
      case 'NEW_SITE':
      case 'SITE_UPDATED':
        return AppNotificationModules.siteAssignment;
      case 'MATERIAL_OUTWARD':
        return AppNotificationModules.materialOutward;
      case 'PAYMENT_RECORDED':
        return AppNotificationModules.subVendorPayments;
      case 'STATEMENT_AVAILABLE':
        return AppNotificationModules.reports;
      case 'ADMIN_NOTICE':
        return AppNotificationModules.systemAnnouncement;
      default:
        return AppNotificationModules.subVendor;
    }
  }

  static String _mapLegacyCategoryToType(String category) {
    switch (category.toUpperCase()) {
      case 'NEW_SITE':
        return AppNotificationTypes.siteAssigned;
      case 'MATERIAL_OUTWARD':
        return AppNotificationTypes.materialDispatched;
      case 'PAYMENT_RECORDED':
        return AppNotificationTypes.paymentReceived;
      case 'TRANSACTION_CANCELLED':
      case 'QUERY_RESPONSE':
        return AppNotificationTypes.importantAlert;
      case 'STATEMENT_AVAILABLE':
        return AppNotificationTypes.ledgerUpdate;
      case 'ADMIN_NOTICE':
        return AppNotificationTypes.adminAnnouncement;
      default:
        return AppNotificationTypes.updatedRecord;
    }
  }

  AppNotificationItem copyWith({
    bool? isRead,
    DateTime? readAt,
    String? deliveryStatus,
  }) {
    return AppNotificationItem(
      id: id,
      recipientUserId: recipientUserId,
      recipientRole: recipientRole,
      recipientVendorId: recipientVendorId,
      notificationType: notificationType,
      moduleName: moduleName,
      title: title,
      message: message,
      pushPreview: pushPreview,
      referenceType: referenceType,
      referenceId: referenceId,
      referenceLabel: referenceLabel,
      routeTarget: routeTarget,
      metadata: metadata,
      senderUserId: senderUserId,
      senderName: senderName,
      eventKey: eventKey,
      isRead: isRead ?? this.isRead,
      readAt: readAt ?? this.readAt,
      deliveryStatus: deliveryStatus ?? this.deliveryStatus,
      pushAttempts: pushAttempts,
      lastError: lastError,
      deliveredAt: deliveredAt,
      createdAt: createdAt,
      isLegacySubVendorSource: isLegacySubVendorSource,
    );
  }
}

/// Auditable delivery & retry record from `app_notification_delivery_logs`.
class AppNotificationDeliveryLog {
  final String id;
  final String notificationId;
  final String? tokenId;
  final String channel;
  final int attemptNumber;
  final String status;
  final String? providerMessageId;
  final String? errorCode;
  final String? errorMessage;
  final DateTime createdAt;

  const AppNotificationDeliveryLog({
    required this.id,
    required this.notificationId,
    this.tokenId,
    required this.channel,
    required this.attemptNumber,
    required this.status,
    this.providerMessageId,
    this.errorCode,
    this.errorMessage,
    required this.createdAt,
  });

  factory AppNotificationDeliveryLog.fromJson(Map<String, dynamic> json) {
    return AppNotificationDeliveryLog(
      id: (json['id'] ?? '').toString(),
      notificationId: (json['notification_id'] ?? '').toString(),
      tokenId: json['token_id']?.toString(),
      channel: (json['channel'] ?? 'fcm_android').toString(),
      attemptNumber: (json['attempt_number'] as num?)?.toInt() ?? 1,
      status: (json['status'] ?? 'pending').toString(),
      providerMessageId: json['provider_message_id']?.toString(),
      errorCode: json['error_code']?.toString(),
      errorMessage: json['error_message']?.toString(),
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

/// Prevents duplicate notification display across legacy `sub_vendor_notifications`,
/// central `app_notifications`, and foreground push messages.
class NotificationDeduplicator {
  static List<AppNotificationItem> mergeAndSort(
    List<AppNotificationItem> primary, [
    List<AppNotificationItem> secondary = const [],
  ]) {
    final Map<String, AppNotificationItem> byKey = {};

    for (final item in [...primary, ...secondary]) {
      final legacyId = item.metadata['legacy_svn_id']?.toString();
      final dedupKey = (item.eventKey != null && item.eventKey!.isNotEmpty)
          ? '${item.eventKey}::${item.recipientUserId ?? item.recipientVendorId ?? ''}'
          : (legacyId != null && legacyId.isNotEmpty)
              ? 'svn_$legacyId::${item.recipientVendorId ?? ''}'
              : 'id_${item.id}';

      final existing = byKey[dedupKey];
      if (existing == null) {
        byKey[dedupKey] = item;
      } else if (existing.isLegacySubVendorSource && !item.isLegacySubVendorSource) {
        // Prefer central `app_notifications` record while preserving read state if either is read
        byKey[dedupKey] = item.copyWith(
          isRead: item.isRead || existing.isRead,
          readAt: item.readAt ?? existing.readAt,
        );
      } else {
        byKey[dedupKey] = existing.copyWith(
          isRead: existing.isRead || item.isRead,
          readAt: existing.readAt ?? item.readAt,
        );
      }
    }

    final result = byKey.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }
}
