import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:mobile_app/services/app_update_service.dart';
import 'package:mobile_app/screens/force_update_screen.dart';
import 'package:mobile_app/widgets/optional_update_dialog.dart';

class _FakeBridge implements AppUpdatePlatformBridge {
  InstalledAppInfo installedInfo;
  final Directory updatesDir;
  int availableBytes;
  bool canInstall;
  ApkVerificationResult Function(String path)? verifier;
  int openSettingsCount = 0;
  final List<String> launchedInstallerPaths = [];

  _FakeBridge({
    required this.installedInfo,
    required this.updatesDir,
    this.availableBytes = 500 * 1024 * 1024,
    this.canInstall = true,
    this.verifier,
  });

  @override
  Future<InstalledAppInfo> getInstalledAppInfo() async => installedInfo;

  @override
  Future<String> getUpdatesDirectoryPath() async => updatesDir.path;

  @override
  Future<int> getAvailableStorageBytes() async => availableBytes;

  @override
  Future<ApkVerificationResult> verifyApkFile({
    required String filePath,
    required String expectedSha256,
    required String expectedPackageName,
    required int expectedVersionCode,
    String? expectedSigningCertSha256,
  }) async {
    if (verifier != null) return verifier!(filePath);
    final actual = sha256.convert(File(filePath).readAsBytesSync()).toString();
    if (actual.toLowerCase() != expectedSha256.toLowerCase()) {
      return const ApkVerificationResult(
        valid: false,
        errorCode: 'checksum_mismatch',
        errorMessage: 'Checksum mismatch',
      );
    }
    return const ApkVerificationResult(valid: true);
  }

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<void> openInstallPermissionSettings() async {
    openSettingsCount++;
  }

  @override
  Future<bool> installApk(String filePath) async {
    launchedInstallerPaths.add(filePath);
    return true;
  }
}

class _FakeRemoteRepo implements AppUpdateRemoteRepository {
  AppUpdateConfig? config;
  Object? errorToThrow;

  _FakeRemoteRepo({this.config, this.errorToThrow});

  @override
  Future<AppUpdateConfig?> fetchAndroidUpdateConfig() async {
    if (errorToThrow != null) throw errorToThrow!;
    return config;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('siya_update_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  AppUpdateConfig makeConfig({
    String url = 'https://example.com/siya.apk',
    String? sha,
    int fileSize = 1024,
    int latestCode = 45,
    int minCode = 44,
    bool enabled = true,
    AppUpdateType type = AppUpdateType.optional,
  }) {
    return AppUpdateConfig(
      id: 'cfg-1',
      platform: 'android',
      packageName: 'com.siyainfotech.mobile_app',
      latestVersionName: '1.0.${latestCode - 1}',
      latestVersionCode: latestCode,
      minimumSupportedVersionCode: minCode,
      updateEnabled: enabled,
      updateType: type,
      updateTitle: 'Update SIYA ONE',
      updateMessage: 'Please install latest build.',
      releaseNotes: '• Bug fixes\n• Faster sync',
      apkDownloadUrl: url,
      apkSha256Checksum:
          sha ?? sha256.convert(utf8.encode('dummy-apk')).toString(),
      apkFileSize: fileSize,
    );
  }

