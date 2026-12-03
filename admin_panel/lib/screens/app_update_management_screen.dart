import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/app_update_service.dart';

/// Admin Web Panel module: **App Update Management**
/// Allows Admins to upload `.apk` builds, compute/verify SHA-256 checksums,
/// configure Mandatory/Optional policies & minimum supported `versionCode`,
/// enable/disable updates, and inspect version publishing history.
class AppUpdateManagementScreen extends StatefulWidget {
  const AppUpdateManagementScreen({super.key});

  @override
  State<AppUpdateManagementScreen> createState() =>
      _AppUpdateManagementScreenState();
}

class _AppUpdateManagementScreenState extends State<AppUpdateManagementScreen> {
  static const Color _deepBlue = Color(0xFF0F294A);
  static const Color _green = Color(0xFF059669);
  static const Color _gold = Color(0xFFF59E0B);

  final _formKey = GlobalKey<FormState>();
  final _packageNameCtrl =
      TextEditingController(text: 'com.siyainfotech.mobile_app');
  final _versionNameCtrl = TextEditingController();
  final _versionCodeCtrl = TextEditingController();
  final _minVersionCodeCtrl = TextEditingController();
  final _titleCtrl = TextEditingController(text: 'New SIYA ONE Update Available');
  final _messageCtrl = TextEditingController(
    text:
        'A new version of SIYA ONE is available with improved stability, faster sync, and security enhancements.',
  );
  final _releaseNotesCtrl = TextEditingController();
  final _downloadUrlCtrl = TextEditingController();
  final _sha256Ctrl = TextEditingController();

  bool _isLoading = true;
  bool _isUploadingApk = false;
  bool _isPublishing = false;

  AppUpdateConfig? _currentConfig;
  List<AppUpdateHistoryEntry> _history = [];

  AppUpdateType _updateType = AppUpdateType.optional;
  bool _updateEnabled = true;

