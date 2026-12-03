import 'dart:convert';

/// Configurable GST slab managed by Admin for Sub-Vendor Material Outward transactions.
class SubVendorGstSlab {
  final String id;
  final double rate;
  final String label;
  final String taxCategory; // 'TAXABLE', 'EXEMPT', 'NIL_RATED'
  final bool isDefault;
  final bool isActive;
  final int displayOrder;

  const SubVendorGstSlab({
    required this.id,
    required this.rate,
    required this.label,
    this.taxCategory = 'TAXABLE',
    this.isDefault = false,
    this.isActive = true,
    this.displayOrder = 0,
  });

  factory SubVendorGstSlab.fromJson(Map<String, dynamic> json) {
    return SubVendorGstSlab(
      id: json['id']?.toString() ?? '',
      rate: (json['rate'] as num?)?.toDouble() ?? 0.0,
      label: json['label']?.toString() ?? '0% GST',
      taxCategory: json['tax_category']?.toString() ?? 'TAXABLE',
      isDefault: json['is_default'] as bool? ?? false,
      isActive: json['is_active'] as bool? ?? true,
      displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'rate': rate,
        'label': label,
        'tax_category': taxCategory,
        'is_default': isDefault,
        'is_active': isActive,
        'display_order': displayOrder,
      };
}

/// In-app Notification entry sent to a Sub-Vendor.
class SubVendorNotification {
  final String id;
  final String vendorId;
  final String category; // NEW_SITE, SITE_UPDATED, MATERIAL_OUTWARD, PAYMENT_RECORDED, TRANSACTION_UPDATED, TRANSACTION_CANCELLED, STATEMENT_AVAILABLE, ADMIN_NOTICE, QUERY_RESPONSE
  final String title;
  final String message;
  final String? referenceType;
  final String? referenceId;
  final bool isRead;
  final DateTime? readAt;
  final String? createdBy;
  final DateTime createdAt;

  const SubVendorNotification({
    required this.id,
    required this.vendorId,
    required this.category,
    required this.title,
    required this.message,
    this.referenceType,
    this.referenceId,
    this.isRead = false,
    this.readAt,
    this.createdBy,
    required this.createdAt,
  });

