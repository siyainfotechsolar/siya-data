import '../utils/consumer_no_utils.dart';
import '../utils/site_gps_helper.dart';

/// Standard Solar Inverter Manufacturers used across SIYA ONE PM Surya Ghar sites.
class PmInverterManufacturer {
  static const List<String> defaultList = [
    'Polycab',
    'Servotech',
    'Fujiyama',
    'V-Sole',
    'Cathode',
    'Waaree',
    'Xwatt',
  ];

  /// Merges [customList] with [defaultList] cleanly without case/space duplicates.
  static List<String> mergeOptions(
    Iterable<String> customList, [
    String? currentValue,
  ]) {
    final seen = <String>{};
    final result = <String>[];

    void addUnique(String raw) {
      final clean = raw.trim();
      if (clean.isEmpty) return;
      final key = clean.replaceAll(RegExp(r'[\s\-_]+'), '').toUpperCase();
      if (seen.add(key)) {
        result.add(clean);
      }
    }

    for (final item in defaultList) {
      addUnique(item);
    }
    for (final item in customList) {
      addUnique(item);
    }
    if (currentValue != null) {
      addUnique(currentValue);
    }
    return result;
  }

  /// Ensures DropdownButtonFormField always contains [currentValue] safely.
  static List<String> dropdownOptions([
    String? currentValue,
    Iterable<String> extraOptions = const [],
  ]) {
    return mergeOptions(extraOptions, currentValue);
  }
}

/// Persisted inverter serial & photo record mapped to `public.pm_inverter_records`.
class PmInverterRecord {
  final String id;
  final String customerId;
  final String consumerNo;
  final String customerName;
  final String villageName;
  final String systemCapacity;
  final String manufacturerName;
  final String serialNumber;
  final String normalizedSerialNo;
  final String photoStoragePath;
  final String photoFileName;
  final String? photoFileUrl;
  final String? remarks;
  final bool isActive;
  final bool pmPortalUploaded;
  final DateTime? pmPortalUploadedAt;
  final String? pmPortalUploadedBy;
  final String? pmPortalUploadedByName;
  final String? uploadedBy;
  final String? uploadedByName;
  final DateTime? createdAt;
  final String? updatedBy;
  final String? updatedByName;
  final DateTime? updatedAt;

  const PmInverterRecord({
    required this.id,
    required this.customerId,
    required this.consumerNo,
    required this.customerName,
    this.villageName = '',
    this.systemCapacity = '',
    required this.manufacturerName,
    required this.serialNumber,
    required this.normalizedSerialNo,
    required this.photoStoragePath,
    required this.photoFileName,
    this.photoFileUrl,
    this.remarks,
    this.isActive = true,
    this.pmPortalUploaded = false,
    this.pmPortalUploadedAt,
    this.pmPortalUploadedBy,
    this.pmPortalUploadedByName,
    this.uploadedBy,
    this.uploadedByName,
    this.createdAt,
    this.updatedBy,
    this.updatedByName,
    this.updatedAt,
  });

  String get photoReference {
    final url = photoFileUrl?.trim() ?? '';
    if (url.isNotEmpty) return url;
    if (photoStoragePath.trim().isNotEmpty) return photoStoragePath.trim();
    return photoFileName.trim();
  }

