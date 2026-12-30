import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/customer_signature_helper.dart';
import '../services/msedcl_change_of_name_service.dart';
import '../services/msedcl_pdf_service.dart';
import '../services/sub_vendor_portal_service.dart';
import '../services/supabase_service.dart';

/// MSEDCL Change of Name Portal Dialog for Web Sub Vendor Login.
class SubVendorChangeOfNameDialog extends StatefulWidget {
  final SubVendor vendor;
  final List<MsedclChangeOfNameApplication> initialApplications;
  final VoidCallback onUpdated;

  const SubVendorChangeOfNameDialog({
    super.key,
    required this.vendor,
    required this.initialApplications,
    required this.onUpdated,
  });

  @override
  State<SubVendorChangeOfNameDialog> createState() =>
      _SubVendorChangeOfNameDialogState();
}

class _SubVendorChangeOfNameDialogState
    extends State<SubVendorChangeOfNameDialog> {
  late List<MsedclChangeOfNameApplication> _apps;
  String _statusFilter = 'All';
  String _search = '';
  bool _loading = false;
  bool _busyPdf = false;
  final _dateFmt = DateFormat('dd-MM-yyyy');

  bool _isFinalizedStatus(MsedclChangeOfNameApplication app) {
    final s = app.simplifiedStatus;
    return s == MsedclSimplifiedStatus.completed || s == MsedclSimplifiedStatus.rejected;
  }

  Future<void> _downloadPdf(MsedclChangeOfNameApplication app) async {
    if (_busyPdf) return;
    setState(() => _busyPdf = true);
    try {
      final bytes = await MsedclPdfService.generateCompleteApplicationPdf(app);
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'SIYA_ONE_ChangeOfName_${app.applicationNo}.pdf',
      );
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _printPdf(MsedclChangeOfNameApplication app) async {
    if (_busyPdf) return;
    setState(() => _busyPdf = true);
    try {
      final bytes = await MsedclPdfService.generateCompleteApplicationPdf(app);
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'SIYA_ONE_ChangeOfName_${app.applicationNo}.pdf',
      );
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _shareWhatsApp(MsedclChangeOfNameApplication app) async {
    final cleanPhone = app.newMobileNo.replaceAll(RegExp(r'\D'), '');
    final target = cleanPhone.length == 10 ? '91$cleanPhone' : cleanPhone;
    final firstDocUrl = app.uploadedDocuments.isNotEmpty
        ? (app.uploadedDocuments.first.fileUrl ?? '')
        : '';
    final msg = Uri.encodeComponent(
      'SIYA ONE — MSEDCL Change of Name\n'
      'App No: ${app.applicationNo}\n'
      'Customer: ${app.computedNewFullName}\n'
      'Consumer No: ${app.consumerNo}\n'
      'Village: ${app.village}\n'
      'Status: ${app.simplifiedStatus} (${app.status})'
      '${firstDocUrl.isNotEmpty ? '\nDocument: $firstDocUrl' : ''}',
    );
    final url = Uri.parse(
      target.isNotEmpty ? 'https://wa.me/$target?text=$msg' : 'https://wa.me/?text=$msg',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _previewPdf(MsedclChangeOfNameApplication app) async {
    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: SizedBox(
          width: 840,
          height: 680,
          child: Column(
            children: [
              AppBar(
                backgroundColor: const Color(0xFF0D2B6F),
                foregroundColor: Colors.white,
                title: Text('Change of Name PDF • ${app.applicationNo}'),
                automaticallyImplyLeading: false,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.print),
                    tooltip: 'Print',
                    onPressed: () => _printPdf(app),
                  ),
                  IconButton(
                    icon: const Icon(Icons.download),
                    tooltip: 'Download PDF',
                    onPressed: () => _downloadPdf(app),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Expanded(
                child: PdfPreview(
                  build: (_) => MsedclPdfService.generateCompleteApplicationPdf(app),
                  canChangeOrientation: false,
                  canChangePageFormat: false,
                  canDebug: false,
                  pdfFileName: 'SIYA_ONE_ChangeOfName_${app.applicationNo}.pdf',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _apps = List<MsedclChangeOfNameApplication>.from(widget.initialApplications);
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final list = await SubVendorPortalService.fetchSubVendorNameChangeApplications();
      if (mounted) {
        setState(() {
          _apps = list;
          _loading = false;
        });
      }
      widget.onUpdated();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _statusColor(String simplified) {
    switch (simplified) {
      case MsedclSimplifiedStatus.completed:
        return const Color(0xFF059669);
      case MsedclSimplifiedStatus.inProgress:
        return const Color(0xFF4F46E5);
      case MsedclSimplifiedStatus.rejected:
        return const Color(0xFFDC2626);
      default:
        return const Color(0xFFD97706);
    }
  }

  Future<void> _openNewApplicationForm() async {
    final custCtrl = TextEditingController();
    final oldCustCtrl = TextEditingController();
    final consCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final ageCtrl = TextEditingController(text: '35');
    final villageCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();
    final List<PlatformFile> pickedFiles = [];
    Uint8List? newSigBytes;
    Uint8List? oldSigBytes;
    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('New Change of Name Application'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: custCtrl,
                    decoration: const InputDecoration(
                      labelText: 'New Consumer / Customer Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: oldCustCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Old Consumer Name (Optional, if different)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: consCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Consumer Number *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: mobileCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Mobile Number *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: ageCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Age *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: villageCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Village *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Full Property Address *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: remarksCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Remarks (Optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: submitting
                              ? null
                              : () async {
                                  final res = await FilePicker.platform.pickFiles(
                                    type: FileType.custom,
                                    allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
                                    withData: true,
                                  );
                                  if (res != null && res.files.isNotEmpty && res.files.first.bytes != null) {
                                    final cleaned = CustomerSignatureHelper.removeSignatureBackground(res.files.first.bytes!);
                                    setModalState(() => newSigBytes = cleaned);
                                  }
                                },
                          icon: Icon(newSigBytes != null ? Icons.check_circle : Icons.draw, size: 15),
                          label: Text(newSigBytes != null ? 'Applicant Sig ✓' : 'Applicant Signature'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: submitting
                              ? null
                              : () async {
                                  final res = await FilePicker.platform.pickFiles(
                                    type: FileType.custom,
                                    allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
                                    withData: true,
                                  );
                                  if (res != null && res.files.isNotEmpty && res.files.first.bytes != null) {
                                    final cleaned = CustomerSignatureHelper.removeSignatureBackground(res.files.first.bytes!);
                                    setModalState(() => oldSigBytes = cleaned);
                                  }
                                },
                          icon: Icon(oldSigBytes != null ? Icons.check_circle : Icons.draw_outlined, size: 15),
                          label: Text(oldSigBytes != null ? 'Old Sig ✓' : 'Old Consumer Sig'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: submitting
                        ? null
                        : () async {
                            final res = await FilePicker.platform.pickFiles(
                              allowMultiple: true,
                              withData: true,
                              type: FileType.custom,
                              allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
                            );
                            if (res != null && res.files.isNotEmpty) {
                              setModalState(() => pickedFiles.addAll(res.files));
                            }
                          },
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      pickedFiles.isEmpty
                          ? 'Upload Documents (PDF / Images)'
                          : '${pickedFiles.length} file(s) selected — Add More',
                    ),
                  ),
                  if (pickedFiles.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: pickedFiles
                            .map((f) => Chip(
                                  label: Text(f.name, style: const TextStyle(fontSize: 11)),
                                  onDeleted: submitting
                                      ? null
                                      : () => setModalState(() => pickedFiles.remove(f)),
                                ))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      if (custCtrl.text.trim().isEmpty ||
                          consCtrl.text.trim().isEmpty ||
                          mobileCtrl.text.trim().isEmpty ||
                          villageCtrl.text.trim().isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('Please fill Customer Name, Consumer No, Mobile & Village.'),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }
                      setModalState(() => submitting = true);
                      try {
                        final uploaded = <MsedclDocumentItem>[];
                        for (final f in pickedFiles) {
                          final bytes = f.bytes;
                          if (bytes == null || bytes.isEmpty) continue;
                          final item =
                              await SubVendorPortalService.uploadNameChangeDocument(
                            consumerNo: consCtrl.text.trim(),
                            docType: MsedclDocumentType.otherSupportingDocs,
                            fileName: f.name,
                            bytes: bytes,
                          );
                          uploaded.add(item);
                        }
                        final now = DateTime.now();
                        final custName = custCtrl.text.trim();
                        final parts = custName.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
                        final newFirst = parts.isNotEmpty ? parts.first : custName;
                        final newFather = parts.length >= 3 ? parts.sublist(1, parts.length - 1).join(' ') : '';
                        final newSurname = parts.length >= 2 ? parts.last : '';
                        final oldName = oldCustCtrl.text.trim().isNotEmpty ? oldCustCtrl.text.trim() : custName;
                        final oldParts = oldName.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
                        final oldFirst = oldParts.isNotEmpty ? oldParts.first : oldName;
                        final oldFather = oldParts.length >= 3 ? oldParts.sublist(1, oldParts.length - 1).join(' ') : '';
                        final oldSurname = oldParts.length >= 2 ? oldParts.last : '';
                        final app = MsedclChangeOfNameApplication(
                          id: '',
                          applicationNo:
                              MsedclChangeOfNameService.generateNextApplicationNo(),
                          applicationDate: now,
                          village: villageCtrl.text.trim(),
                          remarks: remarksCtrl.text.trim(),
                          status: MsedclApplicationStatus.newEntry,
                          subVendorId: widget.vendor.id,
                          subVendorName: widget.vendor.name,
                          submittedBy: SupabaseService.currentUser?.id,
                          submittedRole: 'sub_vendor',
                          oldFirstName: oldFirst,
                          oldFatherOrHusbandName: oldFather,
                          oldSurname: oldSurname,
                          oldConsumerFullName: oldName,
                          consumerNo: consCtrl.text.trim(),
                          newFirstName: newFirst,
                          newFatherOrHusbandName: newFather,
                          newSurname: newSurname,
                          newConsumerFullName: custName,
                          newAge: int.tryParse(ageCtrl.text.trim()) ?? 35,
                          newMobileNo: mobileCtrl.text.trim(),
                          propertyAddress: addressCtrl.text.trim().isNotEmpty
                              ? addressCtrl.text.trim()
                              : villageCtrl.text.trim(),
                          documents: uploaded,
                          newConsumerSignatureBase64:
                              newSigBytes != null ? base64Encode(newSigBytes!) : null,
                          oldConsumerSignatureBase64:
                              oldSigBytes != null ? base64Encode(oldSigBytes!) : null,
                          createdAt: now,
                          updatedAt: now,
                        );
                        await MsedclChangeOfNameService.saveApplication(
                          app,
                          updatedBy: widget.vendor.name,
                          changeRemarks: 'Submitted via Sub Vendor Portal',
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _refresh();
                      } catch (e) {
                        setModalState(() => submitting = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red),
                          );
                        }
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Submit Application'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadCorrectedDocs(MsedclChangeOfNameApplication app) async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    if (res == null || res.files.isEmpty) return;

    setState(() => _loading = true);
    try {
      final additional = <MsedclDocumentItem>[];
      for (final f in res.files) {
        final bytes = f.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        final item = await SubVendorPortalService.uploadNameChangeDocument(
          consumerNo: app.consumerNo,
          docType: MsedclDocumentType.otherSupportingDocs,
          fileName: f.name,
          bytes: bytes,
        );
        additional.add(item);
      }
      final updatedDocs = List<MsedclDocumentItem>.from(app.documents)..addAll(additional);
      await SupabaseService.client
          .from('msedcl_name_change_applications')
          .update({
            'documents': updatedDocs.map((d) => d.toJson()).toList(),
            'status_history': [
              ...app.statusHistory.map((h) => h.toJson()),
              MsedclStatusHistoryEntry(
                status: app.status,
                timestamp: DateTime.now(),
                updatedBy: widget.vendor.name,
                remarks: 'Uploaded ${additional.length} corrected document(s)',
              ).toJson(),
            ],
          })
          .eq('id', app.id);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Uploaded ${additional.length} corrected file(s) for ${app.applicationNo}.'),
            backgroundColor: const Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final qLower = _search.trim().toLowerCase();
    final filtered = _apps.where((a) {
      if (_statusFilter != 'All' && a.simplifiedStatus != _statusFilter) {
        return false;
      }
      if (qLower.isEmpty) return true;
      return '${a.applicationNo} ${a.computedNewFullName} ${a.consumerNo} ${a.village} ${a.newMobileNo}'
          .toLowerCase()
          .contains(qLower);
    }).toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 920,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFF0D2B6F),
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.assignment_ind_outlined, color: Colors.white),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SIYA ONE — MSEDCL Change of Name',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'Submit applications, upload documents & track live status',
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _openNewApplicationForm,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('New Application'),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    onPressed: _refresh,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(
                children: [
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: 'Search customer name, consumer no, village...',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      'All',
                      ...MsedclSimplifiedStatus.all,
                    ].map((st) {
                      final selected = _statusFilter == st;
                      final count = st == 'All'
                          ? _apps.length
                          : _apps.where((a) => a.simplifiedStatus == st).length;
                      return ChoiceChip(
                        label: Text('$st ($count)'),
                        selected: selected,
                        onSelected: (_) => setState(() => _statusFilter = st),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'No Change of Name applications found.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(14),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final app = filtered[i];
                        final simp = app.simplifiedStatus;
                        final col = _statusColor(simp);
                        final docsWithFiles = app.uploadedDocuments;
                        return Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${app.computedNewFullName} • ${app.applicationNo}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Color(0xFF0D2B6F),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: col.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '$simp (${app.status})',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11.5,
                                          color: col,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 4,
                                  children: [
                                    Text('Consumer No: ${app.consumerNo}'),
                                    Text('Mobile: ${app.newMobileNo}'),
                                    Text('Village: ${app.village}'),
                                    Text('Date: ${_dateFmt.format(app.applicationDate)}'),
                                    Text('Files: ${docsWithFiles.length}'),
                                  ],
                                ),
                                if (app.officeRemarks.trim().isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFFBEB),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFFFDE68A)),
                                    ),
                                    child: Text(
                                      'Office Remarks: ${app.officeRemarks}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF92400E),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _busyPdf ? null : () => _previewPdf(app),
                                      icon: const Icon(Icons.visibility, size: 15),
                                      label: const Text('Preview PDF'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _busyPdf ? null : () => _downloadPdf(app),
                                      icon: const Icon(Icons.download, size: 15),
                                      label: const Text('Download PDF'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _busyPdf ? null : () => _printPdf(app),
                                      icon: const Icon(Icons.print, size: 15),
                                      label: const Text('Print'),
                                    ),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFF16A34A),
                                      ),
                                      onPressed: () => _shareWhatsApp(app),
                                      icon: const Icon(Icons.share, size: 15),
                                      label: const Text('WhatsApp'),
                                    ),
                                    if (!_isFinalizedStatus(app))
                                      OutlinedButton.icon(
                                        onPressed: () => _uploadCorrectedDocs(app),
                                        icon: const Icon(Icons.upload_file, size: 15),
                                        label: const Text('Upload Corrected Docs'),
                                      ),
                                    ...docsWithFiles.take(3).map(
                                          (d) => ActionChip(
                                            avatar: const Icon(Icons.attach_file, size: 14),
                                            label: Text(
                                              d.fileName ?? 'Document',
                                              style: const TextStyle(fontSize: 11),
                                            ),
                                            onPressed: () async {
                                              if (d.fileUrl != null && d.fileUrl!.isNotEmpty) {
                                                final resolved = await StorageUrlHelper.resolveSignedUrl(
                                                      SupabaseService.client,
                                                      rawUrl: d.fileUrl,
                                                    ) ??
                                                    d.fileUrl!;
                                                final u = Uri.tryParse(resolved);
                                                if (u != null && await canLaunchUrl(u)) {
                                                  await launchUrl(
                                                    u,
                                                    mode: LaunchMode.externalApplication,
                                                  );
                                                }
                                              }
                                            },
                                          ),
                                        ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
