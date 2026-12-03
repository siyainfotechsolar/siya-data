import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:admin_panel/services/app_update_service.dart';
import 'package:admin_panel/screens/app_update_management_screen.dart';

Uint8List _buildSyntheticApk({
  String packageName = 'com.siyainfotech.mobile_app',
  int versionCode = 44,
  String versionName = '1.0.43',
  bool signed = true,
}) {
  final archive = Archive();
  final manifestText = utf8.encode(
    '<manifest package="$packageName" versionCode="$versionCode" versionName="$versionName"/>',
  );
  archive.addFile(ArchiveFile('AndroidManifest.xml', manifestText.length, manifestText));
  if (signed) {
    final certBytes = utf8.encode('SYNTHETIC_CERT');
    archive.addFile(ArchiveFile('META-INF/CERT.RSA', certBytes.length, certBytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService.resetInMemoryForTesting();
  });

  group('Admin Panel — App Update Management & ApkInspector Tests', () {
    test('1. ApkInspector computes SHA-256, extracts metadata, and rejects non-APK files', () {
      final apkBytes = _buildSyntheticApk(versionCode: 44, versionName: '1.0.43');
      final expectedSha = sha256.convert(apkBytes).toString().toLowerCase();

      final valid = ApkInspector.inspectBytes(apkBytes);
      expect(valid.isValidApk, isTrue);
      expect(valid.hasManifest, isTrue);
      expect(valid.hasSignature, isTrue);
      expect(valid.sha256Checksum, equals(expectedSha));
      expect(valid.fileSizeBytes, equals(apkBytes.length));
      expect(valid.packageName, equals('com.siyainfotech.mobile_app'));
      expect(valid.versionCode, equals(44));
      expect(valid.versionName, equals('1.0.43'));

      final invalid = ApkInspector.inspectBytes(Uint8List.fromList([1, 2, 3, 4]));
      expect(invalid.isValidApk, isFalse);
      expect(invalid.hasManifest, isFalse);

      // Verify on real compiled release APK if present in workspace
      final realApk = File(
          'c:/ide/siya data/mobile_app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk');
      if (realApk.existsSync()) {
        final realBytes = realApk.readAsBytesSync();
        final realInfo = ApkInspector.inspectBytes(realBytes);
        expect(realInfo.isValidApk, isTrue);
        expect(realInfo.hasManifest, isTrue);
        expect(realInfo.hasSignature, isTrue);
        expect(realInfo.packageName, equals('com.siyainfotech.mobile_app'));
        expect(realInfo.versionCode, greaterThanOrEqualTo(42));
      }
    });

    test('2. Admin AppUpdateService uploads APK, publishes config, preserves history & toggles state', () async {
      final apkBytes = _buildSyntheticApk(versionCode: 45, versionName: '1.0.44');
      final uploaded = await AppUpdateService.uploadApkBytes(
        bytes: apkBytes,
        originalFileName: 'siya-one-v1.0.44.apk',
        overrideVersionName: '1.0.44',
        overrideVersionCode: 45,
      );

      expect(uploaded.downloadUrl, startsWith('https://'));
      expect(uploaded.sha256Checksum.length, equals(64));
      expect(uploaded.fileSizeBytes, equals(apkBytes.length));

      final published = await AppUpdateService.publishUpdate(
        latestVersionName: '1.0.44',
        latestVersionCode: 45,
        minimumSupportedVersionCode: 44,
        updateEnabled: true,
        updateType: AppUpdateType.mandatory,
        updateTitle: 'Mandatory Security Update',
        updateMessage: 'Please update now.',
        releaseNotes: '• Security & Force Update System',
        apkStoragePath: uploaded.storagePath,
        apkDownloadUrl: uploaded.downloadUrl,
        apkSha256Checksum: uploaded.sha256Checksum,
        apkFileSize: uploaded.fileSizeBytes,
      );

      expect(published.latestVersionCode, equals(45));
      expect(published.minimumSupportedVersionCode, equals(44));
      expect(published.updateType, equals(AppUpdateType.mandatory));
      expect(published.updateEnabled, isTrue);

      await AppUpdateService.toggleUpdateEnabled(false);
      final afterToggle = await AppUpdateService.fetchConfig();
      expect(afterToggle?.updateEnabled, isFalse);

      final history = await AppUpdateService.fetchHistory();
      expect(history.length, equals(2));
      expect(history.first.action, equals('disabled'));
      expect(history.last.action, equals('published'));
    });

    test('3. AppUpdateConfig rejects invalid URL, checksum, or min > latest', () async {
      final sha = sha256.convert(utf8.encode('apk')).toString();

      await expectLater(
        () => AppUpdateService.publishUpdate(
          latestVersionName: '1.0.44',
          latestVersionCode: 44,
          minimumSupportedVersionCode: 45,
          updateEnabled: true,
          updateType: AppUpdateType.mandatory,
          updateTitle: 'Invalid',
          updateMessage: 'Invalid',
          releaseNotes: '',
          apkDownloadUrl: 'https://example.com/app.apk',
          apkSha256Checksum: sha,
          apkFileSize: 1000,
        ),
        throwsException,
      );

      await expectLater(
        () => AppUpdateService.publishUpdate(
          latestVersionName: '1.0.44',
          latestVersionCode: 45,
          minimumSupportedVersionCode: 44,
          updateEnabled: true,
          updateType: AppUpdateType.optional,
          updateTitle: 'Invalid URL',
          updateMessage: 'Msg',
          releaseNotes: '',
          apkDownloadUrl: 'http://insecure.example.com/app.apk',
          apkSha256Checksum: sha,
          apkFileSize: 1000,
        ),
        throwsException,
      );
    });

    testWidgets('4. AppUpdateManagementScreen renders published policy, form & history cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      final sha = sha256.convert(utf8.encode('siya-apk-payload')).toString();
      await AppUpdateService.publishUpdate(
        latestVersionName: '1.0.45',
        latestVersionCode: 46,
        minimumSupportedVersionCode: 44,
        updateEnabled: true,
        updateType: AppUpdateType.mandatory,
        updateTitle: 'Critical Update 1.0.45',
        updateMessage: 'Update SIYA ONE immediately.',
        releaseNotes: '• Direct APK updater',
        apkDownloadUrl: 'https://cdn.example.com/siya-v1.0.45.apk',
        apkSha256Checksum: sha,
        apkFileSize: 31457280,
      );

      await tester.pumpWidget(
        const MaterialApp(home: AppUpdateManagementScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('App Update Management'), findsOneWidget);
      expect(find.text('LIVE PUBLISHED POLICY'), findsOneWidget);
      expect(find.text('MANDATORY'), findsWidgets);
      expect(find.text('Publishing History'), findsOneWidget);
      expect(find.textContaining('30.00 MB'), findsWidgets);

      await tester.binding.setSurfaceSize(null);
    });
  });
}
