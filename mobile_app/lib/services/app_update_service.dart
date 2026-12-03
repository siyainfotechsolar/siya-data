import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:siya_shared/siya_shared.dart';
import 'supabase_service.dart';

class InstalledAppInfo {
  final String packageName;
  final int versionCode;
  final String versionName;
  final List<String> signingCertsSha256;

  const InstalledAppInfo({
    required this.packageName,
    required this.versionCode,
    required this.versionName,
    this.signingCertsSha256 = const [],
  });
}

class ApkVerificationResult {
  final bool valid;
  final String? errorCode;
  final String? errorMessage;

  const ApkVerificationResult({
    required this.valid,
    this.errorCode,
    this.errorMessage,
  });
}

/// Platform abstraction for native Android PackageManager / FileProvider /
/// signing verification & storage APIs (injectable for automated testing).
abstract class AppUpdatePlatformBridge {
  Future<InstalledAppInfo> getInstalledAppInfo();
  Future<String> getUpdatesDirectoryPath();
  Future<int> getAvailableStorageBytes();
  Future<ApkVerificationResult> verifyApkFile({
    required String filePath,
    required String expectedSha256,
    required String expectedPackageName,
    required int expectedVersionCode,
    String? expectedSigningCertSha256,
  });
  Future<bool> canRequestPackageInstalls();
  Future<void> openInstallPermissionSettings();
  Future<bool> installApk(String filePath);
}

class MethodChannelAppUpdateBridge implements AppUpdatePlatformBridge {
  static const MethodChannel _channel =
      MethodChannel('com.siyainfotech.mobile_app/app_updater');

  const MethodChannelAppUpdateBridge();

  @override
  Future<InstalledAppInfo> getInstalledAppInfo() async {
    if (!Platform.isAndroid) {
      return const InstalledAppInfo(
        packageName: 'com.siyainfotech.mobile_app',
        versionCode: 43,
        versionName: '1.0.42',
      );
    }
    final map = await _channel
        .invokeMapMethod<String, dynamic>('getInstalledAppInfo');
    if (map == null) {
      throw Exception('Unable to read installed Android app version info.');
    }
    final certsRaw = map['signingCertsSha256'];
    final certs = certsRaw is List
        ? certsRaw.map((e) => e.toString()).toList()
        : const <String>[];
    return InstalledAppInfo(
      packageName: (map['packageName'] ?? 'com.siyainfotech.mobile_app').toString(),
      versionCode: (map['versionCode'] as num?)?.toInt() ?? 1,
      versionName: (map['versionName'] ?? '').toString(),
      signingCertsSha256: certs,
    );
  }

  @override
  Future<String> getUpdatesDirectoryPath() async {
    final path =
        await _channel.invokeMethod<String>('getUpdatesDirectoryPath');
    if (path == null || path.isEmpty) {
      throw Exception('Unable to resolve internal app_updates directory.');
    }
    return path;
  }

  @override
  Future<int> getAvailableStorageBytes() async {
    final bytes = await _channel.invokeMethod<int>('getAvailableStorageBytes');
    return bytes ?? 0;
  }

  @override
  Future<ApkVerificationResult> verifyApkFile({
    required String filePath,
    required String expectedSha256,
    required String expectedPackageName,
    required int expectedVersionCode,
    String? expectedSigningCertSha256,
  }) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'verifyApkFile',
      {
        'filePath': filePath,
        'expectedSha256': expectedSha256,
        'expectedPackageName': expectedPackageName,
        'expectedVersionCode': expectedVersionCode,
        'expectedSigningCertSha256': expectedSigningCertSha256 ?? '',
      },
    );
    if (map == null) {
      return const ApkVerificationResult(
        valid: false,
        errorCode: 'corrupted_apk',
        errorMessage: 'Native APK verification returned empty response.',
      );
    }
    return ApkVerificationResult(
      valid: map['valid'] == true,
      errorCode: map['errorCode']?.toString(),
      errorMessage: map['errorMessage']?.toString(),
    );
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    if (!Platform.isAndroid) return false;
    final allowed =
        await _channel.invokeMethod<bool>('canRequestPackageInstalls');
    return allowed == true;
  }

  @override
  Future<void> openInstallPermissionSettings() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('openInstallPermissionSettings');
  }

  @override
  Future<bool> installApk(String filePath) async {
    if (!Platform.isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>(
      'installApk',
      {'filePath': filePath},
    );
    return ok == true;
  }
}

