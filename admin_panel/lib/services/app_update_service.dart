import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Uploaded APK storage metadata returned by [AppUpdateService.uploadApkBytes].
class UploadedApkResult {
  final String storagePath;
  final String downloadUrl;
  final String sha256Checksum;
  final int fileSizeBytes;
  final ApkInspectionResult inspection;

  const UploadedApkResult({
    required this.storagePath,
    required this.downloadUrl,
    required this.sha256Checksum,
    required this.fileSizeBytes,
    required this.inspection,
  });
}

/// Admin Web Panel service for managing APK uploads, update configurations,
/// SHA-256 verification, and publishing history.
class AppUpdateService {
  static const String _bucketName = 'app-releases';
  static const String _defaultPlatform = 'android';

  // Local state mirror for unit/widget testing when Supabase is not initialized.
  static AppUpdateConfig? _inMemoryConfig;
  static final List<AppUpdateHistoryEntry> _inMemoryHistory = [];
  static int _memCounter = 1;

  static void resetInMemoryForTesting() {
    _inMemoryConfig = null;
    _inMemoryHistory.clear();
    _memCounter = 1;
  }

  static SupabaseClient? get _clientOrNull {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Fetches the active `app_update_config` row for [platform].
  static Future<AppUpdateConfig?> fetchConfig({
    String platform = _defaultPlatform,
  }) async {
    final client = _clientOrNull;
    if (client != null) {
      try {
        final res = await client
            .from('app_update_config')
            .select()
            .eq('platform', platform)
            .maybeSingle();
        if (res != null) {
          final cfg = AppUpdateConfig.fromJson(Map<String, dynamic>.from(res));
          _inMemoryConfig = cfg;
          return cfg;
        }
      } catch (e) {
        debugPrint('AppUpdateService.fetchConfig fallback: $e');
      }
    }
    return _inMemoryConfig;
  }

  /// Fetches publishing history from `app_update_history` ordered newest first.
  static Future<List<AppUpdateHistoryEntry>> fetchHistory({
    String platform = _defaultPlatform,
  }) async {
    final client = _clientOrNull;
    if (client != null) {
      try {
        final rows = await client
            .from('app_update_history')
            .select()
            .eq('platform', platform)
            .order('published_at', ascending: false)
            .limit(50);
        final list = (rows as List)
            .map((e) =>
                AppUpdateHistoryEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _inMemoryHistory
          ..clear()
          ..addAll(list);
        return list;
      } catch (e) {
        debugPrint('AppUpdateService.fetchHistory fallback: $e');
      }
    }
    return List<AppUpdateHistoryEntry>.from(_inMemoryHistory);
  }

  /// Inspects raw `.apk` bytes and uploads them to the `app-releases`
  /// Supabase Storage bucket under `apks/`, returning the HTTPS URL & SHA-256.
  static Future<UploadedApkResult> uploadApkBytes({
    required Uint8List bytes,
    required String originalFileName,
    String? overrideVersionName,
    int? overrideVersionCode,
  }) async {
    final inspection = ApkInspector.inspectBytes(bytes);
    if (!inspection.isValidApk) {
      throw Exception(
          inspection.errorMessage ?? 'Selected file is not a valid Android APK.');
    }

    final vCode = overrideVersionCode ?? inspection.versionCode ?? 0;
    final rawVName = (overrideVersionName ?? inspection.versionName ?? 'release')
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final cleanOrig = originalFileName
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final storagePath = 'apks/v${vCode}_${rawVName}_${stamp}_$cleanOrig';

    final client = _clientOrNull;
    if (client != null) {
      await client.storage.from(_bucketName).uploadBinary(
            storagePath,
            bytes,
            fileOptions: const FileOptions(
              contentType: 'application/vnd.android.package-archive',
              cacheControl: '3600',
              upsert: true,
            ),
          );
      final url = client.storage.from(_bucketName).getPublicUrl(storagePath);
      return UploadedApkResult(
        storagePath: storagePath,
        downloadUrl: url,
        sha256Checksum: inspection.sha256Checksum,
        fileSizeBytes: inspection.fileSizeBytes,
        inspection: inspection,
      );
    }

    // Fallback URL used only in uninitialized local test environments.
    return UploadedApkResult(
      storagePath: storagePath,
      downloadUrl: 'https://example.supabase.co/storage/v1/object/public/$_bucketName/$storagePath',
      sha256Checksum: inspection.sha256Checksum,
      fileSizeBytes: inspection.fileSizeBytes,
      inspection: inspection,
    );
  }

  /// Validates and publishes an update policy (`app_update_config` + `app_update_history`).
  static Future<AppUpdateConfig> publishUpdate({
    String platform = _defaultPlatform,
    String packageName = 'com.siyainfotech.mobile_app',
    required String latestVersionName,
    required int latestVersionCode,
    required int minimumSupportedVersionCode,
    required bool updateEnabled,
    required AppUpdateType updateType,
    required String updateTitle,
    required String updateMessage,
    required String releaseNotes,
    String? apkStoragePath,
    required String apkDownloadUrl,
    required String apkSha256Checksum,
    required int apkFileSize,
    String? signingCertSha256,
  }) async {
    final cleanUrl = apkDownloadUrl.trim();
    final cleanSha = apkSha256Checksum.trim().toLowerCase();
    if (!cleanUrl.toLowerCase().startsWith('https://')) {
      throw Exception('Download URL must start with https://');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(cleanSha)) {
      throw Exception('APK SHA-256 checksum must be 64 hexadecimal characters.');
    }
    if (latestVersionCode <= 0 || minimumSupportedVersionCode <= 0) {
      throw Exception('Version codes must be positive integers.');
    }
    if (minimumSupportedVersionCode > latestVersionCode) {
      throw Exception(
          'Minimum Supported Version Code ($minimumSupportedVersionCode) cannot exceed Latest Version Code ($latestVersionCode).');
    }

    final client = _clientOrNull;
    if (client != null) {
      try {
        final res = await client.rpc(
          'publish_app_update',
          params: {
            'p_platform': platform,
            'p_package_name': packageName.trim(),
            'p_latest_version_name': latestVersionName.trim(),
            'p_latest_version_code': latestVersionCode,
            'p_minimum_supported_version_code': minimumSupportedVersionCode,
            'p_update_enabled': updateEnabled,
            'p_update_type': updateType.wireValue,
            'p_update_title': updateTitle.trim(),
            'p_update_message': updateMessage.trim(),
            'p_release_notes': releaseNotes.trim(),
            'p_apk_storage_path': apkStoragePath,
            'p_apk_download_url': cleanUrl,
            'p_apk_sha256_checksum': cleanSha,
            'p_apk_file_size': apkFileSize,
            'p_signing_cert_sha256': signingCertSha256,
          },
        );
        if (res != null) {
          final cfg = AppUpdateConfig.fromJson(Map<String, dynamic>.from(res as Map));
          _inMemoryConfig = cfg;
          return cfg;
        }
      } catch (e) {
        if (!e.toString().contains('_isInitialized')) {
          rethrow;
        }
      }
    }

    final hadExisting = _inMemoryConfig != null;
    final now = DateTime.now();
    final id = _inMemoryConfig?.id.isNotEmpty == true
        ? _inMemoryConfig!.id
        : 'cfg-local-${_memCounter++}';
    final cfg = AppUpdateConfig(
      id: id,
      platform: platform,
      packageName: packageName.trim(),
      latestVersionName: latestVersionName.trim(),
      latestVersionCode: latestVersionCode,
      minimumSupportedVersionCode: minimumSupportedVersionCode,
      updateEnabled: updateEnabled,
      updateType: updateType,
      updateTitle: updateTitle.trim(),
      updateMessage: updateMessage.trim(),
      releaseNotes: releaseNotes.trim(),
      apkStoragePath: apkStoragePath,
      apkDownloadUrl: cleanUrl,
      apkSha256Checksum: cleanSha,
      apkFileSize: apkFileSize,
      signingCertSha256: signingCertSha256,
      updatedAt: now,
      updatedByName: 'Admin',
    );
    _inMemoryConfig = cfg;
    _inMemoryHistory.insert(
      0,
      AppUpdateHistoryEntry(
        id: 'hist-local-${_memCounter++}',
        configId: cfg.id,
        platform: cfg.platform,
        packageName: cfg.packageName,
        versionName: cfg.latestVersionName,
        versionCode: cfg.latestVersionCode,
        minimumSupportedVersionCode: cfg.minimumSupportedVersionCode,
        updateEnabled: cfg.updateEnabled,
        updateType: cfg.updateType,
        updateTitle: cfg.updateTitle,
        updateMessage: cfg.updateMessage,
        releaseNotes: cfg.releaseNotes,
        apkStoragePath: cfg.apkStoragePath,
        apkDownloadUrl: cfg.apkDownloadUrl,
        apkSha256Checksum: cfg.apkSha256Checksum,
        apkFileSize: cfg.apkFileSize,
        action: hadExisting ? 'updated' : 'published',
        publishedAt: now,
        publishedByName: 'Admin',
      ),
    );
    return cfg;
  }

  /// Toggles `update_enabled` on the active config without losing version info.
  static Future<AppUpdateConfig> toggleUpdateEnabled(
    bool enabled, {
    String platform = _defaultPlatform,
  }) async {
    final client = _clientOrNull;
    if (client != null) {
      try {
        final res = await client.rpc(
          'toggle_app_update_enabled',
          params: {
            'p_platform': platform,
            'p_enabled': enabled,
          },
        );
        if (res != null) {
          final cfg = AppUpdateConfig.fromJson(Map<String, dynamic>.from(res as Map));
          _inMemoryConfig = cfg;
          return cfg;
        }
      } catch (e) {
        if (!e.toString().contains('_isInitialized')) {
          rethrow;
        }
      }
    }

    final existing = _inMemoryConfig;
    if (existing == null) {
      throw Exception('No update configuration published yet.');
    }
    final now = DateTime.now();
    final updated = existing.copyWith(updateEnabled: enabled, updatedAt: now);
    _inMemoryConfig = updated;
    _inMemoryHistory.insert(
      0,
      AppUpdateHistoryEntry(
        id: 'hist-local-${_memCounter++}',
        configId: updated.id,
        platform: updated.platform,
        packageName: updated.packageName,
        versionName: updated.latestVersionName,
        versionCode: updated.latestVersionCode,
        minimumSupportedVersionCode: updated.minimumSupportedVersionCode,
        updateEnabled: enabled,
        updateType: updated.updateType,
        updateTitle: updated.updateTitle,
        updateMessage: updated.updateMessage,
        releaseNotes: updated.releaseNotes,
        apkStoragePath: updated.apkStoragePath,
        apkDownloadUrl: updated.apkDownloadUrl,
        apkSha256Checksum: updated.apkSha256Checksum,
        apkFileSize: updated.apkFileSize,
        action: enabled ? 'enabled' : 'disabled',
        publishedAt: now,
        publishedByName: 'Admin',
      ),
    );
    return updated;
  }
}
