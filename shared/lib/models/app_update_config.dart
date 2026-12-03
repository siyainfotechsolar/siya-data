/// Update enforcement level configured by Admin.
enum AppUpdateType {
  mandatory,
  optional;

  static AppUpdateType fromString(String? value) {
    return (value ?? '').trim().toLowerCase() == 'mandatory'
        ? AppUpdateType.mandatory
        : AppUpdateType.optional;
  }

  String get wireValue => name;
}

/// Evaluation outcome for an installed Android `versionCode` against
/// Admin-published [AppUpdateConfig].
enum AppUpdateDecision {
  upToDate,
  optionalUpdate,
  mandatoryUpdate,
}

/// Single authoritative configuration row (`public.app_update_config`).
class AppUpdateConfig {
  final String id;
  final String platform;
  final String packageName;
  final String latestVersionName;
  final int latestVersionCode;
  final int minimumSupportedVersionCode;
  final bool updateEnabled;
  final AppUpdateType updateType;
  final String updateTitle;
  final String updateMessage;
  final String releaseNotes;
  final String? apkStoragePath;
  final String apkDownloadUrl;
  final String apkSha256Checksum;
  final int apkFileSize;
  final String? signingCertSha256;
  final DateTime? updatedAt;
  final String? updatedBy;
  final String? updatedByName;

  const AppUpdateConfig({
    this.id = '',
    this.platform = 'android',
    this.packageName = 'com.siyainfotech.mobile_app',
    required this.latestVersionName,
    required this.latestVersionCode,
    required this.minimumSupportedVersionCode,
    this.updateEnabled = true,
    this.updateType = AppUpdateType.optional,
    this.updateTitle = 'New SIYA ONE Update Available',
    this.updateMessage = '',
    this.releaseNotes = '',
    this.apkStoragePath,
    required this.apkDownloadUrl,
    required this.apkSha256Checksum,
    this.apkFileSize = 0,
    this.signingCertSha256,
    this.updatedAt,
    this.updatedBy,
    this.updatedByName,
  });

  /// Strictly compares [installedVersionCode] (Android `versionCode`, NEVER `versionName`)
  /// with the backend policy:
  /// - If [updateEnabled] is false: follows Admin's disabled policy (`upToDate`).
  /// - If [installedVersionCode] >= [latestVersionCode]: `upToDate`.
  /// - If [installedVersionCode] < [minimumSupportedVersionCode]: ALWAYS `mandatoryUpdate`.
  /// - If [installedVersionCode] >= [minimumSupportedVersionCode] and < [latestVersionCode]:
  ///   returns `mandatoryUpdate` if [updateType] == `mandatory`, otherwise `optionalUpdate`.
  AppUpdateDecision evaluateVersion(int installedVersionCode) {
    if (!updateEnabled) {
      return AppUpdateDecision.upToDate;
    }
    if (installedVersionCode >= latestVersionCode) {
      return AppUpdateDecision.upToDate;
    }
    if (installedVersionCode < minimumSupportedVersionCode) {
      return AppUpdateDecision.mandatoryUpdate;
    }
    return updateType == AppUpdateType.mandatory
        ? AppUpdateDecision.mandatoryUpdate
        : AppUpdateDecision.optionalUpdate;
  }

  bool get hasValidHttpsUrl =>
      apkDownloadUrl.trim().toLowerCase().startsWith('https://');

  bool get hasValidSha256 =>
      RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(apkSha256Checksum.trim());

  String get formattedFileSize {
    if (apkFileSize <= 0) return '0 B';
    if (apkFileSize < 1024) return '$apkFileSize B';
    if (apkFileSize < 1024 * 1024) {
      return '${(apkFileSize / 1024).toStringAsFixed(1)} KB';
    }
    return '${(apkFileSize / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  factory AppUpdateConfig.fromJson(Map<String, dynamic> json) {
    return AppUpdateConfig(
      id: (json['id'] ?? '').toString(),
      platform: (json['platform'] ?? 'android').toString(),
      packageName: (json['package_name'] ?? 'com.siyainfotech.mobile_app').toString(),
      latestVersionName: (json['latest_version_name'] ?? '').toString(),
      latestVersionCode: _toInt(json['latest_version_code'], fallback: 1),
      minimumSupportedVersionCode:
          _toInt(json['minimum_supported_version_code'], fallback: 1),
      updateEnabled: json['update_enabled'] == true,
      updateType: AppUpdateType.fromString(json['update_type']?.toString()),
      updateTitle:
          (json['update_title'] ?? 'New SIYA ONE Update Available').toString(),
      updateMessage: (json['update_message'] ?? '').toString(),
      releaseNotes: (json['release_notes'] ?? '').toString(),
      apkStoragePath: json['apk_storage_path']?.toString(),
      apkDownloadUrl: (json['apk_download_url'] ?? '').toString(),
      apkSha256Checksum: (json['apk_sha256_checksum'] ?? '').toString().toLowerCase(),
      apkFileSize: _toInt(json['apk_file_size']),
      signingCertSha256: json['signing_cert_sha256']?.toString(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      updatedBy: json['updated_by']?.toString(),
      updatedByName: json['updated_by_name']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id.isNotEmpty) 'id': id,
      'platform': platform,
      'package_name': packageName,
      'latest_version_name': latestVersionName,
      'latest_version_code': latestVersionCode,
      'minimum_supported_version_code': minimumSupportedVersionCode,
      'update_enabled': updateEnabled,
      'update_type': updateType.wireValue,
      'update_title': updateTitle,
      'update_message': updateMessage,
      'release_notes': releaseNotes,
      'apk_storage_path': apkStoragePath,
      'apk_download_url': apkDownloadUrl,
      'apk_sha256_checksum': apkSha256Checksum.toLowerCase(),
      'apk_file_size': apkFileSize,
      'signing_cert_sha256': signingCertSha256,
      if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
      if (updatedBy != null) 'updated_by': updatedBy,
      if (updatedByName != null) 'updated_by_name': updatedByName,
    };
  }