/// Remote config data source abstraction (injectable for automated testing).
abstract class AppUpdateRemoteRepository {
  Future<AppUpdateConfig?> fetchAndroidUpdateConfig();
}

class SupabaseAppUpdateRepository implements AppUpdateRemoteRepository {
  static const String defaultManifestFallbackUrl =
      'https://siyainfotechsolar.github.io/siya-data/version.json';

  final String manifestFallbackUrl;
  final Future<Map<String, dynamic>?> Function()? supabaseFetcher;

  const SupabaseAppUpdateRepository({
    this.manifestFallbackUrl = defaultManifestFallbackUrl,
    this.supabaseFetcher,
  });

  @override
  Future<AppUpdateConfig?> fetchAndroidUpdateConfig() async {
    Object? primaryError;
    try {
      final Map<String, dynamic>? res;
      if (supabaseFetcher != null) {
        res = await supabaseFetcher!();
      } else {
        final client = SupabaseService.client;
        final raw = await client
            .from('app_update_config')
            .select()
            .eq('platform', 'android')
            .maybeSingle()
            .timeout(const Duration(seconds: 12));
        res = raw == null ? null : Map<String, dynamic>.from(raw);
      }
      if (res != null) {
        return AppUpdateConfig.fromJson(res);
      }
    } catch (e) {
      primaryError = e;
    }

    // Fallback to GitHub Pages manifest (`docs/version.json`) when Supabase
    // `app_update_config` is not yet seeded or migration 056 is pending.
    try {
      final fallback = await fetchManifestFallback(manifestFallbackUrl);
      if (fallback != null) return fallback;
    } catch (e) {
      if (primaryError != null) rethrow;
      rethrow;
    }

    if (primaryError != null) throw primaryError;
    return null;
  }

  static Future<AppUpdateConfig?> fetchManifestFallback(String url) async {
    final uri = Uri.parse(url);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final cfg = AppUpdateConfig.fromJson(Map<String, dynamic>.from(decoded));
      return cfg.updateEnabled ? cfg : null;
    } finally {
      client.close(force: true);
    }
  }
}

enum AppUpdateFlowPhase {
  idle,
  checking,
  downloading,
  verifying,
  permissionRequired,
  installing,
  installCancelled,
  error,
}

enum AppUpdateErrorType {
  none,
  internetUnavailable,
  downloadFailed,
  downloadInterrupted,
  insufficientStorage,
  checksumMismatch,
  wrongPackageName,
  wrongSigningCert,
  invalidApk,
  permissionDenied,
  installCancelled,
  installFailed,
}

class AppUpdateState {
  final InstalledAppInfo? installedInfo;
  final AppUpdateConfig? config;
  final AppUpdateDecision decision;
  final AppUpdateFlowPhase phase;
  final AppUpdateErrorType errorType;
  final String? errorMessageEn;
  final String? errorMessageMr;
  final bool checkFailedDueToNetwork;
  final int downloadedBytes;
  final int totalBytes;
  final String? verifiedApkPath;
  final int? dismissedOptionalVersionCode;

  const AppUpdateState({
    this.installedInfo,
    this.config,
    this.decision = AppUpdateDecision.upToDate,
    this.phase = AppUpdateFlowPhase.idle,
    this.errorType = AppUpdateErrorType.none,
    this.errorMessageEn,
    this.errorMessageMr,
    this.checkFailedDueToNetwork = false,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.verifiedApkPath,
    this.dismissedOptionalVersionCode,
  });

  bool get isMandatoryActive => decision == AppUpdateDecision.mandatoryUpdate;

  bool get shouldShowOptionalDialog =>
      decision == AppUpdateDecision.optionalUpdate &&
      config != null &&
      dismissedOptionalVersionCode != config!.latestVersionCode;

  double get progress {
    if (totalBytes <= 0) return 0.0;
    final ratio = downloadedBytes / totalBytes;
    if (ratio < 0) return 0.0;
    if (ratio > 1) return 1.0;
    return ratio;
  }

  int get progressPercent => (progress * 100).round();

  String get downloadedMbText =>
      (downloadedBytes / (1024 * 1024)).toStringAsFixed(1);

  String get totalMbText => totalBytes > 0
      ? (totalBytes / (1024 * 1024)).toStringAsFixed(1)
      : '--';

