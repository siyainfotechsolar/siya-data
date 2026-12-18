import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import 'pm_web_drop_zone.dart';

enum _QueuedUploadState { queued, uploading, failed }

class _QueuedUploadItem {
  final String localId;
  final String fileName;
  final Uint8List bytes;
  String documentType;
  _QueuedUploadState state;
  String? errorMessage;

  _QueuedUploadItem({
    required this.localId,
    required this.fileName,
    required this.bytes,
    this.state = _QueuedUploadState.queued,
    this.errorMessage,
  }) : documentType = PmDocumentType.unclassified;
}

class PmBulkDocumentManager extends StatefulWidget {
  final PmSuryaGharRegistration registration;
  final bool canEdit;
  final bool canVerify;
  final VoidCallback? onDocumentsUpdated;

  const PmBulkDocumentManager({
    super.key,
    required this.registration,
    this.canEdit = true,
    this.canVerify = true,
    this.onDocumentsUpdated,
  });

  @override
  State<PmBulkDocumentManager> createState() => _PmBulkDocumentManagerState();
}

class _PmBulkDocumentManagerState extends State<PmBulkDocumentManager> {
  final DateFormat _dtFmt = DateFormat('dd/MM/yyyy hh:mm a');
  List<PmCustomerDocument> _documents = [];
  List<PmDocumentHistoryEntry> _history = [];
  final List<_QueuedUploadItem> _uploadQueue = [];
  bool _isLoading = true;
  bool _isUploadingBatch = false;
  int _batchCompleted = 0;
  int _batchTotal = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        PmSuryaGharService.repo.fetchCustomerDocuments(widget.registration.customerId),
        PmSuryaGharService.repo.fetchDocumentHistory(widget.registration.customerId),
      ]);
      if (mounted) {
        setState(() {
          _documents = results[0] as List<PmCustomerDocument>;
          _history = results[1] as List<PmDocumentHistoryEntry>;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _pickAndUploadMultiple() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return;

    final files = <DroppedUploadFile>[];
    for (final f in picked.files) {
      if (f.bytes != null) {
        files.add(DroppedUploadFile(name: f.name, bytes: f.bytes!));
      }
    }
    if (files.isNotEmpty) {
      await _enqueueAndUpload(files);
    }
  }

  Future<void> _enqueueAndUpload(List<DroppedUploadFile> files) async {
    final added = <_QueuedUploadItem>[];
    for (final f in files) {
      final validationErr = PmSuryaGharEngine.validateDocumentFile(
        fileName: f.name,
        byteLength: f.bytes.length,
      );
      final item = _QueuedUploadItem(
        localId: '${DateTime.now().microsecondsSinceEpoch}_${f.name}',
        fileName: f.name,
        bytes: f.bytes,
        state: validationErr != null ? _QueuedUploadState.failed : _QueuedUploadState.queued,
        errorMessage: validationErr,
      );
      added.add(item);
    }

    setState(() {
      _uploadQueue.addAll(added);
    });
    await _processQueue();
  }

  Future<void> _processQueue() async {
    final toUpload = _uploadQueue.where((q) => q.state == _QueuedUploadState.queued).toList();
    if (toUpload.isEmpty) return;

    setState(() {
      _isUploadingBatch = true;
      _batchCompleted = 0;
      _batchTotal = toUpload.length;
    });

    for (final item in toUpload) {
      if (!mounted) break;
      setState(() {
        item.state = _QueuedUploadState.uploading;
        item.errorMessage = null;
      });

      try {
        await PmSuryaGharService.repo.uploadCustomerDocument(
          customerId: widget.registration.customerId,
          consumerNo: widget.registration.consumerNo,
          fileName: item.fileName,
          bytes: item.bytes,
          documentType: item.documentType,
        );
        if (mounted) {
          setState(() {
            _uploadQueue.remove(item);
            _batchCompleted++;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            item.state = _QueuedUploadState.failed;
            item.errorMessage = e.toString().replaceAll('Exception: ', '');
            _batchCompleted++;
          });
        }
      }
    }

    if (mounted) {
      setState(() => _isUploadingBatch = false);
      await _loadDocuments();
      widget.onDocumentsUpdated?.call();
    }
  }

  Future<void> _retryFailedItem(_QueuedUploadItem item) async {
    final err = PmSuryaGharEngine.validateDocumentFile(
      fileName: item.fileName,
      byteLength: item.bytes.length,
    );
    if (err != null) {
      setState(() => item.errorMessage = err);
      return;
    }
    setState(() {
      item.state = _QueuedUploadState.queued;
      item.errorMessage = null;
    });
    await _processQueue();
  }

  Future<void> _classifyDoc(PmCustomerDocument doc, String newType) async {
    try {
      await PmSuryaGharService.repo.classifyDocument(doc: doc, newDocumentType: newType);
      await _loadDocuments();
      widget.onDocumentsUpdated?.call();
    } catch (e) {
      _showError('Failed to classify document: $e');
    }
  }

  Future<void> _replaceDocWithConfirmation(PmCustomerDocument doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace Document?'),
        content: Text(
          'Replace "${doc.documentName}" (${doc.documentType})?\n\n'
          'The previous file will be archived in document replacement history.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Select New File'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty || picked.files.first.bytes == null) return;

    final file = picked.files.first;
    try {
      await PmSuryaGharService.repo.replaceDocument(
        oldDoc: doc,
        fileName: file.name,
        bytes: file.bytes!,
      );
      await _loadDocuments();
      widget.onDocumentsUpdated?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Replaced with ${file.name}'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      _showError('Replace failed: $e');
    }
  }

  Future<void> _showVerificationDialog(PmCustomerDocument doc) async {
    String selectedStatus = doc.verificationStatus;
    final remarksCtrl = TextEditingController(text: doc.verificationRemarks ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Verify: ${doc.documentType}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(doc.documentName, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedStatus,
                  decoration: const InputDecoration(labelText: 'Verification Status'),
                  items: PmDocVerificationStatus.allStatuses
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedStatus = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: remarksCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Verification Remarks',
                    hintText: 'Optional notes or reason for rejection / re-upload',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Verification'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      try {
        await PmSuryaGharService.repo.verifyDocument(
          doc: doc,
          verificationStatus: selectedStatus,
          verificationRemarks: remarksCtrl.text,
        );
        await _loadDocuments();
        widget.onDocumentsUpdated?.call();
      } catch (e) {
        _showError('Verification update failed: $e');
      }
    }
    remarksCtrl.dispose();
  }

  Future<void> _previewOrDownload(PmCustomerDocument doc) async {
    try {
      final url = await PmSuryaGharService.repo.resolveAccessibleFileUrl(doc);
      if (!doc.isPdf && mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
              child: Column(
                children: [
                  AppBar(
                    automaticallyImplyLeading: false,
                    title: Text('${doc.documentType} — ${doc.documentName}', style: const TextStyle(fontSize: 15)),
                    actions: [
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.download),
                        label: const Text('Download'),
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  Expanded(
                    child: InteractiveViewer(
                      child: Image.network(
                        url,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => Center(
                          child: OutlinedButton.icon(
                            onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('Open in Browser'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      _showError('Unable to open document: $e');
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final completion = PmSuryaGharEngine.evaluateDocumentCompletion(_documents);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Overall Document Completion Header & Required Checklist
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.verified_outlined, size: 20),
                    const SizedBox(width: 8),
                    const Text(
                      'Overall Document Completion:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 8),
                    Chip(
                      label: Text(
                        completion,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      backgroundColor: completion == 'Complete'
                          ? const Color(0xFF059669)
                          : PmDocVerificationStatus.color(completion),
                      visualDensity: VisualDensity.compact,
                    ),
                    const Spacer(),
                    Text('${_documents.length} active file(s)', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: PmDocumentType.requiredTypes.map((reqType) {
                    final matching = _documents.where(
                      (d) => d.documentType.toLowerCase() == reqType.toLowerCase(),
                    );
                    final isVerified = matching.any(
                      (d) => d.verificationStatus == PmDocVerificationStatus.verified,
                    );
                    final isPresent = matching.isNotEmpty;
                    final color = isVerified
                        ? const Color(0xFF059669)
                        : (isPresent ? const Color(0xFF0284C7) : Colors.grey);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: color.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isVerified
                                ? Icons.check_circle
                                : (isPresent ? Icons.hourglass_top : Icons.radio_button_unchecked),
                            size: 14,
                            color: color,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$reqType${isVerified ? ' (Verified)' : (isPresent ? ' (Uploaded)' : ' (Missing)')}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // All-in-One Bulk Upload Drop Zone
        if (widget.canEdit)
          PmWebDropZone(
            onFilesDropped: _enqueueAndUpload,
            child: InkWell(
              onTap: _isUploadingBatch ? null : _pickAndUploadMultiple,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cs.primary.withValues(alpha: 0.45)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.cloud_upload_outlined, size: 34, color: cs.primary),
                    const SizedBox(height: 6),
                    Text(
                      kIsWeb
                          ? 'Drag & drop multiple PDF / JPG / PNG files here, or click to select'
                          : 'Tap to select & upload multiple PDF / JPG / PNG files at once',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Upload all documents together first, then classify each file individually below (Max 15 MB/file).',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _isUploadingBatch ? null : _pickAndUploadMultiple,
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: const Text('Select Multiple Documents'),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // Batch Upload Progress & Failed Retry Queue
        if (_isUploadingBatch) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: _batchTotal > 0 ? (_batchCompleted / _batchTotal) : null,
          ),
          const SizedBox(height: 4),
          Text(
            'Uploading $_batchCompleted of $_batchTotal document(s)...',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
        if (_uploadQueue.isNotEmpty) ...[
          const SizedBox(height: 10),
          ..._uploadQueue.map((q) => Card(
                color: q.state == _QueuedUploadState.failed
                    ? Colors.red.withValues(alpha: 0.08)
                    : null,
                child: ListTile(
                  leading: q.state == _QueuedUploadState.uploading
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(
                          q.state == _QueuedUploadState.failed ? Icons.error_outline : Icons.schedule,
                          color: q.state == _QueuedUploadState.failed ? Colors.red : Colors.orange,
                        ),
                  title: Text(q.fileName),
                  subtitle: Text(
                    q.errorMessage ?? (q.state == _QueuedUploadState.uploading ? 'Uploading...' : 'Queued'),
                    style: TextStyle(color: q.state == _QueuedUploadState.failed ? Colors.red : null),
                  ),
                  trailing: q.state == _QueuedUploadState.failed
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: () => _retryFailedItem(q),
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Retry'),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() => _uploadQueue.remove(q)),
                            ),
                          ],
                        )
                      : null,
                ),
              )),
        ],

        const SizedBox(height: 14),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.red))
        else if (_isLoading)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (_documents.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('No documents uploaded yet. Upload documents above in bulk.'),
              ),
            ),
          )
        else ...[
          const Text('Uploaded Documents', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 8),
          ..._documents.map((doc) {
            final statusColor = PmDocVerificationStatus.color(doc.verificationStatus);
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          doc.isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded,
                          color: doc.isPdf ? Colors.red.shade600 : cs.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                doc.documentName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                              Text(
                                'Uploaded: ${doc.createdAt != null ? _dtFmt.format(doc.createdAt!.toLocal()) : '—'}'
                                ' • By: ${doc.uploadedByName ?? 'Staff'}'
                                ' • v${doc.versionNumber}',
                                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            doc.verificationStatus,
                            style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    if (doc.verificationRemarks != null && doc.verificationRemarks!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Verification Remarks: ${doc.verificationRemarks}',
                        style: TextStyle(fontSize: 12, color: statusColor, fontWeight: FontWeight.w500),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 220,
                          child: DropdownButtonFormField<String>(
                            initialValue: PmDocumentType.allTypes.contains(doc.documentType)
                                ? doc.documentType
                                : PmDocumentType.otherRequired,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Classify Document Type',
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: PmDocumentType.allTypes
                                .map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontSize: 13))))
                                .toList(),
                            onChanged: widget.canEdit
                                ? (val) {
                                    if (val != null && val != doc.documentType) {
                                      _classifyDoc(doc, val);
                                    }
                                  }
                                : null,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _previewOrDownload(doc),
                          icon: const Icon(Icons.visibility_outlined, size: 16),
                          label: const Text('Preview / Download'),
                        ),
                        if (widget.canVerify)
                          OutlinedButton.icon(
                            onPressed: () => _showVerificationDialog(doc),
                            icon: const Icon(Icons.fact_check_outlined, size: 16),
                            label: const Text('Verify'),
                          ),
                        if (widget.canEdit)
                          OutlinedButton.icon(
                            onPressed: () => _replaceDocWithConfirmation(doc),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                            label: Text(
                              (doc.verificationStatus == PmDocVerificationStatus.rejected ||
                                      doc.verificationStatus == PmDocVerificationStatus.reuploadRequired)
                                  ? 'Upload Corrected'
                                  : 'Replace',
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // Upload & Replacement History
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 16),
          ExpansionTile(
            title: Text(
              'Document Upload & Replacement History (${_history.length})',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            children: _history.take(25).map((h) {
              return ListTile(
                dense: true,
                leading: const Icon(Icons.history, size: 18),
                title: Text('${h.action}: ${h.fileName ?? h.newDocumentType ?? ''}'),
                subtitle: Text(
                  '${h.actedByName ?? 'Staff'} • ${h.actedAt != null ? _dtFmt.format(h.actedAt!.toLocal()) : ''}'
                  '${h.remarks != null && h.remarks!.isNotEmpty ? ' — ${h.remarks}' : ''}',
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