  AppUpdateConfig copyWith({
    String? id,
    String? platform,
    String? packageName,
    String? latestVersionName,
    int? latestVersionCode,
    int? minimumSupportedVersionCode,
    bool? updateEnabled,
    AppUpdateType? updateType,
    String? updateTitle,
    String? updateMessage,
    String? releaseNotes,
    String? apkStoragePath,
    String? apkDownloadUrl,
    String? apkSha256Checksum,
    int? apkFileSize,
    String? signingCertSha256,
    DateTime? updatedAt,
    String? updatedBy,
    String? updatedByName,
  }) {
    return AppUpdateConfig(
      id: id ?? this.id,
      platform: platform ?? this.platform,
      packageName: packageName ?? this.packageName,
      latestVersionName: latestVersionName ?? this.latestVersionName,
      latestVersionCode: latestVersionCode ?? this.latestVersionCode,
      minimumSupportedVersionCode:
          minimumSupportedVersionCode ?? this.minimumSupportedVersionCode,
      updateEnabled: updateEnabled ?? this.updateEnabled,
      updateType: updateType ?? this.updateType,
      updateTitle: updateTitle ?? this.updateTitle,
      updateMessage: updateMessage ?? this.updateMessage,
      releaseNotes: releaseNotes ?? this.releaseNotes,
      apkStoragePath: apkStoragePath ?? this.apkStoragePath,
      apkDownloadUrl: apkDownloadUrl ?? this.apkDownloadUrl,
      apkSha256Checksum: apkSha256Checksum ?? this.apkSha256Checksum,
      apkFileSize: apkFileSize ?? this.apkFileSize,
      signingCertSha256: signingCertSha256 ?? this.signingCertSha256,
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }
}

/// Immutable publishing/change log row (`public.app_update_history`).
class AppUpdateHistoryEntry {
  final String id;
  final String? configId;
  final String platform;
  final String packageName;
  final String versionName;
  final int versionCode;
  final int minimumSupportedVersionCode;
  final bool updateEnabled;
  final AppUpdateType updateType;
  final String updateTitle;
  final String updateMessage;
  final String releaseNotes;
  final String? apkStoragePath;
  final String apkDownloadUrl;
  final String apkSha256Checksum;
  final int apkFileSize;
  final String action;
  final DateTime publishedAt;
  final String? publishedBy;
  final String? publishedByName;

  const AppUpdateHistoryEntry({
    required this.id,
    this.configId,
    this.platform = 'android',
    this.packageName = 'com.siyainfotech.mobile_app',
    required this.versionName,
    required this.versionCode,
    required this.minimumSupportedVersionCode,
    required this.updateEnabled,
    required this.updateType,
    this.updateTitle = '',
    this.updateMessage = '',
    this.releaseNotes = '',
    this.apkStoragePath,
    required this.apkDownloadUrl,
    required this.apkSha256Checksum,
    this.apkFileSize = 0,
    this.action = 'published',
    required this.publishedAt,
    this.publishedBy,
    this.publishedByName,
  });

  factory AppUpdateHistoryEntry.fromJson(Map<String, dynamic> json) {
    return AppUpdateHistoryEntry(
      id: (json['id'] ?? '').toString(),
      configId: json['config_id']?.toString(),
      platform: (json['platform'] ?? 'android').toString(),
      packageName: (json['package_name'] ?? 'com.siyainfotech.mobile_app').toString(),
      versionName: (json['version_name'] ?? '').toString(),
      versionCode: _toInt(json['version_code'], fallback: 1),
      minimumSupportedVersionCode:
          _toInt(json['minimum_supported_version_code'], fallback: 1),
      updateEnabled: json['update_enabled'] == true,
      updateType: AppUpdateType.fromString(json['update_type']?.toString()),
      updateTitle: (json['update_title'] ?? '').toString(),
      updateMessage: (json['update_message'] ?? '').toString(),
      releaseNotes: (json['release_notes'] ?? '').toString(),
      apkStoragePath: json['apk_storage_path']?.toString(),
      apkDownloadUrl: (json['apk_download_url'] ?? '').toString(),
      apkSha256Checksum: (json['apk_sha256_checksum'] ?? '').toString(),
      apkFileSize: _toInt(json['apk_file_size']),
      action: (json['action'] ?? 'published').toString(),
      publishedAt: DateTime.tryParse((json['published_at'] ?? '').toString()) ??
          DateTime.now(),
      publishedBy: json['published_by']?.toString(),
      publishedByName: json['published_by_name']?.toString(),
    );
  }
}

int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}