  bool get isBusy =>
      phase == AppUpdateFlowPhase.downloading ||
      phase == AppUpdateFlowPhase.verifying ||
      phase == AppUpdateFlowPhase.installing;

  AppUpdateState copyWith({
    InstalledAppInfo? installedInfo,
    AppUpdateConfig? config,
    bool clearConfig = false,
    AppUpdateDecision? decision,
    AppUpdateFlowPhase? phase,
    AppUpdateErrorType? errorType,
    String? errorMessageEn,
    String? errorMessageMr,
    bool clearError = false,
    bool? checkFailedDueToNetwork,
    int? downloadedBytes,
    int? totalBytes,
    String? verifiedApkPath,
    bool clearVerifiedApkPath = false,
    int? dismissedOptionalVersionCode,
  }) {
    return AppUpdateState(
      installedInfo: installedInfo ?? this.installedInfo,
      config: clearConfig ? null : (config ?? this.config),
      decision: decision ?? this.decision,
      phase: phase ?? this.phase,
      errorType: clearError ? AppUpdateErrorType.none : (errorType ?? this.errorType),
      errorMessageEn:
          clearError ? null : (errorMessageEn ?? this.errorMessageEn),
      errorMessageMr:
          clearError ? null : (errorMessageMr ?? this.errorMessageMr),
      checkFailedDueToNetwork:
          checkFailedDueToNetwork ?? this.checkFailedDueToNetwork,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      verifiedApkPath: clearVerifiedApkPath
          ? null
          : (verifiedApkPath ?? this.verifiedApkPath),
      dismissedOptionalVersionCode:
          dismissedOptionalVersionCode ?? this.dismissedOptionalVersionCode,
    );
  }
}

/// Manages version checking, HTTPS streaming download (with interruption safety
/// & duplicate-download locking), cryptographic/signing verification, unknown-app
/// install permission flow, and Android PackageInstaller resume handling.
class AppUpdateService extends ChangeNotifier {
  static AppUpdateService? _instance;
  static AppUpdateService get instance => _instance ??= AppUpdateService();

  @visibleForTesting
  static bool allowLoopbackHttpForTesting = false;

  final AppUpdatePlatformBridge _bridge;
  final AppUpdateRemoteRepository _repository;
  final HttpClient Function() _httpClientFactory;

  AppUpdateState _state = const AppUpdateState();
  AppUpdateState get state => _state;

  bool _isChecking = false;
  bool _isDownloadingOrVerifying = false;
  bool _openedInstallerThisSession = false;
  bool _waitingForInstallPermissionSettings = false;
  DateTime? _lastCheckAt;

  AppUpdateService({
    AppUpdatePlatformBridge? bridge,
    AppUpdateRemoteRepository? repository,
    HttpClient Function()? httpClientFactory,
  })  : _bridge = bridge ?? const MethodChannelAppUpdateBridge(),
        _repository = repository ?? const SupabaseAppUpdateRepository(),
        _httpClientFactory = httpClientFactory ?? _defaultHttpClient;

  static HttpClient _defaultHttpClient() {
    final c = HttpClient();
    c.connectionTimeout = const Duration(seconds: 20);
    c.idleTimeout = const Duration(seconds: 25);
    return c;
  }

  @visibleForTesting
  void seedStateForTesting(AppUpdateState state) {
    _state = state;
    notifyListeners();
  }