  factory SubVendorNotification.fromJson(Map<String, dynamic> json) {
    return SubVendorNotification(
      id: json['id']?.toString() ?? '',
      vendorId: json['vendor_id']?.toString() ?? '',
      category: json['category']?.toString() ?? 'ADMIN_NOTICE',
      title: json['title']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      referenceType: json['reference_type']?.toString(),
      referenceId: json['reference_id']?.toString(),
      isRead: json['is_read'] as bool? ?? false,
      readAt: json['read_at'] != null ? DateTime.tryParse(json['read_at'].toString()) : null,
      createdBy: json['created_by']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  SubVendorNotification copyWith({bool? isRead, DateTime? readAt}) {
    return SubVendorNotification(
      id: id,
      vendorId: vendorId,
      category: category,
      title: title,
      message: message,
      referenceType: referenceType,
      referenceId: referenceId,
      isRead: isRead ?? this.isRead,
      readAt: readAt ?? this.readAt,
      createdBy: createdBy,
      createdAt: createdAt,
    );
  }
}

/// Dispute / Query message thread item.
class SubVendorQueryMessage {
  final String id;
  final String queryId;
  final String vendorId;
  final String senderRole; // 'admin' | 'sub_vendor'
  final String? senderId;
  final String senderName;
  final String message;
  final DateTime createdAt;

  const SubVendorQueryMessage({
    required this.id,
    required this.queryId,
    required this.vendorId,
    required this.senderRole,
    this.senderId,
    required this.senderName,
    required this.message,
    required this.createdAt,
  });

  factory SubVendorQueryMessage.fromJson(Map<String, dynamic> json) {
    return SubVendorQueryMessage(
      id: json['id']?.toString() ?? '',
      queryId: json['query_id']?.toString() ?? '',
      vendorId: json['vendor_id']?.toString() ?? '',
      senderRole: json['sender_role']?.toString() ?? 'sub_vendor',
      senderId: json['sender_id']?.toString(),
      senderName: json['sender_name']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

/// Dispute / Query header raised by a Sub-Vendor and responded to by Admin.
class SubVendorQuery {
  final String id;
  final String queryNumber;
  final String vendorId;
  final String vendorName;
  final String category; // SITE, MATERIAL, GST, PAYMENT, LEDGER, OTHER
  final String? referenceId;
  final String? referenceNumber;
  final String subject;
  final String description;
  final String status; // 'Open', 'In Review', 'Resolved'
  final String? adminResponse;
  final String? respondedBy;
  final DateTime? respondedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<SubVendorQueryMessage> messages;

  const SubVendorQuery({
    required this.id,
    required this.queryNumber,
    required this.vendorId,
    required this.vendorName,
    required this.category,
    this.referenceId,
    this.referenceNumber,
    required this.subject,
    required this.description,
    this.status = 'Open',
    this.adminResponse,
    this.respondedBy,
    this.respondedAt,
    required this.createdAt,
    required this.updatedAt,
    this.messages = const [],
  });

  factory SubVendorQuery.fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['sub_vendor_query_messages'] ?? json['messages'];
    final List<SubVendorQueryMessage> parsedMsgs = rawMsgs is List
        ? rawMsgs.map((e) => SubVendorQueryMessage.fromJson(Map<String, dynamic>.from(e as Map))).toList()
        : [];
    return SubVendorQuery(
      id: json['id']?.toString() ?? '',
      queryNumber: json['query_number']?.toString() ?? '',
      vendorId: json['vendor_id']?.toString() ?? '',
      vendorName: json['vendor_name']?.toString() ?? '',
      category: json['category']?.toString() ?? 'OTHER',
      referenceId: json['reference_id']?.toString(),
      referenceNumber: json['reference_number']?.toString(),
      subject: json['subject']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      status: json['status']?.toString() ?? 'Open',
      adminResponse: json['admin_response']?.toString(),
      respondedBy: json['responded_by']?.toString(),
      respondedAt: json['responded_at'] != null ? DateTime.tryParse(json['responded_at'].toString()) : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      messages: parsedMsgs,
    );
  }
}

/// Permanent Transaction Audit entry recording CREATE / UPDATE / CANCEL snapshots.
class SubVendorTransactionAudit {
  final String id;
  final String vendorId;
  final String entityType; // MATERIAL_OUTWARD, LEDGER_ENTRY, SITE_ASSIGNMENT, GST_SLAB
  final String entityId;
  final String? referenceNumber;
  final String action; // CREATE, UPDATE, CANCEL, LINK_SITE
  final String? reason;
  final Map<String, dynamic>? previousValues;
  final Map<String, dynamic> newValues;
  final String? performedBy;
  final String? performedByName;
  final DateTime createdAt;

  const SubVendorTransactionAudit({
    required this.id,
    required this.vendorId,
    required this.entityType,
    required this.entityId,
    this.referenceNumber,
    required this.action,
    this.reason,
    this.previousValues,
    this.newValues = const {},
    this.performedBy,
    this.performedByName,
    required this.createdAt,
  });

  static Map<String, dynamic>? _parseMap(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  factory SubVendorTransactionAudit.fromJson(Map<String, dynamic> json) {
    return SubVendorTransactionAudit(
      id: json['id']?.toString() ?? '',
      vendorId: json['vendor_id']?.toString() ?? '',
      entityType: json['entity_type']?.toString() ?? '',
      entityId: json['entity_id']?.toString() ?? '',
      referenceNumber: json['reference_number']?.toString(),
      action: json['action']?.toString() ?? 'CREATE',
      reason: json['reason']?.toString(),
      previousValues: _parseMap(json['previous_values']),
      newValues: _parseMap(json['new_values']) ?? const {},
      performedBy: json['performed_by']?.toString(),
      performedByName: json['performed_by_name']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