  factory PmInverterRecord.fromJson(Map<String, dynamic> json) {
    final rawSerial = json['serial_number']?.toString() ?? '';
    final rawNorm = json['normalized_serial_no']?.toString() ?? '';
    return PmInverterRecord(
      id: json['id']?.toString() ?? '',
      customerId: json['customer_id']?.toString() ?? '',
      consumerNo: ConsumerNoNormalizer.normalize(json['consumer_no']?.toString()),
      customerName: json['customer_name']?.toString() ?? '',
      villageName: json['village_name']?.toString() ?? '',
      systemCapacity: json['system_capacity']?.toString() ?? '',
      manufacturerName: json['manufacturer_name']?.toString() ?? '',
      serialNumber: rawSerial,
      normalizedSerialNo: rawNorm.isNotEmpty
          ? rawNorm
          : rawSerial.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase(),
      photoStoragePath: json['photo_storage_path']?.toString() ?? '',
      photoFileName: json['photo_file_name']?.toString() ?? '',
      photoFileUrl: json['photo_file_url']?.toString(),
      remarks: json['remarks']?.toString(),
      isActive: json['is_active'] as bool? ?? true,
      pmPortalUploaded: json['pm_portal_uploaded'] as bool? ?? false,
      pmPortalUploadedAt: json['pm_portal_uploaded_at'] != null
          ? DateTime.tryParse(json['pm_portal_uploaded_at'].toString())
          : null,
      pmPortalUploadedBy: json['pm_portal_uploaded_by']?.toString(),
      pmPortalUploadedByName: json['pm_portal_uploaded_by_name']?.toString(),
      uploadedBy: json['uploaded_by']?.toString(),
      uploadedByName: json['uploaded_by_name']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedBy: json['updated_by']?.toString(),
      updatedByName: json['updated_by_name']?.toString(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'customer_id': customerId,
      'consumer_no': consumerNo,
      'customer_name': customerName,
      'village_name': villageName,
      'system_capacity': systemCapacity,
      'manufacturer_name': manufacturerName,
      'serial_number': serialNumber,
      'normalized_serial_no': normalizedSerialNo,
      'photo_storage_path': photoStoragePath,
      'photo_file_name': photoFileName,
      'photo_file_url': photoFileUrl,
      'remarks': remarks,
      'is_active': isActive,
      'pm_portal_uploaded': pmPortalUploaded,
      'pm_portal_uploaded_at': pmPortalUploadedAt?.toUtc().toIso8601String(),
      'pm_portal_uploaded_by': pmPortalUploadedBy,
      'pm_portal_uploaded_by_name': pmPortalUploadedByName,
      'uploaded_by': uploadedBy,
      'uploaded_by_name': uploadedByName,
      'created_at': createdAt?.toUtc().toIso8601String(),
      'updated_by': updatedBy,
      'updated_by_name': updatedByName,
      'updated_at': updatedAt?.toUtc().toIso8601String(),
    };
  }

  PmInverterRecord copyWith({
    bool? pmPortalUploaded,
    DateTime? pmPortalUploadedAt,
    bool clearPmPortalUploadedAt = false,
    String? pmPortalUploadedBy,
    String? pmPortalUploadedByName,
  }) {
    return PmInverterRecord(
      id: id,
      customerId: customerId,
      consumerNo: consumerNo,
      customerName: customerName,
      villageName: villageName,
      systemCapacity: systemCapacity,
      manufacturerName: manufacturerName,
      serialNumber: serialNumber,
      normalizedSerialNo: normalizedSerialNo,
      photoStoragePath: photoStoragePath,
      photoFileName: photoFileName,
      photoFileUrl: photoFileUrl,
      remarks: remarks,
      isActive: isActive,
      pmPortalUploaded: pmPortalUploaded ?? this.pmPortalUploaded,
      pmPortalUploadedAt: clearPmPortalUploadedAt
          ? null
          : (pmPortalUploadedAt ?? this.pmPortalUploadedAt),
      pmPortalUploadedBy: clearPmPortalUploadedAt
          ? null
          : (pmPortalUploadedBy ?? this.pmPortalUploadedBy),
      pmPortalUploadedByName: clearPmPortalUploadedAt
          ? null
          : (pmPortalUploadedByName ?? this.pmPortalUploadedByName),
      uploadedBy: uploadedBy,
      uploadedByName: uploadedByName,
      createdAt: createdAt,
      updatedBy: updatedBy,
      updatedByName: updatedByName,
      updatedAt: updatedAt,
    );
  }
}

/// Combined view of a Completed PM Surya Ghar installation & its inverter upload state.
class PmCompletedInstallationItem {
  final String customerId;
  final String consumerNo;
  final String customerName;
  final String mobile;
  final String villageName;
  final String branchName;
  final String address;
  final String systemCapacity;
  final String installationStatus;
  final DateTime? installationDate;
  final double? siteLatitude;
  final double? siteLongitude;
  final double? siteGpsAccuracyMeters;
  final String? siteGpsSource;
  final PmInverterRecord? inverterRecord;

  const PmCompletedInstallationItem({
    required this.customerId,
    required this.consumerNo,
    required this.customerName,
    this.mobile = '',
    this.villageName = '',
    this.branchName = '',
    this.address = '',
    this.systemCapacity = '',
    this.installationStatus = 'Installation Completed',
    this.installationDate,
    this.siteLatitude,
    this.siteLongitude,
    this.siteGpsAccuracyMeters,
    this.siteGpsSource,
    this.inverterRecord,
  });

  bool get hasInverterDetails =>
      inverterRecord != null && inverterRecord!.isActive;

  bool get hasSiteGps =>
      siteLatitude != null &&
      siteLongitude != null &&
      !(siteLatitude == 0 && siteLongitude == 0);

  String? get googleMapsViewUrl => hasSiteGps
      ? SiteGpsHelper.buildGoogleMapsViewUrl(siteLatitude!, siteLongitude!)
      : null;

  String? get googleMapsNavigateUrl => hasSiteGps
      ? SiteGpsHelper.buildGoogleMapsNavigateUrl(siteLatitude!, siteLongitude!)
      : null;

  String get normalizedConsumerNo => ConsumerNoNormalizer.normalize(consumerNo);