  /// Checks installed Android `versionCode` against Supabase `app_update_config`.
  /// Never locks users out solely because network/server is unreachable.
  Future<void> checkForUpdates({bool force = false}) async {
    if (!force &&
        _lastCheckAt != null &&
        DateTime.now().difference(_lastCheckAt!).inSeconds < 15 &&
        !_state.isMandatoryActive) {
      return;
    }
    if (_isChecking || _state.isBusy) return;
    _isChecking = true;

    try {
      final installed = await _bridge.getInstalledAppInfo();
      _state = _state.copyWith(installedInfo: installed);

      final cfg = await _repository.fetchAndroidUpdateConfig();
      _lastCheckAt = DateTime.now();

      if (cfg == null) {
        _state = _state.copyWith(
          clearConfig: true,
          decision: AppUpdateDecision.upToDate,
          checkFailedDueToNetwork: false,
          phase: AppUpdateFlowPhase.idle,
          clearError: true,
        );
        notifyListeners();
        return;
      }

      final decision = cfg.evaluateVersion(installed.versionCode);
      if (decision == AppUpdateDecision.upToDate) {
        _openedInstallerThisSession = false;
        _waitingForInstallPermissionSettings = false;
        await _cleanupUpdatesDir();
      }

      _state = _state.copyWith(
        installedInfo: installed,
        config: cfg,
        decision: decision,
        checkFailedDueToNetwork: false,
        phase: decision == AppUpdateDecision.upToDate
            ? AppUpdateFlowPhase.idle
            : _state.phase,
        clearError: decision == AppUpdateDecision.upToDate,
      );
      notifyListeners();
    } catch (e) {
      // Network or server error: do NOT permanently lock users out!
      // Preserve mandatory block only if already positively evaluated as mandatory.
      final isNet = _looksLikeNetworkError(e);
      _state = _state.copyWith(
        checkFailedDueToNetwork: isNet,
        phase: _state.isBusy ? _state.phase : AppUpdateFlowPhase.idle,
      );
      if (_state.isMandatoryActive && !_state.isBusy) {
        _setError(
          AppUpdateErrorType.internetUnavailable,
          'Unable to verify latest version. Check internet connection and retry.',
          'इंटरनेट कनेक्शन तपासा आणि पुन्हा प्रयत्न करा.',
        );
      } else {
        notifyListeners();
      }
    } finally {
      _isChecking = false;
    }
  }

  /// Called from `WidgetsBindingObserver.didChangeAppLifecycleState(resumed)`.
  Future<void> onAppResumed() async {
    // 1. User returned from Settings -> "Install unknown apps"
    if (_waitingForInstallPermissionSettings) {
      _waitingForInstallPermissionSettings = false;
      final allowed = await _bridge.canRequestPackageInstalls();
      final apkPath = _state.verifiedApkPath;
      if (allowed && apkPath != null && File(apkPath).existsSync()) {
        await _launchVerifiedInstaller(apkPath);
        return;
      }
      if (!allowed) {
        _setError(
          AppUpdateErrorType.permissionDenied,
          'Permission to install unknown apps is required to update SIYA ONE.',
          'SIYA ONE अपडेट करण्यासाठी अनोळखी अॅप इन्स्टॉल करण्याची परवानगी आवश्यक आहे.',
        );
        return;
      }
    }

    // 2. User returned after launching official Android Package Installer
    if (_openedInstallerThisSession) {
      _openedInstallerThisSession = false;
      _state = _state.copyWith(phase: AppUpdateFlowPhase.idle);
      await checkForUpdates(force: true);
      if (_state.decision != AppUpdateDecision.upToDate &&
          !_state.isBusy &&
          _state.verifiedApkPath != null) {
        _state = _state.copyWith(
          phase: AppUpdateFlowPhase.installCancelled,
          errorType: AppUpdateErrorType.installCancelled,
          errorMessageEn:
              'Installation was cancelled or incomplete. Tap UPDATE NOW to continue.',
          errorMessageMr:
              'इन्स्टॉलेशन रद्द केले गेले किंवा पूर्ण झाले नाही. पुढे जाण्यासाठी UPDATE NOW वर टॅप करा.',
        );
        notifyListeners();
      }
      return;
    }

    // 3. Periodic resume check
    await checkForUpdates(force: _state.isMandatoryActive);
  }

  void dismissOptionalUpdate() {
    final cfg = _state.config;
    if (cfg == null) return;
    _state = _state.copyWith(
      dismissedOptionalVersionCode: cfg.latestVersionCode,
    );
    notifyListeners();
  }

  Future<void> openInstallSettings() async {
    _waitingForInstallPermissionSettings = true;
    try {
      await _bridge.openInstallPermissionSettings();
    } catch (e) {
      _waitingForInstallPermissionSettings = false;
      _setError(
        AppUpdateErrorType.permissionDenied,
        'Could not open Android install permission settings: $e',
        'Android इन्स्टॉल परवानगी सेटिंग्ज उघडता आल्या नाहीत.',
      );
    }
  }

