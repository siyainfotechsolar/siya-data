package com.siyainfotech.mobile_app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Native Android bridge for SIYA ONE Direct In-App Update verification and installation:
 * - Reads actual installed [versionCode], [versionName], [packageName] and signing certificates.
 * - Verifies downloaded APK SHA-256, packageName, versionCode, integrity, and signing key.
 * - Checks & guides user to REQUEST_INSTALL_PACKAGES settings.
 * - Launches official Android Package Installer via FileProvider content:// URI (never file://).
 */
class AppUpdaterBridge(private val activity: Activity) {
    companion object {
        const val CHANNEL = "com.siyainfotech.mobile_app/app_updater"
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun attach(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledAppInfo" -> handleGetInstalledAppInfo(result)
                    "getUpdatesDirectoryPath" -> handleGetUpdatesDirectoryPath(result)
                    "getAvailableStorageBytes" -> handleGetAvailableStorageBytes(result)
                    "verifyApkFile" -> handleVerifyApkFile(call, result)
                    "canRequestPackageInstalls" -> handleCanRequestPackageInstalls(result)
                    "openInstallPermissionSettings" -> handleOpenInstallPermissionSettings(result)
                    "installApk" -> handleInstallApk(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleGetInstalledAppInfo(result: MethodChannel.Result) {
        try {
            val info = readInstalledPackageInfo()
            val versionCode = PackageInfoCompat.getLongVersionCode(info)
            val certs = extractCertSha256List(info)
            result.success(
                mapOf(
                    "packageName" to activity.packageName,
                    "versionCode" to versionCode.toInt(),
                    "versionName" to (info.versionName ?: ""),
                    "signingCertsSha256" to certs
                )
            )
        } catch (e: Exception) {
            result.error("APP_INFO_ERROR", e.message, null)
        }
    }

    private fun handleGetUpdatesDirectoryPath(result: MethodChannel.Result) {
        try {
            val dir = File(activity.applicationContext.filesDir, "app_updates")
            if (!dir.exists()) {
                dir.mkdirs()
            }
            result.success(dir.absolutePath)
        } catch (e: Exception) {
            result.error("DIR_ERROR", e.message, null)
        }
    }

    private fun handleGetAvailableStorageBytes(result: MethodChannel.Result) {
        try {
            val dir = File(activity.applicationContext.filesDir, "app_updates")
            if (!dir.exists()) {
                dir.mkdirs()
            }
            val stat = StatFs(dir.absolutePath)
            result.success(stat.availableBytes)
        } catch (e: Exception) {
            result.error("STORAGE_ERROR", e.message, null)
        }
    }

    private fun handleVerifyApkFile(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath") ?: ""
        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim().lowercase()
        val expectedPackageName = (call.argument<String>("expectedPackageName") ?: activity.packageName).trim()
        val expectedVersionCode = call.argument<Int>("expectedVersionCode") ?: 0
        val expectedSigningCertSha256 =
            (call.argument<String>("expectedSigningCertSha256") ?: "").trim().uppercase().replace(":", "")

        executor.execute {
            val verification = verifyApkInternal(
                filePath = filePath,
                expectedSha256 = expectedSha256,
                expectedPackageName = expectedPackageName,
                expectedVersionCode = expectedVersionCode,
                expectedSigningCertSha256 = expectedSigningCertSha256
            )
            mainHandler.post { result.success(verification) }
        }
    }

    private fun verifyApkInternal(
        filePath: String,
        expectedSha256: String,
        expectedPackageName: String,
        expectedVersionCode: Int,
        expectedSigningCertSha256: String
    ): Map<String, Any?> {
        if (filePath.isBlank()) {
            return failVerification("corrupted_apk", "APK file path is empty.")
        }
        val file = File(filePath)
        if (!file.exists() || !file.isFile || file.length() <= 0L) {
            return failVerification("corrupted_apk", "Downloaded APK file is missing or empty.")
        }

        // 1. Verify SHA-256 Checksum
        val actualSha256 = try {
            computeFileSha256(file)
        } catch (e: Exception) {
            return failVerification("corrupted_apk", "Could not compute APK checksum: ${e.message}")
        }
        if (expectedSha256.isNotEmpty() && !actualSha256.equals(expectedSha256, ignoreCase = true)) {
            return failVerification(
                "checksum_mismatch",
                "APK SHA-256 checksum mismatch. File may be corrupted or modified.",
                extra = mapOf("actualSha256" to actualSha256)
            )
        }

        // 2. Parse APK archive manifest & signatures via Android PackageManager
        val pm = activity.applicationContext.packageManager
        val archiveInfo = readArchivePackageInfo(pm, file.absolutePath)
            ?: return failVerification(
                "corrupted_apk",
                "Downloaded file is corrupted or not a valid Android APK package."
            )

        // 3. Verify Package Name / applicationId matches installed app
        val installedPkg = activity.packageName
        val archivePkg = archiveInfo.packageName ?: ""
        if (archivePkg != installedPkg || (expectedPackageName.isNotEmpty() && archivePkg != expectedPackageName)) {
            return failVerification(
                "wrong_package",
                "APK package mismatch ($archivePkg). Expected $installedPkg."
            )
        }

        // 4. Verify versionCode (must not downgrade and must match expected version if provided)
        val installedInfo = readInstalledPackageInfo()
        val installedCode = PackageInfoCompat.getLongVersionCode(installedInfo)
        val archiveCode = PackageInfoCompat.getLongVersionCode(archiveInfo)

        if (archiveCode < installedCode) {
            return failVerification(
                "older_version",
                "Downloaded APK versionCode ($archiveCode) is older than installed ($installedCode)."
            )
        }
        if (expectedVersionCode > 0 && archiveCode != expectedVersionCode.toLong()) {
            return failVerification(
                "unexpected_version",
                "Downloaded APK versionCode ($archiveCode) does not match expected version ($expectedVersionCode)."
            )
        }

        // 5. Verify APK signing certificate matches installed SIYA ONE signing certificate
        val installedCerts = extractCertSha256List(installedInfo).map { it.uppercase() }.toSet()
        val archiveCerts = extractCertSha256List(archiveInfo).map { it.uppercase() }.toSet()

        if (archiveCerts.isEmpty()) {
            return failVerification(
                "signing_mismatch",
                "Downloaded APK does not contain a readable signing certificate."
            )
        }
        if (installedCerts.isNotEmpty() && archiveCerts.intersect(installedCerts).isEmpty()) {
            return failVerification(
                "signing_mismatch",
                "APK signing certificate does not match the installed SIYA ONE signing key."
            )
        }
        if (expectedSigningCertSha256.isNotEmpty() && !archiveCerts.contains(expectedSigningCertSha256)) {
            return failVerification(
                "signing_mismatch",
                "APK signing certificate does not match Admin expected signing certificate."
            )
        }

        return mapOf(
            "valid" to true,
            "errorCode" to null,
            "errorMessage" to null,
            "actualSha256" to actualSha256,
            "packageName" to archivePkg,
            "versionCode" to archiveCode.toInt(),
            "versionName" to (archiveInfo.versionName ?: ""),
            "signingCertsSha256" to archiveCerts.toList()
        )
    }

    private fun failVerification(
        code: String,
        message: String,
        extra: Map<String, Any?> = emptyMap()
    ): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>(
            "valid" to false,
            "errorCode" to code,
            "errorMessage" to message
        )
        out.putAll(extra)
        return out
    }

    private fun readInstalledPackageInfo(): PackageInfo {
        val pm = activity.applicationContext.packageManager
        val pkg = activity.packageName
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageInfo(
                pkg,
                PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong())
            )
        } else {
            @Suppress("DEPRECATION")
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                PackageManager.GET_SIGNATURES
            }
            @Suppress("DEPRECATION")
            pm.getPackageInfo(pkg, flags)
        }
    }

    private fun readArchivePackageInfo(pm: PackageManager, apkPath: String): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageArchiveInfo(
                    apkPath,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES
                } else {
                    PackageManager.GET_SIGNATURES
                }
                @Suppress("DEPRECATION")
                pm.getPackageArchiveInfo(apkPath, flags)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun extractCertSha256List(info: PackageInfo): List<String> {
        val signatures = mutableListOf<Signature>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val sInfo = info.signingInfo
            if (sInfo != null) {
                val array = if (sInfo.hasMultipleSigners()) {
                    sInfo.apkContentsSigners
                } else {
                    sInfo.signingCertificateHistory
                }
                if (array != null) {
                    signatures.addAll(array)
                }
            }
        }
        if (signatures.isEmpty()) {
            @Suppress("DEPRECATION")
            val legacy = info.signatures
            if (legacy != null) {
                signatures.addAll(legacy)
            }
        }

        val md = MessageDigest.getInstance("SHA-256")
        return signatures.mapNotNull { sig ->
            try {
                val digest = md.digest(sig.toByteArray())
                md.reset()
                digest.joinToString("") { "%02X".format(it) }
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun computeFileSha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { fis ->
            val buf = ByteArray(16384)
            var n: Int
            while (fis.read(buf).also { n = it } != -1) {
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun handleCanRequestPackageInstalls(result: MethodChannel.Result) {
        try {
            val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                activity.applicationContext.packageManager.canRequestPackageInstalls()
            } else {
                true
            }
            result.success(allowed)
        } catch (e: Exception) {
            result.error("PERM_CHECK_ERROR", e.message, null)
        }
    }

    private fun handleOpenInstallPermissionSettings(result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val intent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(intent)
                result.success(true)
            } else {
                result.success(true)
            }
        } catch (e: Exception) {
            result.error("OPEN_SETTINGS_ERROR", e.message, null)
        }
    }

    private fun handleInstallApk(call: MethodCall, result: MethodChannel.Result) {
        try {
            val filePath = call.argument<String>("filePath") ?: ""
            if (filePath.isBlank()) {
                result.error("INSTALL_ERROR", "Missing APK file path.", null)
                return
            }
            val file = File(filePath)
            if (!file.exists() || !file.isFile) {
                result.error("INSTALL_ERROR", "Verified APK file not found on disk.", null)
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !activity.applicationContext.packageManager.canRequestPackageInstalls()
            ) {
                result.error("PERMISSION_DENIED", "Install unknown apps permission is not enabled.", null)
                return
            }

            val authority = "${activity.packageName}.fileprovider"
            val contentUri = FileProvider.getUriForFile(activity.applicationContext, authority, file)

            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }

            if (installIntent.resolveActivity(activity.applicationContext.packageManager) == null) {
                @Suppress("DEPRECATION")
                val fallback = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                    data = contentUri
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                }
                activity.startActivity(fallback)
            } else {
                activity.startActivity(installIntent)
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("INSTALL_FAILED", e.message ?: "Could not launch Android Package Installer.", null)
        }
    }
}