  String get displayVillage {
    final v = villageName.trim();
    if (v.isNotEmpty) return v;
    final a = address.trim();
    if (a.isNotEmpty) return a;
    return '-';
  }

  PmCompletedInstallationItem copyWith({
    PmInverterRecord? inverterRecord,
    double? siteLatitude,
    double? siteLongitude,
    double? siteGpsAccuracyMeters,
    String? siteGpsSource,
  }) {
    return PmCompletedInstallationItem(
      customerId: customerId,
      consumerNo: consumerNo,
      customerName: customerName,
      mobile: mobile,
      villageName: villageName,
      branchName: branchName,
      address: address,
      systemCapacity: systemCapacity,
      installationStatus: installationStatus,
      installationDate: installationDate,
      siteLatitude: siteLatitude ?? this.siteLatitude,
      siteLongitude: siteLongitude ?? this.siteLongitude,
      siteGpsAccuracyMeters: siteGpsAccuracyMeters ?? this.siteGpsAccuracyMeters,
      siteGpsSource: siteGpsSource ?? this.siteGpsSource,
      inverterRecord: inverterRecord ?? this.inverterRecord,
    );
  }
}

/// KPI & split lists for the Inverter Data Dashboard.
class PmInverterDashboardSummary {
  final int totalCompletedInstallations;
  final int inverterDetailsUpdated;
  final int inverterDetailsPending;
  final List<PmCompletedInstallationItem> updatedList;
  final List<PmCompletedInstallationItem> pendingList;

  const PmInverterDashboardSummary({
    this.totalCompletedInstallations = 0,
    this.inverterDetailsUpdated = 0,
    this.inverterDetailsPending = 0,
    this.updatedList = const [],
    this.pendingList = const [],
  });
}

/// Privacy-scoped result from `check_pm_inverter_serial_duplicate`.
class PmInverterSerialCheckResult {
  final bool exists;
  final bool isAdminView;
  final String? existingCustomerId;
  final String? existingCustomerName;
  final String? existingConsumerNo;
  final String? existingVillage;
  final String? existingManufacturer;
  final String? existingSerialNumber;

  const PmInverterSerialCheckResult({
    this.exists = false,
    this.isAdminView = false,
    this.existingCustomerId,
    this.existingCustomerName,
    this.existingConsumerNo,
    this.existingVillage,
    this.existingManufacturer,
    this.existingSerialNumber,
  });

  factory PmInverterSerialCheckResult.fromRpc(
    dynamic raw, {
    required bool isAdminFallback,
  }) {
    if (raw is! Map) {
      return PmInverterSerialCheckResult(isAdminView: isAdminFallback);
    }
    final m = Map<String, dynamic>.from(raw);
    final exists = m['exists'] == true;
    final isAdmin = m['is_admin'] as bool? ?? isAdminFallback;
    if (!exists) {
      return PmInverterSerialCheckResult(exists: false, isAdminView: isAdmin);
    }
    if (!isAdmin) {
      // Never expose existing customer details to non-admin staff
      return const PmInverterSerialCheckResult(
        exists: true,
        isAdminView: false,
      );
    }
    return PmInverterSerialCheckResult(
      exists: true,
      isAdminView: true,
      existingCustomerId: m['existing_customer_id']?.toString(),
      existingCustomerName: m['existing_customer_name']?.toString(),
      existingConsumerNo: m['existing_consumer_no']?.toString(),
      existingVillage: m['existing_village']?.toString(),
      existingManufacturer: m['existing_manufacturer']?.toString(),
      existingSerialNumber: m['existing_serial_number']?.toString(),
    );
  }

  /// User-facing duplicate error message respecting Admin-only customer detail visibility.
  String buildDuplicateMessage({required bool isAdmin}) {
    if (!exists) return '';
    if (isAdmin &&
        isAdminView &&
        existingCustomerName != null &&
        existingCustomerName!.trim().isNotEmpty) {
      final parts = <String>[
        'Customer: ${existingCustomerName!.trim()}',
        if (existingConsumerNo != null && existingConsumerNo!.trim().isNotEmpty)
          'Consumer No: ${ConsumerNoNormalizer.normalize(existingConsumerNo)}',
        if (existingVillage != null && existingVillage!.trim().isNotEmpty)
          'Village: ${existingVillage!.trim()}',
        if (existingManufacturer != null &&
            existingManufacturer!.trim().isNotEmpty)
          'Manufacturer: ${existingManufacturer!.trim()}',
      ];
      return 'Duplicate Inverter Serial Number! Already registered to ${parts.join(' • ')}.';
    }
    return 'Duplicate Inverter Serial Number: This serial number already exists in SIYA ONE.';
  }
}