  // Staged local APK file (if selected before publishing)
  Uint8List? _stagedApkBytes;
  String? _stagedApkFileName;
  ApkInspectionResult? _stagedInspection;
  String? _uploadedStoragePath;
  int _apkFileSizeBytes = 0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _packageNameCtrl.dispose();
    _versionNameCtrl.dispose();
    _versionCodeCtrl.dispose();
    _minVersionCodeCtrl.dispose();
    _titleCtrl.dispose();
    _messageCtrl.dispose();
    _releaseNotesCtrl.dispose();
    _downloadUrlCtrl.dispose();
    _sha256Ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        AppUpdateService.fetchConfig(),
        AppUpdateService.fetchHistory(),
      ]);
      final cfg = results[0] as AppUpdateConfig?;
      final hist = results[1] as List<AppUpdateHistoryEntry>;
      if (!mounted) return;
      setState(() {
        _currentConfig = cfg;
        _history = hist;
        if (cfg != null) {
          _applyConfigToForm(cfg);
        }
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack('Failed to load update configuration: $e', isError: true);
    }
  }

  void _applyConfigToForm(AppUpdateConfig cfg) {
    _packageNameCtrl.text = cfg.packageName;
    _versionNameCtrl.text = cfg.latestVersionName;
    _versionCodeCtrl.text = cfg.latestVersionCode.toString();
    _minVersionCodeCtrl.text = cfg.minimumSupportedVersionCode.toString();
    _updateType = cfg.updateType;
    _updateEnabled = cfg.updateEnabled;
    _titleCtrl.text = cfg.updateTitle;
    _messageCtrl.text = cfg.updateMessage;
    _releaseNotesCtrl.text = cfg.releaseNotes;
    _downloadUrlCtrl.text = cfg.apkDownloadUrl;
    _sha256Ctrl.text = cfg.apkSha256Checksum;
    _uploadedStoragePath = cfg.apkStoragePath;
    _apkFileSizeBytes = cfg.apkFileSize;
  }

  Future<void> _pickApkFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['apk'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        _showSnack('Could not read APK file bytes. Please re-select the APK.',
            isError: true);
        return;
      }

      final inspection = ApkInspector.inspectBytes(bytes);
      if (!inspection.isValidApk) {
        _showSnack(
            inspection.errorMessage ?? 'Selected file is not a valid Android APK.',
            isError: true);
        return;
      }

      setState(() {
        _stagedApkBytes = bytes;
        _stagedApkFileName = file.name;
        _stagedInspection = inspection;
        _apkFileSizeBytes = inspection.fileSizeBytes;
        _sha256Ctrl.text = inspection.sha256Checksum;
        if (inspection.packageName != null &&
            inspection.packageName!.isNotEmpty) {
          _packageNameCtrl.text = inspection.packageName!;
        }
        if (inspection.versionName != null &&
            inspection.versionName!.isNotEmpty) {
          _versionNameCtrl.text = inspection.versionName!;
        }
        if (inspection.versionCode != null && inspection.versionCode! > 0) {
          _versionCodeCtrl.text = inspection.versionCode!.toString();
          if (_minVersionCodeCtrl.text.trim().isEmpty) {
            _minVersionCodeCtrl.text = inspection.versionCode!.toString();
          }
        }
      });

      _showSnack(
        'APK verified (${_formatBytes(inspection.fileSizeBytes)}). Click "Upload APK Now" or "Publish Update".',
      );
    } catch (e) {
      _showSnack('Failed to inspect APK: $e', isError: true);
    }
  }

  Future<bool> _uploadStagedApk() async {
    if (_stagedApkBytes == null) {
      _showSnack('Please select an .apk file first.', isError: true);
      return false;
    }
    setState(() => _isUploadingApk = true);
    try {
      final res = await AppUpdateService.uploadApkBytes(
        bytes: _stagedApkBytes!,
        originalFileName: _stagedApkFileName ?? 'siya-one.apk',
        overrideVersionName: _versionNameCtrl.text.trim(),
        overrideVersionCode: int.tryParse(_versionCodeCtrl.text.trim()),
      );
      if (!mounted) return false;
      setState(() {
        _uploadedStoragePath = res.storagePath;
        _downloadUrlCtrl.text = res.downloadUrl;
        _sha256Ctrl.text = res.sha256Checksum;
        _apkFileSizeBytes = res.fileSizeBytes;
        _stagedApkBytes = null;
        _isUploadingApk = false;
      });
      _showSnack('APK uploaded to secure HTTPS storage.');
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isUploadingApk = false);
      _showSnack('APK upload failed: $e', isError: true);
      return false;
    }
  }

  Future<void> _publishUpdate() async {
    if (!_formKey.currentState!.validate()) return;

    // Upload staged APK automatically if not yet uploaded
    if (_stagedApkBytes != null) {
      final uploaded = await _uploadStagedApk();
      if (!uploaded) return;
    }

    final latestCode = int.tryParse(_versionCodeCtrl.text.trim()) ?? 0;
    final minCode = int.tryParse(_minVersionCodeCtrl.text.trim()) ?? 0;
    if (minCode > latestCode) {
      _showSnack(
        'Minimum Supported Version Code ($minCode) cannot exceed Latest Version Code ($latestCode).',
        isError: true,
      );
      return;
    }

    if (_updateType == AppUpdateType.mandatory) {
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Publish Mandatory Force Update?'),
          content: Text(
            'Devices below versionCode $minCode (or below $latestCode under Mandatory policy) will be blocked from opening SIYA ONE until they install v${_versionNameCtrl.text.trim()} ($latestCode).\n\nPlease confirm APK URL, versionCode, and SHA-256 checksum are verified.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _deepBlue,
                foregroundColor: Colors.white,
              ),
              child: const Text('Publish Update'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    setState(() => _isPublishing = true);
    try {
      final published = await AppUpdateService.publishUpdate(
        packageName: _packageNameCtrl.text.trim(),
        latestVersionName: _versionNameCtrl.text.trim(),
        latestVersionCode: latestCode,
        minimumSupportedVersionCode: minCode,
        updateEnabled: _updateEnabled,
        updateType: _updateType,
        updateTitle: _titleCtrl.text.trim(),
        updateMessage: _messageCtrl.text.trim(),
        releaseNotes: _releaseNotesCtrl.text.trim(),
        apkStoragePath: _uploadedStoragePath,
        apkDownloadUrl: _downloadUrlCtrl.text.trim(),
        apkSha256Checksum: _sha256Ctrl.text.trim(),
        apkFileSize: _apkFileSizeBytes,
      );
      final hist = await AppUpdateService.fetchHistory();
      if (!mounted) return;
      setState(() {
        _currentConfig = published;
        _history = hist;
        _isPublishing = false;
      });
      _showSnack(
        'Published SIYA ONE v${published.latestVersionName} (Code ${published.latestVersionCode}).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isPublishing = false);
      _showSnack('Failed to publish update: $e', isError: true);
    }
  }

  Future<void> _toggleEnabled(bool enabled) async {
    setState(() => _isPublishing = true);
    try {
      final updated = await AppUpdateService.toggleUpdateEnabled(enabled);
      final hist = await AppUpdateService.fetchHistory();
      if (!mounted) return;
      setState(() {
        _currentConfig = updated;
        _updateEnabled = updated.updateEnabled;
        _history = hist;
        _isPublishing = false;
      });
      _showSnack(enabled
          ? 'App updates enabled for Android devices.'
          : 'App updates disabled. Devices will not be blocked or prompted.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isPublishing = false);
      _showSnack('Failed to update status: $e', isError: true);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : _green,
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB ($bytes bytes)';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB ($bytes bytes)';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _buildHeaderBanner(),
                  const SizedBox(height: 16),
                  _buildPublishedSummaryCard(),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 1024) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _buildPublishFormCard()),
                            const SizedBox(width: 16),
                            Expanded(flex: 2, child: _buildHistoryCard()),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          _buildPublishFormCard(),
                          const SizedBox(height: 16),
                          _buildHistoryCard(),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildHeaderBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_deepBlue, Color(0xFF1E3A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _gold.withValues(alpha: 0.5)),
            ),
            child: const Icon(Icons.system_update_rounded,
                color: _gold, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'App Update Management',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Direct Android APK distribution with SHA-256 verification, minimum supported versionCode lock & publishing audit trail.',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _loadData,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Reload configuration',
          ),
        ],
      ),
    );
  }

  Widget _buildPublishedSummaryCard() {
    final cfg = _currentConfig;
    return Card(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: cfg == null
            ? Row(
                children: const [
                  Icon(Icons.info_outline, color: _gold),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No Android update policy published yet. Select your signed release APK below and publish the first update.',
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'LIVE PUBLISHED POLICY',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: _deepBlue,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _pill(
                        cfg.updateEnabled ? 'ACTIVE' : 'DISABLED',
                        cfg.updateEnabled ? _green : Colors.grey.shade700,
                      ),
                      const SizedBox(width: 8),
                      _pill(
                        cfg.updateType == AppUpdateType.mandatory
                            ? 'MANDATORY'
                            : 'OPTIONAL',
                        cfg.updateType == AppUpdateType.mandatory
                            ? Colors.red.shade700
                            : _gold,
                      ),
                      const Spacer(),
                      OutlinedButton.icon(
                        onPressed: _isPublishing
                            ? null
                            : () => _toggleEnabled(!cfg.updateEnabled),
                        icon: Icon(cfg.updateEnabled
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline),
                        label: Text(cfg.updateEnabled
                            ? 'Disable Update'
                            : 'Enable Update'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 24,
                    runSpacing: 10,
                    children: [
                      _statItem('Latest Version',
                          'v${cfg.latestVersionName} (Code ${cfg.latestVersionCode})'),
                      _statItem('Minimum Supported Code',
                          '${cfg.minimumSupportedVersionCode}'),
                      _statItem('APK File Size', cfg.formattedFileSize),
                      _statItem(
                        'Published',
                        cfg.updatedAt != null
                            ? DateFormat('dd MMM yyyy, hh:mm a')
                                .format(cfg.updatedAt!.toLocal())
                            : '—',
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'SHA-256: ${cfg.apkSha256Checksum}',
                          style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.grey.shade700,
                              fontFamily: 'monospace'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        tooltip: 'Copy SHA-256 Checksum',
                        onPressed: () {
                          Clipboard.setData(
                              ClipboardData(text: cfg.apkSha256Checksum));
                          _showSnack('SHA-256 checksum copied.');
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.link_rounded, size: 18),
                        tooltip: 'Copy HTTPS Download URL',
                        onPressed: () {
                          Clipboard.setData(
                              ClipboardData(text: cfg.apkDownloadUrl));
                          _showSnack('Download URL copied.');
                        },
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildPublishFormCard() {
    return Card(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Upload APK & Configure Release Policy',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _deepBlue,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isUploadingApk ? null : _pickApkFile,
                          icon: const Icon(Icons.upload_file_rounded),
                          label: const Text('Select Signed APK (.apk)'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _deepBlue,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        if (_stagedApkBytes != null)
                          OutlinedButton.icon(
                            onPressed:
                                _isUploadingApk ? null : _uploadStagedApk,
                            icon: _isUploadingApk
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.cloud_upload_rounded),
                            label: Text(_isUploadingApk
                                ? 'Uploading...'
                                : 'Upload APK Now'),
                          ),
                        if (_apkFileSizeBytes > 0)
                          Chip(
                            label: Text(_formatBytes(_apkFileSizeBytes)),
                            backgroundColor: _green.withValues(alpha: 0.1),
                          ),
                      ],
                    ),
                    if (_stagedInspection != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Selected: $_stagedApkFileName • Package: ${_stagedInspection!.packageName ?? 'Not parsed'} • Signature: ${_stagedInspection!.hasSignature ? 'Present' : 'Check APK signing'}',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey.shade800),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _versionNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Latest Version Name *',
                        hintText: 'e.g. 1.0.43',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _versionCodeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Latest Version Code *',
                        hintText: 'e.g. 44',
                      ),
                      validator: (v) {
                        final n = int.tryParse(v?.trim() ?? '');
                        if (n == null || n <= 0) return 'Enter positive int';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _minVersionCodeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Min Supported Version Code *',
                        hintText: 'e.g. 43',
                      ),
                      validator: (v) {
                        final n = int.tryParse(v?.trim() ?? '');
                        if (n == null || n <= 0) return 'Enter positive int';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _packageNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Android Package / Application ID *',
                      ),
                      validator: (v) =>
                          (v == null || !v.contains('.')) ? 'Invalid ID' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<AppUpdateType>(
                      initialValue: _updateType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Update Type',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: AppUpdateType.optional,
                          child: Text('Optional Update (Dialog + Later)',
                              overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: AppUpdateType.mandatory,
                          child: Text('Mandatory Force Update (Blocking)',
                              overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _updateType = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Update Title *',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _messageCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Update Message *',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _releaseNotesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Release Notes',
                  hintText: '• Performance improvements\n• GST portal fixes',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _downloadUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'HTTPS APK Download URL *',
                  hintText: 'https://.../app-release.apk',
                ),
                validator: (v) {
                  if (_stagedApkBytes != null &&
                      (v == null || v.trim().isEmpty)) {
                    return null; // Will be populated automatically by upload
                  }
                  if (v == null ||
                      !v.trim().toLowerCase().startsWith('https://')) {
                    return 'Must be a valid https:// URL';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _sha256Ctrl,
                decoration: const InputDecoration(
                  labelText: 'APK SHA-256 Checksum (64-hex) *',
                ),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(s)) {
                    return 'Must be a 64-character SHA-256 hex digest';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable Update Distribution'),
                subtitle: const Text(
                    'When disabled, Android devices will skip update prompts.'),
                value: _updateEnabled,
                onChanged: (v) => setState(() => _updateEnabled = v),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isPublishing ? null : _publishUpdate,
                  icon: _isPublishing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.publish_rounded),
                  label: Text(
                    _isPublishing ? 'Publishing...' : 'Publish Update',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryCard() {
    return Card(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Publishing History',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: _deepBlue,
              ),
            ),
            const SizedBox(height: 12),
            if (_history.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No published versions recorded yet.',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              )
            else
              ..._history.map((h) => Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'v${h.versionName} (${h.versionCode})',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            const SizedBox(width: 8),
                            _pill(
                              h.action.toUpperCase(),
                              h.action == 'disabled'
                                  ? Colors.grey.shade700
                                  : _deepBlue,
                            ),
                            const SizedBox(width: 6),
                            _pill(
                              h.updateType.wireValue.toUpperCase(),
                              h.updateType == AppUpdateType.mandatory
                                  ? Colors.red.shade700
                                  : _gold,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Min Code: ${h.minimumSupportedVersionCode} • Size: ${_formatBytes(h.apkFileSize)}',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700),
                        ),
                        Text(
                          'SHA-256: ${h.apkSha256Checksum.length > 16 ? '${h.apkSha256Checksum.substring(0, 16)}...' : h.apkSha256Checksum}',
                          style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                              fontFamily: 'monospace'),
                        ),
                        Text(
                          '${DateFormat('dd MMM yyyy, hh:mm a').format(h.publishedAt.toLocal())} • ${h.publishedByName ?? 'Admin'}',
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  )),
          ],
        ),
      ),
    );
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style:
            TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  Widget _statItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        const SizedBox(height: 2),
        Text(value,
            style: const TextStyle(
                fontSize: 13.5, fontWeight: FontWeight.w700, color: _deepBlue)),
      ],
    );
  }
}
