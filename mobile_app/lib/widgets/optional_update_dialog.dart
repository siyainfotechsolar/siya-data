import 'package:flutter/material.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/app_update_service.dart';

/// Optional update modal allowing either direct in-app UPDATE NOW download or
/// LATER dismissal without nagging repeatedly across screen transitions.
class OptionalUpdateDialog extends StatelessWidget {
  final AppUpdateService controller;

  const OptionalUpdateDialog({
    super.key,
    required this.controller,
  });

  static const Color _deepBlue = Color(0xFF0F294A);
  static const Color _green = Color(0xFF059669);
  static const Color _gold = Color(0xFFF59E0B);

  static bool _isDialogVisible = false;

  static Future<void> showIfNeeded(
    BuildContext context,
    AppUpdateService controller,
  ) async {
    if (_isDialogVisible || !controller.state.shouldShowOptionalDialog) return;
    _isDialogVisible = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => OptionalUpdateDialog(controller: controller),
      );
    } finally {
      _isDialogVisible = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final state = controller.state;
        final cfg = state.config;
        if (state.decision == AppUpdateDecision.upToDate && !state.isBusy) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          });
        }

        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _deepBlue,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _gold),
                ),
                child: const Icon(Icons.system_update_rounded,
                    color: _gold, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cfg?.updateTitle.isNotEmpty == true
                          ? cfg!.updateTitle
                          : 'Update Available',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: _deepBlue,
                      ),
                    ),
                    Text(
                      'v${cfg?.latestVersionName ?? ''} • ${cfg?.formattedFileSize ?? ''}',
                      style: TextStyle(
                          fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((cfg?.updateMessage ?? '').trim().isNotEmpty)
                    Text(
                      cfg!.updateMessage,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: Colors.grey.shade800,
                        height: 1.4,
                      ),
                    ),
                  if ((cfg?.releaseNotes ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Text(
                        cfg!.releaseNotes,
                        style: TextStyle(
                            fontSize: 12.5, color: Colors.grey.shade700),
                      ),
                    ),
                  ],
                  if (state.phase == AppUpdateFlowPhase.downloading ||
                      state.phase == AppUpdateFlowPhase.verifying ||
                      state.phase == AppUpdateFlowPhase.installing) ...[
                    const SizedBox(height: 14),
                    Text(
                      state.phase == AppUpdateFlowPhase.downloading
                          ? 'Downloading ${state.progressPercent}% (${state.downloadedMbText} / ${state.totalMbText} MB)'
                          : state.phase == AppUpdateFlowPhase.verifying
                              ? 'Verifying APK SHA-256 & Signing Key...'
                              : 'Opening Android Installer...',
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _deepBlue),
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: state.phase == AppUpdateFlowPhase.downloading &&
                              state.totalBytes > 0
                          ? state.progress
                          : null,
                      valueColor: const AlwaysStoppedAnimation<Color>(_green),
                    ),
                  ],
                  if (state.phase == AppUpdateFlowPhase.permissionRequired) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${state.errorMessageEn ?? ''}\n${state.errorMessageMr ?? ''}',
                      style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF92400E),
                          fontWeight: FontWeight.w600),
                    ),
                  ] else if (state.errorType != AppUpdateErrorType.none) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${state.errorMessageEn ?? ''}\n${state.errorMessageMr ?? ''}',
                      style: TextStyle(
                          fontSize: 12,
                          color: Colors.red.shade700,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: state.isBusy
                  ? null
                  : () {
                      controller.dismissOptionalUpdate();
                      Navigator.of(context).pop();
                    },
              child: const Text('LATER'),
            ),
            if (state.phase == AppUpdateFlowPhase.permissionRequired)
              ElevatedButton(
                onPressed: controller.openInstallSettings,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _deepBlue,
                ),
                child: const Text('ALLOW IN SETTINGS'),
              )
            else
              ElevatedButton(
                onPressed: state.isBusy
                    ? null
                    : controller.startUpdateDownloadAndInstall,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                ),
                child: Text(state.errorType != AppUpdateErrorType.none
                    ? 'RETRY'
                    : 'UPDATE NOW'),
              ),
          ],
        );
      },
    );
  }
}