  group('SIYA ONE — Complete Force Update & Direct APK System Tests', () {
    test('1. VersionCode comparison rules handle Mandatory, Optional, UpToDate & Disabled cleanly', () {
      final cfg = makeConfig(
        latestCode: 46,
        minCode: 44,
        type: AppUpdateType.optional,
        enabled: true,
      );

      expect(cfg.evaluateVersion(42), equals(AppUpdateDecision.mandatoryUpdate));
      expect(cfg.evaluateVersion(43), equals(AppUpdateDecision.mandatoryUpdate));
      expect(cfg.evaluateVersion(44), equals(AppUpdateDecision.optionalUpdate));
      expect(cfg.evaluateVersion(45), equals(AppUpdateDecision.optionalUpdate));
      expect(cfg.evaluateVersion(46), equals(AppUpdateDecision.upToDate));
      expect(cfg.evaluateVersion(47), equals(AppUpdateDecision.upToDate));

      final disabled = cfg.copyWith(updateEnabled: false);
      expect(disabled.evaluateVersion(40), equals(AppUpdateDecision.upToDate));

      final strictMandatory = cfg.copyWith(updateType: AppUpdateType.mandatory);
      expect(strictMandatory.evaluateVersion(45),
          equals(AppUpdateDecision.mandatoryUpdate));
    });

    test('2. Network failure sets retryable offline state without permanent lockout', () async {
      final bridge = _FakeBridge(
        installedInfo: const InstalledAppInfo(
          packageName: 'com.siyainfotech.mobile_app',
          versionCode: 43,
          versionName: '1.0.42',
        ),
        updatesDir: tempDir,
      );
      final repo = _FakeRemoteRepo(
        errorToThrow: const SocketException('No internet connection'),
      );
      final service = AppUpdateService(bridge: bridge, repository: repo);

      await service.checkForUpdates(force: true);
      expect(service.state.checkFailedDueToNetwork, isTrue);
      expect(service.state.isMandatoryActive, isFalse);

      // Recover once internet + admin mandatory policy returns
      repo.errorToThrow = null;
      repo.config = makeConfig(latestCode: 45, minCode: 44);
      await service.checkForUpdates(force: true);
      expect(service.state.checkFailedDueToNetwork, isFalse);
      expect(service.state.isMandatoryActive, isTrue);
    });

    test('3. Direct HTTP streaming download tracks progress, handles interruption resume, deduplicates clicks & launches installer', () async {
      final payload = List<int>.generate(256 * 1024, (i) => i % 251);
      final payloadSha = sha256.convert(payload).toString();

      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      int serverHitCount = 0;
      server.listen((Socket clientSock) async {
        serverHitCount++;
        final reqBytes = <int>[];
        await for (final data in clientSock) {
          reqBytes.addAll(data);
          final txt = utf8.decode(reqBytes, allowMalformed: true);
          if (txt.contains('\r\n\r\n')) {
            final rangeMatch = RegExp(r'range:\s*bytes=(\d+)-', caseSensitive: false)
                .firstMatch(txt);
            if (rangeMatch == null) {
              // First attempt: send valid headers with full Content-Length,
              // flush first 50%, then abruptly drop TCP socket.
              final header = 'HTTP/1.1 200 OK\r\n'
                  'Content-Length: ${payload.length}\r\n'
                  'Connection: close\r\n\r\n';
              clientSock.add(utf8.encode(header));
              clientSock.add(payload.sublist(0, payload.length ~/ 2));
              await clientSock.flush();
              clientSock.destroy();
            } else {
              // Second attempt (Retry): resume remaining 50% with 206 Partial Content
              final start = int.parse(rangeMatch.group(1)!);
              final remain = payload.length - start;
              final header = 'HTTP/1.1 206 Partial Content\r\n'
                  'Content-Length: $remain\r\n'
                  'Content-Range: bytes $start-${payload.length - 1}/${payload.length}\r\n'
                  'Connection: close\r\n\r\n';
              clientSock.add(utf8.encode(header));
              const chunk = 32 * 1024;
              for (int off = start; off < payload.length; off += chunk) {
                final end =
                    (off + chunk < payload.length) ? off + chunk : payload.length;
                clientSock.add(payload.sublist(off, end));
                await clientSock.flush();
                await Future.delayed(const Duration(milliseconds: 5));
              }
              await clientSock.close();
            }
            break;
          }
        }
      });

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      AppUpdateService.allowLoopbackHttpForTesting = true;
      try {
        final cfg = makeConfig(
          url: 'http://127.0.0.1:${server.port}/siya.apk',
          sha: payloadSha,
          fileSize: payload.length,
          latestCode: 45,
          minCode: 44,
          type: AppUpdateType.mandatory,
        );
        final bridge = _FakeBridge(
          installedInfo: const InstalledAppInfo(
            packageName: 'com.siyainfotech.mobile_app',
            versionCode: 43,
            versionName: '1.0.42',
          ),
          updatesDir: tempDir,
        );
        final svc = AppUpdateService(
          bridge: bridge,
          repository: _FakeRemoteRepo(config: cfg),
        );

        final progressUpdates = <int>[];
        svc.addListener(() {
          if (svc.state.phase == AppUpdateFlowPhase.downloading) {
            progressUpdates.add(svc.state.downloadedBytes);
          }
        });

        await svc.checkForUpdates(force: true);

        // First attempt hits simulated TCP drop after 50%
        await svc.startUpdateDownloadAndInstall();
        expect(svc.state.errorType,
            equals(AppUpdateErrorType.downloadInterrupted));
        final partFile = File('${tempDir.path}/siya_update_v45.apk.part');
        expect(partFile.existsSync(), isTrue);
        expect(partFile.lengthSync(), equals(payload.length ~/ 2));
        expect(bridge.launchedInstallerPaths, isEmpty);

        // Retry with duplicate rapid clicks -> resumes via Range 206 once only!
        final f1 = svc.startUpdateDownloadAndInstall();
        final f2 = svc.startUpdateDownloadAndInstall();
        final f3 = svc.startUpdateDownloadAndInstall();
        await Future.wait([f1, f2, f3]);

        expect(serverHitCount, equals(2));
        expect(progressUpdates.any((b) => b > payload.length ~/ 2), isTrue);
        expect(svc.state.phase, equals(AppUpdateFlowPhase.installing));
        expect(bridge.launchedInstallerPaths, hasLength(1));
        expect(File(bridge.launchedInstallerPaths.first).lengthSync(),
            equals(payload.length));

        // HTTPS policy still rejects http:// when testing loopback override is OFF
        AppUpdateService.allowLoopbackHttpForTesting = false;
        expect(cfg.hasValidHttpsUrl, isFalse);
      } finally {
        AppUpdateService.allowLoopbackHttpForTesting = false;
        HttpOverrides.global = prevOverrides;
        await server.close();
      }
    });

    test('4. Rejects APK with wrong checksum, package name, signing cert, or insufficient storage', () async {
      final bridge = _FakeBridge(
        installedInfo: const InstalledAppInfo(
          packageName: 'com.siyainfotech.mobile_app',
          versionCode: 43,
          versionName: '1.0.42',
        ),
        updatesDir: tempDir,
        availableBytes: 5 * 1024 * 1024, // Only 5 MB free
      );
      final cfg = makeConfig(
        latestCode: 45,
        minCode: 44,
        fileSize: 30 * 1024 * 1024,
      );
      final service = AppUpdateService(
        bridge: bridge,
        repository: _FakeRemoteRepo(config: cfg),
      );
      await service.checkForUpdates(force: true);

      // 4a. Insufficient storage
      await service.startUpdateDownloadAndInstall();
      expect(service.state.errorType,
          equals(AppUpdateErrorType.insufficientStorage));
      expect(bridge.launchedInstallerPaths, isEmpty);

      // 4b. Pre-existing downloaded APK fails signing cert verification -> deleted!
      bridge.availableBytes = 500 * 1024 * 1024;
      final badApk = File('${tempDir.path}/siya_update_v45.apk');
      badApk.writeAsBytesSync(utf8.encode('tampered-apk'));
      bridge.verifier = (_) => const ApkVerificationResult(
            valid: false,
            errorCode: 'signing_mismatch',
            errorMessage: 'Signing key does not match SIYA ONE.',
          );
      await service.startUpdateDownloadAndInstall();
      expect(service.state.errorType, equals(AppUpdateErrorType.wrongSigningCert));
      expect(badApk.existsSync(), isFalse);
      expect(bridge.launchedInstallerPaths, isEmpty);

      // 4c. Wrong package name -> deleted!
      badApk.writeAsBytesSync(utf8.encode('wrong-pkg-apk'));
      bridge.verifier = (_) => const ApkVerificationResult(
            valid: false,
            errorCode: 'wrong_package',
            errorMessage: 'Wrong package.',
          );
      await service.startUpdateDownloadAndInstall();
      expect(service.state.errorType, equals(AppUpdateErrorType.wrongPackageName));
      expect(badApk.existsSync(), isFalse);
      expect(bridge.launchedInstallerPaths, isEmpty);
    });

    test('5. Unknown app install permission flow & post-install version verification resume cleanly', () async {
      final apkBytes = utf8.encode('valid-signed-apk-content');
      final sha = sha256.convert(apkBytes).toString();
      final bridge = _FakeBridge(
        installedInfo: const InstalledAppInfo(
          packageName: 'com.siyainfotech.mobile_app',
          versionCode: 43,
          versionName: '1.0.42',
        ),
        updatesDir: tempDir,
        canInstall: false,
      );
      final cfg = makeConfig(
        latestCode: 45,
        minCode: 44,
        sha: sha,
        fileSize: apkBytes.length,
        type: AppUpdateType.mandatory,
      );
      final cachedApk = File('${tempDir.path}/siya_update_v45.apk');
      cachedApk.writeAsBytesSync(apkBytes);

      final service = AppUpdateService(
        bridge: bridge,
        repository: _FakeRemoteRepo(config: cfg),
      );
      await service.checkForUpdates(force: true);
      await service.startUpdateDownloadAndInstall();

      expect(service.state.phase, equals(AppUpdateFlowPhase.permissionRequired));
      expect(bridge.launchedInstallerPaths, isEmpty);

      // User opens settings, grants permission, and returns to app
      await service.openInstallSettings();
      expect(bridge.openSettingsCount, equals(1));
      bridge.canInstall = true;
      await service.onAppResumed();

      expect(bridge.launchedInstallerPaths, hasLength(1));
      expect(service.state.phase, equals(AppUpdateFlowPhase.installing));

      // User cancels installation -> Force Update stays active!
      await service.onAppResumed();
      expect(service.state.isMandatoryActive, isTrue);
      expect(service.state.phase, equals(AppUpdateFlowPhase.installCancelled));

      // User completes installation -> OS versionCode is now 45 -> App unlocks!
      bridge.installedInfo = const InstalledAppInfo(
        packageName: 'com.siyainfotech.mobile_app',
        versionCode: 45,
        versionName: '1.0.44',
      );
      await service.onAppResumed();
      expect(service.state.decision, equals(AppUpdateDecision.upToDate));
      expect(service.state.isMandatoryActive, isFalse);
      expect(cachedApk.existsSync(), isFalse);
    });

    testWidgets('6. ForceUpdateScreen blocks back/skip and OptionalUpdateDialog respects LATER without repeat nag',
        (tester) async {
      final bridge = _FakeBridge(
        installedInfo: const InstalledAppInfo(
          packageName: 'com.siyainfotech.mobile_app',
          versionCode: 42,
          versionName: '1.0.41',
        ),
        updatesDir: tempDir,
      );
      final mandatoryCfg = makeConfig(
        latestCode: 45,
        minCode: 44,
        type: AppUpdateType.mandatory,
      );
      final service = AppUpdateService(
        bridge: bridge,
        repository: _FakeRemoteRepo(config: mandatoryCfg),
      );
      await service.checkForUpdates(force: true);

      await tester.pumpWidget(
        MaterialApp(home: ForceUpdateScreen(controller: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update SIYA ONE'), findsOneWidget);
      expect(find.text('UPDATE NOW'), findsOneWidget);
      expect(find.text('LATER'), findsNothing);
      expect(find.text('SKIP'), findsNothing);

      // Optional dialog renders LATER & suppresses duplicate display in same session
      final optionalCfg = makeConfig(
        latestCode: 45,
        minCode: 42,
        type: AppUpdateType.optional,
      );
      final optSvc = AppUpdateService(
        bridge: _FakeBridge(
          installedInfo: const InstalledAppInfo(
            packageName: 'com.siyainfotech.mobile_app',
            versionCode: 43,
            versionName: '1.0.42',
          ),
          updatesDir: tempDir,
        ),
        repository: _FakeRemoteRepo(config: optionalCfg),
      );
      await optSvc.checkForUpdates(force: true);
      expect(optSvc.state.shouldShowOptionalDialog, isTrue);

      await tester.pumpWidget(
        MaterialApp(home: OptionalUpdateDialog(controller: optSvc)),
      );
      await tester.pumpAndSettle();

      expect(find.text('LATER'), findsOneWidget);
      expect(find.text('UPDATE NOW'), findsOneWidget);
      await tester.tap(find.text('LATER'));
      await tester.pumpAndSettle();

      expect(optSvc.state.shouldShowOptionalDialog, isFalse);
    });

    test('7. SupabaseAppUpdateRepository falls back to version.json manifest when DB table missing', () async {
      final cfgJson = {
        'platform': 'android',
        'package_name': 'com.siyainfotech.mobile_app',
        'latest_version_name': '1.0.48',
        'latest_version_code': 49,
        'minimum_supported_version_code': 49,
        'update_enabled': true,
        'update_type': 'mandatory',
        'update_title': 'Mandatory Update v1.0.48',
        'update_message': 'Please update to latest SIYA ONE release.',
        'release_notes': 'Force Update + Sub-Vendor Dashboard & Quotation Sync',
        'apk_download_url': 'https://github.com/siyainfotechsolar/siya-data/releases/download/v1.0.48/siya-solar-v1.0.48.apk',
        'apk_sha256_checksum': 'a' * 64,
        'apk_file_size': 123456,
      };

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(cfgJson));
          await req.response.close();
        });

        final repo = SupabaseAppUpdateRepository(
          manifestFallbackUrl: 'http://127.0.0.1:${server.port}/version.json',
          supabaseFetcher: () async => throw Exception('PGRST205: table app_update_config not found'),
        );

        final cfg = await repo.fetchAndroidUpdateConfig();
        expect(cfg, isNotNull);
        expect(cfg!.latestVersionName, '1.0.48');
        expect(cfg.latestVersionCode, 49);
        expect(cfg.evaluateVersion(47), AppUpdateDecision.mandatoryUpdate);
        expect(cfg.evaluateVersion(49), AppUpdateDecision.upToDate);
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });
  });
}