  /// Starts (or safely resumes/retries) direct in-app HTTPS APK download,
  /// cryptographic verification, permission check, and PackageInstaller launch.
  /// Repeated taps while running are safely ignored to prevent duplicate downloads.
  Future<void> startUpdateDownloadAndInstall() async {
    if (_isDownloadingOrVerifying) return;
    final cfg = _state.config;
    if (cfg == null) {
      await checkForUpdates(force: true);
      return;
    }

    final uri = Uri.tryParse(cfg.apkDownloadUrl.trim());
    final isAllowedLoopback = allowLoopbackHttpForTesting &&
        uri != null &&
        uri.scheme == 'http' &&
        uri.host == '127.0.0.1';
    if (!cfg.hasValidHttpsUrl && !isAllowedLoopback) {
      _setError(
        AppUpdateErrorType.downloadFailed,
        'Invalid update URL. Must be a secure HTTPS address.',
        'अवैध अपडेट लिंक (फक्त HTTPS आवश्यक आहे).',
      );
      return;
    }

    if (!cfg.hasValidSha256) {
      _setError(
        AppUpdateErrorType.checksumMismatch,
        'Update configuration has missing or invalid SHA-256 checksum.',
        'अपडेट फाइलचा SHA-256 चेकसम अवैध आहे.',
      );
      return;
    }

    _isDownloadingOrVerifying = true;
    _state = _state.copyWith(clearError: true);
    notifyListeners();

    try {
      final dirPath = await _bridge.getUpdatesDirectoryPath();
      final finalFile =
          File('$dirPath/siya_update_v${cfg.latestVersionCode}.apk');
      final partFile =
          File('$dirPath/siya_update_v${cfg.latestVersionCode}.apk.part');

      // If an already-downloaded verified APK for this exact version exists,
      // re-verify quickly instead of re-downloading!
      if (finalFile.existsSync() && finalFile.lengthSync() > 0) {
        await _verifyAndLaunch(finalFile, cfg);
        return;
      }

      // Check device storage before downloading (APK size + 25 MB safety margin)
      final expectedBytes =
          cfg.apkFileSize > 0 ? cfg.apkFileSize : 35 * 1024 * 1024;
      final availableBytes = await _bridge.getAvailableStorageBytes();
      if (availableBytes > 0 &&
          availableBytes < expectedBytes + (25 * 1024 * 1024)) {
        _setError(
          AppUpdateErrorType.insufficientStorage,
          'Insufficient phone storage to download the update. Free at least ${((expectedBytes + 25 * 1024 * 1024) / (1024 * 1024)).ceil()} MB and retry.',
          'अपडेट डाउनलोड करण्यासाठी फोनमध्ये पुरेशी स्टोरेज जागा नाही. कृपया जागा रिकामी करून पुन्हा प्रयत्न करा.',
        );
        return;
      }

      await _downloadApkStreaming(cfg, partFile, finalFile);
      await _verifyAndLaunch(finalFile, cfg);
    } on SocketException {
      _setError(
        AppUpdateErrorType.internetUnavailable,
        'No internet connection. Please connect to Wi-Fi or mobile data and retry.',
        'इंटरनेट कनेक्शन उपलब्ध नाही. कृपया नेटवर्क सुरू करून पुन्हा प्रयत्न करा.',
      );
    } on HttpException catch (e) {
      _setError(
        AppUpdateErrorType.downloadInterrupted,
        'Download interrupted (${e.message}). Tap Retry to resume.',
        'डाउनलोड मध्येच खंडित झाले. जिथून थांबले तिथून सुरू करण्यासाठी Retry दाबा.',
      );
    } on TimeoutException {
      _setError(
        AppUpdateErrorType.downloadInterrupted,
        'Download timed out / interrupted. Tap Retry to resume.',
        'डाउनलोड मध्येच खंडित झाले. पुन्हा सुरू करण्यासाठी Retry दाबा.',
      );
    } on _DownloadError catch (e) {
      _setError(e.type, e.messageEn, e.messageMr);
    } catch (e) {
      _setError(
        AppUpdateErrorType.downloadFailed,
        'Failed to download update: $e',
        'अपडेट डाउनलोड करताना अडचण आली. कृपया पुन्हा प्रयत्न करा.',
      );
    } finally {
      _isDownloadingOrVerifying = false;
    }
  }

