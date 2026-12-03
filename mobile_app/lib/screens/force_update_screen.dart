import 'package:flutter/material.dart';
import '../services/app_update_service.dart';

/// Mandatory full-screen Force Update gate (`PopScope(canPop: false)`).
/// Blocks dashboard, CRM, and Sub Vendor screens until the device satisfies
/// `minimumSupportedVersionCode` via verified in-app APK installation.
class ForceUpdateScreen extends StatelessWidget {
  final AppUpdateService controller;

  const ForceUpdateScreen({
    super.key,
    required this.controller,
  });

  static const Color _deepBlue = Color(0xFF0F294A);
  static const Color _deepBlueLight = Color(0xFF1E3A8A);
  static const Color _green = Color(0xFF059669);
  static const Color _gold = Color(0xFFF59E0B);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final state = controller.state;
        final cfg = state.config;
        final installed = state.installedInfo;

        return PopScope(
          canPop: false,
          child: Scaffold(
            backgroundColor: _deepBlue,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 84,
                              height: 84,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: _deepBlue,
                                shape: BoxShape.circle,
                                border: Border.all(color: _gold, width: 3),
                              ),
                              child: ClipOval(
                                child: Image.asset(
                                  'assets/images/logo.png',
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.solar_power_rounded,
                                    color: _gold,
                                    size: 44,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: _gold.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: _gold),
                              ),
                              child: const Text(
                                'REQUIRED SECURITY & VERSION UPDATE',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            cfg?.updateTitle.isNotEmpty == true
                                ? cfg!.updateTitle
                                : 'New Update Available',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: _deepBlue,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            cfg?.updateMessage.isNotEmpty == true
                                ? cfg!.updateMessage
                                : 'Please update SIYA ONE to continue using the app safely.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.45,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _versionCol(
                                  'Installed',
                                  'v${installed?.versionName ?? '--'} (${installed?.versionCode ?? '--'})',
                                  Colors.red.shade700,
                                ),
                                Icon(Icons.arrow_forward_rounded,
                                    color: _deepBlueLight),
                                _versionCol(
                                  'Latest Version',
                                  'v${cfg?.latestVersionName ?? '--'} (${cfg?.latestVersionCode ?? '--'})',
                                  _green,
                                ),
                              ],
                            ),
                          ),
                          if ((cfg?.releaseNotes ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Release Notes',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: _deepBlue,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxHeight: 130),
                                    child: SingleChildScrollView(
                                      child: Text(
                                        cfg!.releaseNotes,
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.45,
                                          color: Colors.grey.shade800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          _buildProgressOrErrorSection(state),
                          const SizedBox(height: 18),
                          _buildActionButtons(state),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _versionCol(String label, String val, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 3),
        Text(
          val,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildProgressOrErrorSection(AppUpdateState state) {
    if (state.phase == AppUpdateFlowPhase.downloading ||
        state.phase == AppUpdateFlowPhase.verifying ||
        state.phase == AppUpdateFlowPhase.installing) {
      final statusLabel = switch (state.phase) {
        AppUpdateFlowPhase.downloading =>
          'Downloading APK (${state.progressPercent}%)',
        AppUpdateFlowPhase.verifying => 'Verifying Security & Checksum...',
        AppUpdateFlowPhase.installing => 'Opening Android Installer...',
        _ => '',
      };
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _deepBlue.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _deepBlue.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    statusLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: _deepBlue,
                    ),
                  ),
                ),
                if (state.phase == AppUpdateFlowPhase.downloading)
                  Text(
                    '${state.downloadedMbText} / ${state.totalMbText} MB',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: state.phase == AppUpdateFlowPhase.downloading &&
                        state.totalBytes > 0
                    ? state.progress
                    : null,
                minHeight: 8,
                backgroundColor: Colors.grey.shade300,
                valueColor: const AlwaysStoppedAnimation<Color>(_green),
              ),
            ),
          ],
        ),
      );
    }

    if (state.phase == AppUpdateFlowPhase.permissionRequired) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _gold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _gold),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.security_update_good_rounded,
                    color: Color(0xFF92400E)),
                SizedBox(width: 8),
                Text(
                  'Install Permission Required',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF92400E),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${state.errorMessageEn ?? ''}\n${state.errorMessageMr ?? ''}',
              style: const TextStyle(fontSize: 12.5, height: 1.4),
            ),
          ],
        ),
      );
    }

    if (state.errorType != AppUpdateErrorType.none) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.red.shade300),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline_rounded, color: Colors.red.shade700),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.errorMessageEn ?? 'Update failed.',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.red.shade900,
                    ),
                  ),
                  if ((state.errorMessageMr ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      state.errorMessageMr!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.red.shade800,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_user_rounded, color: _green, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Direct secure in-app download (${state.config?.formattedFileSize ?? 'Verified APK'}). Your login & local data will stay preserved.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons(AppUpdateState state) {
    if (state.phase == AppUpdateFlowPhase.permissionRequired) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            onPressed: controller.openInstallSettings,
            icon: const Icon(Icons.settings_rounded),
            label: const Text(
              'ALLOW IN SETTINGS',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: _deepBlue,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: controller.startUpdateDownloadAndInstall,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('RETRY INSTALL'),
          ),
        ],
      );
    }

    final isRetry = state.errorType != AppUpdateErrorType.none ||
        state.phase == AppUpdateFlowPhase.installCancelled;

    return ElevatedButton.icon(
      onPressed:
          state.isBusy ? null : controller.startUpdateDownloadAndInstall,
      icon: Icon(
        isRetry ? Icons.refresh_rounded : Icons.system_update_rounded,
      ),
      label: Text(
        state.isBusy
            ? (state.phase == AppUpdateFlowPhase.verifying
                ? 'VERIFYING...'
                : state.phase == AppUpdateFlowPhase.installing
                    ? 'INSTALLING...'
                    : 'DOWNLOADING ${state.progressPercent}%')
            : (isRetry ? 'RETRY / UPDATE NOW' : 'UPDATE NOW'),
        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        disabledBackgroundColor: _green.withValues(alpha: 0.55),
        disabledForegroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
