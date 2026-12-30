import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import 'pm_customer_form_mobile_screen.dart';

class _MobileQueuedFile {
  final String fileName;
  final Uint8List bytes;
  bool uploading;
  String? error;

  _MobileQueuedFile({
    required this.fileName,
    required this.bytes,
    this.error,
  }) : uploading = false;
}

class PmCustomerDetailMobileScreen extends StatefulWidget {
  final PmSuryaGharRegistration registration;
  final PmPortalSettings portalSettings;
  final List<PmBranch> branches;
  final List<PmVillage> villages;
  final List<PmStaffOption> staffList;
  final bool canEdit;
  final bool? canManageOfficialStatus;
  final bool isSubVendor;
  final bool isSalesPerson;

  const PmCustomerDetailMobileScreen({
    super.key,
    required this.registration,
    required this.portalSettings,
    required this.branches,
    required this.villages,
    required this.staffList,
    this.canEdit = true,
    this.canManageOfficialStatus,
    this.isSubVendor = false,
    this.isSalesPerson = false,
  });

  @override
  State<PmCustomerDetailMobileScreen> createState() => _PmCustomerDetailMobileScreenState();
}

class _PmCustomerDetailMobileScreenState extends State<PmCustomerDetailMobileScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late PmSuryaGharRegistration _reg;
  final DateFormat _df = DateFormat('dd/MM/yyyy');
  final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');

  List<PmCustomerDocument> _docs = [];
  List<PmDocumentHistoryEntry> _docHistory = [];
  List<PmStatusHistoryEntry> _statusHistory = [];
  List<PmPaymentTypeHistoryEntry> _paymentTypeHistory = [];
  List<Map<String, dynamic>> _cashTransactions = [];
  final List<_MobileQueuedFile> _uploadQueue = [];

  bool _loadingDocs = true;
  bool _uploadingBatch = false;
  int _uploadedCount = 0;
  int _uploadTotal = 0;
  bool _saving = false;

  bool get _canManageOfficialStatus =>
      widget.canManageOfficialStatus ?? (widget.canEdit && !widget.isSubVendor && !widget.isSalesPerson);
  bool get _canUploadOrEditDocs => widget.canEdit || widget.isSubVendor || widget.isSalesPerson;

  late String _workflowStatus;
  late TextEditingController _statusRemarksCtrl;
  late TextEditingController _portalRegIdCtrl;
  late TextEditingController _finalRemarksCtrl;
  DateTime? _registrationDate;
  String? _registrationProofUrl;

  late TextEditingController _quotationCtrl;
  late TextEditingController _advanceCtrl;
  late TextEditingController _cashRemarksCtrl;
  late String _cashStatus;

  late TextEditingController _bankNameCtrl;
  late TextEditingController _appliedLoanCtrl;
  late TextEditingController _sanctionedLoanCtrl;
  late TextEditingController _disbursedLoanCtrl;
  late TextEditingController _loanRemarksCtrl;
  DateTime? _loanAppDate;
  late String _loanAppStatus;
  late String _loanSanctionStatus;
  late String _disbursementStatus;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _reg = widget.registration;
    _initControllers();
    _loadAllDetails();
  }

  void _initControllers() {
    _workflowStatus = _reg.registrationStatus;
    _statusRemarksCtrl = TextEditingController();
    _portalRegIdCtrl = TextEditingController(text: _reg.portalRegistrationId ?? '');
    _finalRemarksCtrl = TextEditingController(text: _reg.finalRemarks ?? '');
    _registrationDate = _reg.registrationDate;
    _registrationProofUrl = _reg.registrationProofUrl;

    _quotationCtrl = TextEditingController(
      text: _reg.quotationAmount != null ? _reg.quotationAmount!.toStringAsFixed(0) : '',
    );
    _advanceCtrl = TextEditingController(
      text: _reg.customerAdvance != null ? _reg.customerAdvance!.toStringAsFixed(0) : '',
    );
    _cashRemarksCtrl = TextEditingController(text: _reg.cashPaymentRemarks ?? '');
    _cashStatus = _reg.cashPaymentStatus;

    _bankNameCtrl = TextEditingController(text: _reg.bankName ?? '');
    _appliedLoanCtrl = TextEditingController(
      text: _reg.appliedLoanAmount != null ? _reg.appliedLoanAmount!.toStringAsFixed(0) : '',
    );
    _sanctionedLoanCtrl = TextEditingController(
      text: _reg.sanctionedAmount != null ? _reg.sanctionedAmount!.toStringAsFixed(0) : '',
    );
    _disbursedLoanCtrl = TextEditingController(
      text: _reg.disbursedAmount != null ? _reg.disbursedAmount!.toStringAsFixed(0) : '',
    );
    _loanRemarksCtrl = TextEditingController(text: _reg.loanRemarks ?? '');
    _loanAppDate = _reg.loanApplicationDate;
    _loanAppStatus = _reg.loanApplicationStatus;
    _loanSanctionStatus = _reg.loanSanctionStatus;
    _disbursementStatus = _reg.disbursementStatus;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _statusRemarksCtrl.dispose();
    _portalRegIdCtrl.dispose();
    _finalRemarksCtrl.dispose();
    _quotationCtrl.dispose();
    _advanceCtrl.dispose();
    _cashRemarksCtrl.dispose();
    _bankNameCtrl.dispose();
    _appliedLoanCtrl.dispose();
    _sanctionedLoanCtrl.dispose();
    _disbursedLoanCtrl.dispose();
    _loanRemarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAllDetails() async {
    setState(() => _loadingDocs = true);
    try {
      final repo = MobilePmSuryaGharService.repo;
      final res = await Future.wait([
        repo.fetchCustomerDocuments(_reg.customerId),
        repo.fetchDocumentHistory(_reg.customerId),
        repo.fetchStatusHistory(_reg.id),
        repo.fetchPaymentTypeHistory(_reg.id),
        repo.fetchCustomerPaymentTransactions(_reg.customerId),
      ]);
      if (mounted) {
        setState(() {
          _docs = res[0] as List<PmCustomerDocument>;
          _docHistory = res[1] as List<PmDocumentHistoryEntry>;
          _statusHistory = res[2] as List<PmStatusHistoryEntry>;
          _paymentTypeHistory = res[3] as List<PmPaymentTypeHistoryEntry>;
          _cashTransactions = res[4] as List<Map<String, dynamic>>;
          _loadingDocs = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDocs = false);
    }
  }

  Future<void> _refreshRegistration() async {
    try {
      final list = await MobilePmSuryaGharService.repo.fetchRegistrations();
      final updated = list.where((r) => r.id == _reg.id).firstOrNull;
      if (updated != null && mounted) {
        setState(() {
          _reg = updated;
          _workflowStatus = updated.registrationStatus;
          _registrationProofUrl = updated.registrationProofUrl ?? _registrationProofUrl;
        });
      }
      await _loadAllDetails();
    } catch (_) {}
  }

  Future<void> _pickMultipleFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return;

    final batch = <_MobileQueuedFile>[];
    for (final f in picked.files) {
      Uint8List? bytes = f.bytes;
      if (bytes == null && f.path != null) {
        bytes = await File(f.path!).readAsBytes();
      }
      if (bytes != null) {
        final err = PmSuryaGharEngine.validateDocumentFile(
          fileName: f.name,
          byteLength: bytes.length,
        );
        batch.add(_MobileQueuedFile(fileName: f.name, bytes: bytes, error: err));
      }
    }
    if (batch.isNotEmpty) {
      setState(() => _uploadQueue.addAll(batch));
      await _processQueue();
    }
  }

  Future<void> _pickMultipleGalleryPhotos() async {
    final images = await ImagePicker().pickMultiImage(imageQuality: 88);
    if (images.isEmpty) return;
    final batch = <_MobileQueuedFile>[];
    for (final img in images) {
      final bytes = await img.readAsBytes();
      final err = PmSuryaGharEngine.validateDocumentFile(
        fileName: img.name,
        byteLength: bytes.length,
      );
      batch.add(_MobileQueuedFile(fileName: img.name, bytes: bytes, error: err));
    }
    if (batch.isNotEmpty) {
      setState(() => _uploadQueue.addAll(batch));
      await _processQueue();
    }
  }

  Future<void> _processQueue() async {
    final toSend = _uploadQueue.where((q) => q.error == null).toList();
    if (toSend.isEmpty) return;
    setState(() {
      _uploadingBatch = true;
      _uploadedCount = 0;
      _uploadTotal = toSend.length;
    });

    for (final item in toSend) {
      if (!mounted) break;
      setState(() {
        item.uploading = true;
        item.error = null;
      });
      try {
        await MobilePmSuryaGharService.repo.uploadCustomerDocument(
          customerId: _reg.customerId,
          consumerNo: _reg.consumerNo,
          fileName: item.fileName,
          bytes: item.bytes,
          documentType: PmDocumentType.unclassified,
        );
        if (mounted) {
          setState(() {
            _uploadQueue.remove(item);
            _uploadedCount++;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            item.uploading = false;
            item.error = e.toString().replaceAll('Exception: ', '');
            _uploadedCount++;
          });
        }
      }
    }

    if (mounted) {
      setState(() => _uploadingBatch = false);
      await _refreshRegistration();
    }
  }

  Future<void> _retryQueueItem(_MobileQueuedFile item) async {
    final err = PmSuryaGharEngine.validateDocumentFile(
      fileName: item.fileName,
      byteLength: item.bytes.length,
    );
    if (err != null) {
      setState(() => item.error = err);
      return;
    }
    setState(() => item.error = null);
    await _processQueue();
  }

  Future<void> _replaceDoc(PmCustomerDocument doc) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace Document?'),
        content: Text('Replace "${doc.documentName}"? Previous version stays in document history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
        ],
      ),
    );
    if (confirm != true) return;

    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.first;
    final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
    if (bytes == null) return;

    try {
      await MobilePmSuryaGharService.repo.replaceDocument(
        oldDoc: doc,
        fileName: f.name,
        bytes: bytes,
      );
      await _refreshRegistration();
    } catch (e) {
      _showErr('Replace failed: $e');
    }
  }

  Future<void> _verifyDoc(PmCustomerDocument doc) async {
    String status = doc.verificationStatus;
    final remCtrl = TextEditingController(text: doc.verificationRemarks ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Verify ${doc.documentType}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: status,
                decoration: const InputDecoration(labelText: 'Verification Status'),
                items: PmDocVerificationStatus.allStatuses
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setS(() => status = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: remCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Verification Remarks'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await MobilePmSuryaGharService.repo.verifyDocument(
        doc: doc,
        verificationStatus: status,
        verificationRemarks: remCtrl.text.trim(),
      );
      await _refreshRegistration();
    }
    remCtrl.dispose();
  }

  Future<void> _uploadProof() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return;
    final f = picked.files.first;
    final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
    if (bytes == null) return;
    setState(() => _saving = true);
    try {
      final doc = await MobilePmSuryaGharService.repo.uploadCustomerDocument(
        customerId: _reg.customerId,
        consumerNo: _reg.consumerNo,
        fileName: f.name,
        bytes: bytes,
        documentType: PmDocumentType.registrationProof,
      );
      if (mounted) {
        setState(() {
          _registrationProofUrl = doc.fileUrl;
          _saving = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _showErr('Proof upload failed: $e');
      }
    }
  }

  Future<void> _saveWorkflow() async {
    setState(() => _saving = true);
    try {
      await MobilePmSuryaGharService.repo.updateWorkflowStatus(
        registration: _reg,
        newStatus: _workflowStatus,
        remarks: _statusRemarksCtrl.text.trim().isEmpty ? null : _statusRemarksCtrl.text.trim(),
        portalRegistrationId: _portalRegIdCtrl.text.trim().isEmpty ? null : _portalRegIdCtrl.text.trim(),
        registrationDate: _registrationDate,
        registrationProofUrl: _registrationProofUrl,
        finalRemarks: _finalRemarksCtrl.text.trim().isEmpty ? null : _finalRemarksCtrl.text.trim(),
      );
      _statusRemarksCtrl.clear();
      await _refreshRegistration();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Workflow updated.'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      _showErr(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showErr(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayStatus = widget.isSalesPerson
        ? PmSalesLeadStatus.labelFor(_reg.registrationStatus)
        : _reg.registrationStatus;
    final stColor = widget.isSalesPerson
        ? PmSalesLeadStatus.colorFor(displayStatus)
        : PmRegistrationStatus.color(_reg.registrationStatus);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_reg.customerName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text('${_reg.consumerNo} • ${_reg.villageName}', style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          if (_canUploadOrEditDocs)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final changed = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PmCustomerFormMobileScreen(
                      initial: _reg,
                      branches: widget.branches,
                      villages: widget.villages,
                      staffList: widget.staffList,
                      isSubVendor: widget.isSubVendor,
                      subVendorId: _reg.subVendorId,
                      subVendorName: _reg.subVendorName,
                      isSalesPerson: widget.isSalesPerson,
                      salesPersonId: _reg.salesPersonId,
                      salesPersonName: _reg.salesPersonName,
                    ),
                  ),
                );
                if (changed == true) _refreshRegistration();
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Overview'),
            Tab(text: 'Documents'),
            Tab(text: 'Workflow'),
            Tab(text: 'Cash & Loan'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Overview
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: stColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.wb_sunny_rounded, color: stColor),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Status: $displayStatus • Docs: ${_reg.documentCompletionStatus}',
                        style: TextStyle(fontWeight: FontWeight.bold, color: stColor),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _rowTile('Consumer Number', _reg.consumerNo),
              _rowTile('Mobile', _reg.mobile),
              _rowTile('DISCOM', _reg.discomName),
              _rowTile('Branch', _reg.branchName),
              _rowTile('Village', _reg.villageName),
              _rowTile('Address', _reg.fullAddress),
              _rowTile('System Capacity', _reg.systemCapacity),
              _rowTile('Assigned Staff', _reg.assignedStaffName ?? 'Unassigned'),
              _rowTile(
                'Lead Source',
                _reg.isSubVendorLead
                    ? 'Sub Vendor${(_reg.subVendorName ?? '').isNotEmpty ? ' (${_reg.subVendorName})' : ''}'
                    : (_reg.isSalesPersonLead
                        ? 'Sales Person${(_reg.salesPersonName ?? '').isNotEmpty ? ' (${_reg.salesPersonName})' : ''}'
                        : 'Office'),
              ),
              _rowTile('Payment Type', _reg.paymentType),
              _rowTile('Doc Received Date', _reg.documentReceivedDate != null ? _df.format(_reg.documentReceivedDate!) : '—'),
              _rowTile('Portal Reg ID', _reg.portalRegistrationId ?? '—'),
              if (_reg.remarks != null && _reg.remarks!.isNotEmpty) _rowTile('Remarks', _reg.remarks!),
            ],
          ),

          // Tab 2: Bulk Documents & Verification
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Overall Document Completion: ${PmSuryaGharEngine.evaluateDocumentCompletion(_docs)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      if (_canUploadOrEditDocs)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: _uploadingBatch ? null : _pickMultipleFiles,
                              icon: const Icon(Icons.upload_file, size: 18),
                              label: const Text('Pick Multiple Files (PDF/Img)'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _uploadingBatch ? null : _pickMultipleGalleryPhotos,
                              icon: const Icon(Icons.photo_library_outlined, size: 18),
                              label: const Text('Pick Gallery Photos'),
                            ),
                          ],
                        ),
                      if (_uploadingBatch) ...[
                        const SizedBox(height: 10),
                        LinearProgressIndicator(value: _uploadTotal > 0 ? _uploadedCount / _uploadTotal : null),
                        Text('Uploading $_uploadedCount / $_uploadTotal...', style: const TextStyle(fontSize: 12)),
                      ],
                    ],
                  ),
                ),
              ),
              ..._uploadQueue.map((q) => Card(
                    color: q.error != null ? Colors.red.withValues(alpha: 0.08) : null,
                    child: ListTile(
                      title: Text(q.fileName),
                      subtitle: Text(q.error ?? (q.uploading ? 'Uploading...' : 'Queued')),
                      trailing: q.error != null
                          ? TextButton(onPressed: () => _retryQueueItem(q), child: const Text('Retry'))
                          : null,
                    ),
                  )),
              const SizedBox(height: 10),
              if (_loadingDocs)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
              else if (_docs.isEmpty)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No documents uploaded yet.')))
              else
                ..._docs.map((doc) {
                  final vColor = PmDocVerificationStatus.color(doc.verificationStatus);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(doc.isPdf ? Icons.picture_as_pdf : Icons.image, color: doc.isPdf ? Colors.red : Colors.blue),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(doc.documentName, style: const TextStyle(fontWeight: FontWeight.bold)),
                              ),
                              Chip(
                                label: Text(doc.verificationStatus, style: TextStyle(color: vColor, fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          Text(
                            'Uploaded: ${doc.createdAt != null ? _dtf.format(doc.createdAt!.toLocal()) : '—'} • By: ${doc.uploadedByName ?? 'Staff'}',
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          if (doc.verificationRemarks != null && doc.verificationRemarks!.isNotEmpty)
                            Text('Remarks: ${doc.verificationRemarks}', style: TextStyle(fontSize: 12, color: vColor)),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            initialValue: PmDocumentType.allTypes.contains(doc.documentType)
                                ? doc.documentType
                                : PmDocumentType.otherRequired,
                            isDense: true,
                            decoration: const InputDecoration(labelText: 'Document Type'),
                            items: PmDocumentType.allTypes
                                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                                .toList(),
                            onChanged: _canManageOfficialStatus
                                ? (v) async {
                                    if (v != null && v != doc.documentType) {
                                      await MobilePmSuryaGharService.repo.classifyDocument(doc: doc, newDocumentType: v);
                                      _refreshRegistration();
                                    }
                                  }
                                : null,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final url = await MobilePmSuryaGharService.repo.resolveAccessibleFileUrl(doc);
                                  if (!doc.isPdf && mounted) {
                                    await showDialog(
                                      context: context,
                                      builder: (ctx) => Dialog(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AppBar(
                                              automaticallyImplyLeading: false,
                                              title: Text(doc.documentType, style: const TextStyle(fontSize: 15)),
                                              actions: [
                                                IconButton(
                                                  icon: const Icon(Icons.download_outlined),
                                                  onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                                                ),
                                                IconButton(
                                                  icon: const Icon(Icons.close),
                                                  onPressed: () => Navigator.pop(ctx),
                                                ),
                                              ],
                                            ),
                                            SizedBox(
                                              height: 360,
                                              child: InteractiveViewer(
                                                child: Image.network(
                                                  url,
                                                  fit: BoxFit.contain,
                                                  errorBuilder: (_, _, _) => Center(
                                                    child: TextButton.icon(
                                                      onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                                                      icon: const Icon(Icons.open_in_new),
                                                      label: const Text('Open Externally'),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  } else {
                                    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                                  }
                                },
                                icon: const Icon(Icons.visibility_outlined, size: 16),
                                label: const Text('Preview'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final url = await MobilePmSuryaGharService.repo.resolveAccessibleFileUrl(doc);
                                  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                                },
                                icon: const Icon(Icons.download_outlined, size: 16),
                                label: const Text('Download'),
                              ),
                              if (_canManageOfficialStatus)
                                OutlinedButton.icon(
                                  onPressed: () => _verifyDoc(doc),
                                  icon: const Icon(Icons.fact_check_outlined, size: 16),
                                  label: const Text('Verify'),
                                ),
                              if (_canUploadOrEditDocs)
                                OutlinedButton.icon(
                                  onPressed: () => _replaceDoc(doc),
                                  icon: const Icon(Icons.swap_horiz, size: 16),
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
              if (_docHistory.isNotEmpty)
                ExpansionTile(
                  title: Text('Document History (${_docHistory.length})'),
                  children: _docHistory
                      .take(20)
                      .map((h) => ListTile(
                            dense: true,
                            title: Text('${h.action}: ${h.fileName ?? h.newDocumentType ?? ''}'),
                            subtitle: Text('${h.actedByName ?? 'Staff'} • ${h.actedAt != null ? _dtf.format(h.actedAt!.toLocal()) : ''}'),
                          ))
                      .toList(),
                ),
            ],
          ),

          // Tab 3: Workflow & Registration Completion
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (widget.isSubVendor || widget.isSalesPerson) ...[
                Card(
                  color: const Color(0xFFEFF6FF),
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text(
                      'Live Office Registration Status (Read-Only): Only Admin & authorized Office Staff update official portal status.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF1E3A8A), fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Portal Status: ${widget.portalSettings.portalStatus}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: PmPortalAvailability.statusColor(widget.portalSettings.portalStatus),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _workflowStatus,
                decoration: const InputDecoration(labelText: 'Registration Status'),
                items: PmRegistrationStatus.allStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: _canManageOfficialStatus ? (v) => setState(() => _workflowStatus = v ?? _workflowStatus) : null,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _statusRemarksCtrl,
                readOnly: !_canManageOfficialStatus,
                decoration: const InputDecoration(labelText: 'Status Remarks'),
              ),
              const SizedBox(height: 14),
              const Text('Registration Completion Details', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: _portalRegIdCtrl,
                readOnly: !_canManageOfficialStatus,
                decoration: const InputDecoration(labelText: 'Portal Registration ID'),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: _canManageOfficialStatus
                    ? () async {
                        final p = await showDatePicker(
                          context: context,
                          initialDate: _registrationDate ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (p != null) setState(() => _registrationDate = p);
                      }
                    : null,
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Registration Date'),
                  child: Text(_registrationDate != null ? _df.format(_registrationDate!) : 'Select date'),
                ),
              ),
              const SizedBox(height: 10),
              if (_canManageOfficialStatus)
                OutlinedButton.icon(
                  onPressed: _saving ? null : _uploadProof,
                  icon: const Icon(Icons.upload_file),
                  label: Text(_registrationProofUrl == null ? 'Upload Registration Proof' : 'Proof Uploaded (Replace)'),
                ),
              if (_registrationProofUrl != null && _registrationProofUrl!.isNotEmpty) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final resolved = await StorageUrlHelper.resolveSignedUrl(
                      MobilePmSuryaGharService.repo.client,
                      rawUrl: _registrationProofUrl,
                    );
                    if (resolved != null && resolved.isNotEmpty) {
                      await launchUrl(Uri.parse(resolved), mode: LaunchMode.externalApplication);
                    }
                  },
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('View / Download Registration Proof'),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _finalRemarksCtrl,
                readOnly: !_canManageOfficialStatus,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Final Remarks'),
              ),
              const SizedBox(height: 12),
              if (_canManageOfficialStatus)
                FilledButton(onPressed: _saving ? null : _saveWorkflow, child: const Text('Save Workflow & Completion')),
              const SizedBox(height: 16),
              const Text('Status Audit History', style: TextStyle(fontWeight: FontWeight.bold)),
              ..._statusHistory.map((h) => ListTile(
                    dense: true,
                    title: Text('${h.previousStatus ?? 'Initial'} → ${h.newStatus}'),
                    subtitle: Text('${h.updatedByName ?? 'System'} • ${h.changedAt != null ? _dtf.format(h.changedAt!.toLocal()) : ''}'),
                  )),
            ],
          ),

          // Tab 4: Cash & Loan Management
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('A. Cash Customer Details', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _quotationCtrl,
                        readOnly: !_canManageOfficialStatus,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Quotation Amount'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _advanceCtrl,
                        readOnly: !_canManageOfficialStatus,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Customer Advance'),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _cashStatus,
                        decoration: const InputDecoration(labelText: 'Payment Status'),
                        items: PmLoanStatuses.cashPaymentStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                        onChanged: _canManageOfficialStatus ? (v) => setState(() => _cashStatus = v ?? _cashStatus) : null,
                      ),
                      const SizedBox(height: 8),
                      Text('Received: Rs. ${_reg.totalAmountReceived.toStringAsFixed(0)} | Balance: Rs. ${_reg.cashBalanceAmount.toStringAsFixed(0)}'),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _cashRemarksCtrl,
                        readOnly: !_canManageOfficialStatus,
                        decoration: const InputDecoration(labelText: 'Payment Remarks'),
                      ),
                      const SizedBox(height: 10),
                      if (_canManageOfficialStatus)
                        FilledButton(
                          onPressed: _saving
                              ? null
                              : () async {
                                  setState(() => _saving = true);
                                  try {
                                    await MobilePmSuryaGharService.repo.updateCashDetails(
                                      registration: _reg,
                                      quotationAmount: double.tryParse(_quotationCtrl.text.trim()),
                                      customerAdvance: double.tryParse(_advanceCtrl.text.trim()),
                                      paymentStatus: _cashStatus,
                                      paymentRemarks: _cashRemarksCtrl.text.trim(),
                                    );
                                    _refreshRegistration();
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Error saving cash details: $e'), backgroundColor: Colors.red),
                                      );
                                    }
                                  } finally {
                                    if (mounted) setState(() => _saving = false);
                                  }
                                },
                          child: const Text('Save Cash Details'),
                        ),
                      if (_cashTransactions.isNotEmpty) ...[
                        const Divider(),
                        ..._cashTransactions.take(5).map((t) => ListTile(
                              dense: true,
                              title: Text('Rs. ${t['amount']} (${t['payment_mode']})'),
                              subtitle: Text('${t['payment_date']} • ${t['remarks'] ?? ''}'),
                            )),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('B. Loan Customer Details', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _bankNameCtrl,
                        readOnly: !_canManageOfficialStatus,
                        decoration: const InputDecoration(labelText: 'Bank Name'),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _loanAppStatus,
                        decoration: const InputDecoration(labelText: 'Loan Application Status'),
                        items: PmLoanStatuses.applicationStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                        onChanged: _canManageOfficialStatus ? (v) => setState(() => _loanAppStatus = v ?? _loanAppStatus) : null,
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _appliedLoanCtrl,
                        readOnly: !_canManageOfficialStatus,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Applied Loan Amount'),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _loanSanctionStatus,
                        decoration: const InputDecoration(labelText: 'Loan Sanction Status'),
                        items: PmLoanStatuses.sanctionStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                        onChanged: _canManageOfficialStatus ? (v) => setState(() => _loanSanctionStatus = v ?? _loanSanctionStatus) : null,
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _sanctionedLoanCtrl,
                        readOnly: !_canManageOfficialStatus,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Sanctioned Amount'),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _disbursementStatus,
                        decoration: const InputDecoration(labelText: 'Disbursement Status'),
                        items: PmLoanStatuses.disbursementStatuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                        onChanged: _canManageOfficialStatus ? (v) => setState(() => _disbursementStatus = v ?? _disbursementStatus) : null,
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _disbursedLoanCtrl,
                        readOnly: !_canManageOfficialStatus,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Disbursed Amount'),
                      ),
                      const SizedBox(height: 8),
                      Text('Pending Loan Amount: Rs. ${_reg.pendingLoanAmount.toStringAsFixed(0)}'),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _loanRemarksCtrl,
                        readOnly: !_canManageOfficialStatus,
                        decoration: const InputDecoration(labelText: 'Loan Remarks'),
                      ),
                      const SizedBox(height: 10),
                      if (_canManageOfficialStatus)
                        FilledButton(
                          onPressed: _saving
                              ? null
                              : () async {
                                  setState(() => _saving = true);
                                  try {
                                    await MobilePmSuryaGharService.repo.updateLoanDetails(
                                      registration: _reg,
                                      bankName: _bankNameCtrl.text.trim(),
                                      loanApplicationDate: _loanAppDate,
                                      loanApplicationStatus: _loanAppStatus,
                                      appliedLoanAmount: double.tryParse(_appliedLoanCtrl.text.trim()),
                                      loanSanctionStatus: _loanSanctionStatus,
                                      sanctionedAmount: double.tryParse(_sanctionedLoanCtrl.text.trim()),
                                      disbursementStatus: _disbursementStatus,
                                      disbursedAmount: double.tryParse(_disbursedLoanCtrl.text.trim()),
                                      loanRemarks: _loanRemarksCtrl.text.trim(),
                                    );
                                    _refreshRegistration();
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Error saving loan details: $e'), backgroundColor: Colors.red),
                                      );
                                    }
                                  } finally {
                                    if (mounted) setState(() => _saving = false);
                                  }
                                },
                          child: const Text('Save Loan Details'),
                        ),
                    ],
                  ),
                ),
              ),
              if (_paymentTypeHistory.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('Payment Type History', style: TextStyle(fontWeight: FontWeight.bold)),
                ..._paymentTypeHistory.map((h) => ListTile(
                      dense: true,
                      title: Text('${h.previousPaymentType ?? 'Initial'} → ${h.newPaymentType}'),
                      subtitle: Text('${h.changedByName ?? 'System'} • ${h.changedAt != null ? _dtf.format(h.changedAt!.toLocal()) : ''}'),
                    )),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _rowTile(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 135, child: Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13))),
          Expanded(child: Text(value.isEmpty ? '—' : value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    );
  }
}