  Future<void> _downloadApkStreaming(
    AppUpdateConfig cfg,
    File partFile,
    File finalFile,
  ) async {
    await partFile.parent.create(recursive: true);

    int existingBytes = partFile.existsSync() ? partFile.lengthSync() : 0;
    final uri = Uri.parse(cfg.apkDownloadUrl.trim());
    final client = _httpClientFactory();

    try {
      final request = await client.getUrl(uri);
      request.followRedirects = true;
      request.maxRedirects = 5;
      if (existingBytes > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
      }

      final response =
          await request.close().timeout(const Duration(seconds: 30));

      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        // Server rejects stale partial range — wipe .part and start fresh
        if (partFile.existsSync()) await partFile.delete();
        existingBytes = 0;
        final freshReq = await client.getUrl(uri);
        freshReq.followRedirects = true;
        final freshRes =
            await freshReq.close().timeout(const Duration(seconds: 30));
        await _consumeResponseStream(freshRes, 0, cfg, partFile, finalFile);
        return;
      }

      if (response.statusCode == HttpStatus.partialContent &&
          existingBytes > 0) {
        await _consumeResponseStream(
            response, existingBytes, cfg, partFile, finalFile,
            append: true);
        return;
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (partFile.existsSync()) await partFile.delete();
        await _consumeResponseStream(response, 0, cfg, partFile, finalFile,
            append: false);
        return;
      }

      throw _DownloadError(
        AppUpdateErrorType.downloadFailed,
        'Server returned HTTP ${response.statusCode} while downloading APK.',
        'सर्व्हरकडून APK डाउनलोड करताना त्रुटी आली (HTTP ${response.statusCode}).',
      );
    } finally {
      client.close(force: false);
    }
  }

  Future<void> _consumeResponseStream(
    HttpClientResponse response,
    int initialBytes,
    AppUpdateConfig cfg,
    File partFile,
    File finalFile, {
    bool append = false,
  }) async {
    final contentLen = response.contentLength;
    final expectedTotal = contentLen > 0
        ? initialBytes + contentLen
        : (cfg.apkFileSize > 0 ? cfg.apkFileSize : 0);

    int received = initialBytes;
    DateTime lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

    _state = _state.copyWith(
      phase: AppUpdateFlowPhase.downloading,
      downloadedBytes: received,
      totalBytes: expectedTotal,
      clearError: true,
    );
    notifyListeners();

    final sink =
        partFile.openWrite(mode: append ? FileMode.append : FileMode.write);
    try {
      await for (final chunk
          in response.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastEmit).inMilliseconds >= 80 ||
            (expectedTotal > 0 && received >= expectedTotal)) {
          lastEmit = now;
          _state = _state.copyWith(
            phase: AppUpdateFlowPhase.downloading,
            downloadedBytes: received,
            totalBytes: expectedTotal > 0 ? expectedTotal : received,
          );
          notifyListeners();
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (expectedTotal > 0 && received < expectedTotal) {
      throw const _DownloadError(
        AppUpdateErrorType.downloadInterrupted,
        'Download stopped before finishing. Tap Retry to resume from saved progress.',
        'डाउनलोड पूर्ण होण्यापूर्वीच थांबले. जिथून थांबले तिथून सुरू करण्यासाठी Retry दाबा.',
      );
    }

    if (finalFile.existsSync()) {
      await finalFile.delete();
    }
    await partFile.rename(finalFile.path);
  }

  Future<bool> _verifyAndLaunch(File apkFile, AppUpdateConfig cfg) async {
    _state = _state.copyWith(
      phase: AppUpdateFlowPhase.verifying,
      clearError: true,
    );
    notifyListeners();

    final verification = await _bridge.verifyApkFile(
      filePath: apkFile.path,
      expectedSha256: cfg.apkSha256Checksum,
      expectedPackageName: cfg.packageName,
      expectedVersionCode: cfg.latestVersionCode,
      expectedSigningCertSha256: cfg.signingCertSha256,
    );

    if (!verification.valid) {
      if (apkFile.existsSync()) {
        await apkFile.delete();
      }
      _mapAndSetVerificationError(verification);
      return false;
    }

    _state = _state.copyWith(verifiedApkPath: apkFile.path);
    notifyListeners();

    final canInstall = await _bridge.canRequestPackageInstalls();
    if (!canInstall) {
      _state = _state.copyWith(
        phase: AppUpdateFlowPhase.permissionRequired,
        errorType: AppUpdateErrorType.permissionDenied,
        errorMessageEn:
            'Please allow SIYA ONE to install app updates in Android Settings.',
        errorMessageMr:
            'कृपया Android सेटिंग्जमधून SIYA ONE ला अॅप अपडेट इन्स्टॉल करण्याची परवानगी द्या.',
      );
      notifyListeners();
      return true;
    }

    await _launchVerifiedInstaller(apkFile.path);
    return true;
  }

  Future<void> _launchVerifiedInstaller(String apkPath) async {
    _state = _state.copyWith(
      phase: AppUpdateFlowPhase.installing,
      verifiedApkPath: apkPath,
      clearError: true,
    );
    notifyListeners();

    try {
      _openedInstallerThisSession = true;
      final launched = await _bridge.installApk(apkPath);
      if (!launched) {
        _openedInstallerThisSession = false;
        _setError(
          AppUpdateErrorType.installFailed,
          'Could not open Android Package Installer. Please try again.',
          'Android पॅकेज इन्स्टॉलर उघडता आला नाही. कृपया पुन्हा प्रयत्न करा.',
        );
      }
    } on PlatformException catch (e) {
      _openedInstallerThisSession = false;
      if (e.code == 'PERMISSION_DENIED') {
        _state = _state.copyWith(
          phase: AppUpdateFlowPhase.permissionRequired,
          errorType: AppUpdateErrorType.permissionDenied,
          errorMessageEn:
              'Please allow SIYA ONE to install app updates in Android Settings.',
          errorMessageMr:
              'कृपया Android सेटिंग्जमधून SIYA ONE ला अॅप अपडेट इन्स्टॉल करण्याची परवानगी द्या.',
        );
        notifyListeners();
      } else {
        _setError(
          AppUpdateErrorType.installFailed,
          e.message ?? 'Android installer failed to start.',
          'अॅप इन्स्टॉलर सुरू होऊ शकला नाही.',
        );
      }
    } catch (e) {
      _openedInstallerThisSession = false;
      _setError(
        AppUpdateErrorType.installFailed,
        'Installer launch failed: $e',
        'इन्स्टॉलर सुरू करताना त्रुटी आली.',
      );
    }
  }

  void _mapAndSetVerificationError(ApkVerificationResult res) {
    switch (res.errorCode) {
      case 'checksum_mismatch':
        _setError(
          AppUpdateErrorType.checksumMismatch,
          res.errorMessage ?? 'APK security checksum verification failed.',
          'डाउनलोड केलेल्या APK चा SHA-256 चेकसम जुळला नाही (फाइल सुरक्षित नाही).',
        );
        break;
      case 'wrong_package':
        _setError(
          AppUpdateErrorType.wrongPackageName,
          res.errorMessage ?? 'APK application package name does not match SIYA ONE.',
          'APK पॅकेज नाव SIYA ONE शी जुळत नाही.',
        );
        break;
      case 'signing_mismatch':
        _setError(
          AppUpdateErrorType.wrongSigningCert,
          res.errorMessage ?? 'APK signing certificate does not match SIYA ONE.',
          'APK ची डिजिटल स्वाक्षरी (Signing Certificate) जुळत नाही.',
        );
        break;
      case 'older_version':
      case 'unexpected_version':
      case 'corrupted_apk':
      default:
        _setError(
          AppUpdateErrorType.invalidApk,
          res.errorMessage ?? 'Downloaded APK is invalid or corrupted.',
          'डाउनलोड केलेली APK फाइल खराब किंवा अवैध आहे.',
        );
        break;
    }
  }

  void _setError(
    AppUpdateErrorType type,
    String en,
    String mr,
  ) {
    _state = _state.copyWith(
      phase: AppUpdateFlowPhase.error,
      errorType: type,
      errorMessageEn: en,
      errorMessageMr: mr,
    );
    notifyListeners();
  }

  Future<void> _cleanupUpdatesDir() async {
    try {
      final path = await _bridge.getUpdatesDirectoryPath();
      final dir = Directory(path);
      if (!dir.existsSync()) return;
      for (final f in dir.listSync()) {
        if (f is File) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  bool _looksLikeNetworkError(Object e) {
    final s = e.toString().toLowerCase();
    return e is SocketException ||
        e is TimeoutException ||
        s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('timed out') ||
        s.contains('network');
  }
}

class _DownloadError implements Exception {
  final AppUpdateErrorType type;
  final String messageEn;
  final String messageMr;

  const _DownloadError(this.type, this.messageEn, this.messageMr);
}
