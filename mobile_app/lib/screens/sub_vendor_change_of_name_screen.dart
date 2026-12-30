import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/customer_signature_helper.dart';
import '../services/msedcl_change_of_name_service.dart';
import '../services/msedcl_pdf_service.dart';
import '../services/supabase_service.dart';

/// MSEDCL Change of Name Screen for Sub Vendor Login on Android.
class SubVendorChangeOfNameScreen extends StatefulWidget {
  final SubVendor vendor;
  final List<MsedclChangeOfNameApplication>? initialApplications;

  const SubVendorChangeOfNameScreen({
    super.key,
    required this.vendor,
    this.initialApplications,
  });

  @override
  State<SubVendorChangeOfNameScreen> createState() =>
      _SubVendorChangeOfNameScreenState();
}

class _SubVendorChangeOfNameScreenState
    extends State<SubVendorChangeOfNameScreen> {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  static const Color _red = Color(0xFFDC2626);

  List<MsedclChangeOfNameApplication> _apps = [];
  bool _loading = true;
  String? _error;
  String _statusFilter = 'All';
  String _search = '';
  bool _busyPdf = false;
  RealtimeChannel? _rtChannel;
  final _dateFmt = DateFormat('dd-MM-yyyy');

  bool _isFinalizedStatus(MsedclChangeOfNameApplication app) {
    final s = app.simplifiedStatus;
    return s == MsedclSimplifiedStatus.completed || s == MsedclSimplifiedStatus.rejected;
  }

  Future<File> _savePdfTemp(MsedclChangeOfNameApplication app, Uint8List bytes) async {
    final dir = await getTemporaryDirectory();
    final safeNo = app.applicationNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/SIYA_ONE_ChangeOfName_$safeNo.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> _downloadPdfToDevice(MsedclChangeOfNameApplication app, {Uint8List? prebuiltBytes}) async {
    if (_busyPdf) return;
    setState(() => _busyPdf = true);
    try {
      final bytes = prebuiltBytes ?? await MsedclPdfService.generateCompleteApplicationPdf(app);
      final safeNo = app.applicationNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final fileName = 'SIYA_ONE_ChangeOfName_$safeNo.pdf';
      File? savedFile;
      final publicDownloadDir = Directory('/storage/emulated/0/Download');
      if (await publicDownloadDir.exists()) {
        try {
          savedFile = File('${publicDownloadDir.path}/$fileName');
          await savedFile.writeAsBytes(bytes, flush: true);
        } catch (_) {
          savedFile = null;
        }
      }
      if (savedFile == null) {
        final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
        savedFile = File('${dir.path}/$fileName');
        await savedFile.writeAsBytes(bytes, flush: true);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF saved: ${savedFile.path}'), backgroundColor: _green),
        );
      }
      await OpenFilex.open(savedFile.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _printPdf(MsedclChangeOfNameApplication app, {Uint8List? prebuiltBytes}) async {
    if (_busyPdf) return;
    setState(() => _busyPdf = true);
    try {
      final bytes = prebuiltBytes ?? await MsedclPdfService.generateCompleteApplicationPdf(app);
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'SIYA_ONE_ChangeOfName_${app.applicationNo}.pdf',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _sharePdfWhatsApp(MsedclChangeOfNameApplication app, {Uint8List? prebuiltBytes}) async {
    if (_busyPdf) return;
    setState(() => _busyPdf = true);
    try {
      final bytes = prebuiltBytes ?? await MsedclPdfService.generateCompleteApplicationPdf(app);
      final file = await _savePdfTemp(app, bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf', name: 'ChangeOfName_${app.applicationNo}.pdf')],
        subject: 'SIYA ONE MSEDCL Change of Name — ${app.computedNewFullName}',
        text: 'SIYA ONE — MSEDCL Change of Name Application (${app.applicationNo})\nCustomer: ${app.computedNewFullName}\nConsumer No: ${app.consumerNo}\nVillage: ${app.village}',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _previewPdf(MsedclChangeOfNameApplication app) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            title: Text(
              'PDF Preview • ${app.applicationNo}',
              style: const TextStyle(fontSize: 15),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.download),
                tooltip: 'Download PDF',
                onPressed: () => _downloadPdfToDevice(app),
              ),
              IconButton(
                icon: const Icon(Icons.print),
                tooltip: 'Print',
                onPressed: () => _printPdf(app),
              ),
              IconButton(
                icon: const Icon(Icons.share),
                tooltip: 'Share PDF (WhatsApp)',
                onPressed: () => _sharePdfWhatsApp(app),
              ),
            ],
          ),
          body: PdfPreview(
            build: (_) => MsedclPdfService.generateCompleteApplicationPdf(app),
            canChangeOrientation: false,
            canChangePageFormat: false,
            canDebug: false,
            allowSharing: false,
            allowPrinting: false,
            pdfFileName: 'SIYA_ONE_ChangeOfName_${app.applicationNo}.pdf',
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialApplications != null) {
      _apps = List<MsedclChangeOfNameApplication>.from(
        widget.initialApplications!,
      );
      _loading = false;
    } else {
      _loadApplications();
    }
    _subscribeRealtime();
  }

  @override
  void dispose() {
    final ch = _rtChannel;
    if (ch != null) {
      try {
        SupabaseService.client.removeChannel(ch);
      } catch (_) {}
    }
    super.dispose();
  }

  void _subscribeRealtime() {
    try {
      final client = SupabaseService.client;
      _rtChannel = client
          .channel('sv_name_change_${widget.vendor.id}')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'msedcl_name_change_applications',
            callback: (_) => _loadApplications(silent: true),
          )
          .subscribe();
    } catch (_) {}
  }

  Future<void> _loadApplications({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final list = await MobileMsedclChangeOfNameService.fetchApplications(
        subVendorId: widget.vendor.id,
      );
      if (mounted) {
        setState(() {
          _apps = list;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Color _statusColor(String simplified) {
    switch (simplified) {
      case MsedclSimplifiedStatus.completed:
        return _green;
      case MsedclSimplifiedStatus.inProgress:
        return const Color(0xFF4F46E5);
      case MsedclSimplifiedStatus.rejected:
        return _red;
      default:
        return _amber;
    }
  }

  Future<List<PlatformFile>> _pickMultiFiles() async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    return res?.files ?? const [];
  }

  Future<Uint8List?> _readFileBytes(PlatformFile f) async {
    if (f.bytes != null && f.bytes!.isNotEmpty) return f.bytes!;
    if (f.path != null && f.path!.isNotEmpty) {
      return await File(f.path!).readAsBytes();
    }
    return null;
  }

  Future<void> _openNewApplicationSheet() async {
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

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'New Change of Name Application',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _navy,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: custCtrl,
                  decoration: const InputDecoration(
                    labelText: 'New Consumer / Customer Name *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: oldCustCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Old Consumer Name (Optional, if different)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: consCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Consumer Number *',
                    border: OutlineInputBorder(),
                    isDense: true,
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
                          isDense: true,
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
                          isDense: true,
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
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Full Property Address *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: remarksCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Remarks (Optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                // Signatures Upload Section
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Customer Signatures (Optional — embedded in PDF)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _navy),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: submitting
                                      ? null
                                      : () async {
                                          final res = await FilePicker.platform.pickFiles(
                                            type: FileType.custom,
                                            allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
                                            withData: true,
                                          );
                                          if (res != null && res.files.isNotEmpty) {
                                            final raw = await _readFileBytes(res.files.first);
                                            if (raw != null && raw.isNotEmpty) {
                                              final cleaned = CustomerSignatureHelper.removeSignatureBackground(raw);
                                              setSheetState(() => newSigBytes = cleaned);
                                            }
                                          }
                                        },
                                  icon: Icon(newSigBytes != null ? Icons.check_circle : Icons.draw, size: 15),
                                  label: Text(
                                    newSigBytes != null ? 'Applicant Sig ✓' : 'Applicant Signature',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                                if (newSigBytes != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Stack(
                                      alignment: Alignment.topRight,
                                      children: [
                                        Container(
                                          height: 44,
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: Colors.blue.shade200),
                                          ),
                                          child: Image.memory(newSigBytes!, fit: BoxFit.contain),
                                        ),
                                        InkWell(
                                          onTap: () => setSheetState(() => newSigBytes = null),
                                          child: const Icon(Icons.close, size: 16, color: _red),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: submitting
                                      ? null
                                      : () async {
                                          final res = await FilePicker.platform.pickFiles(
                                            type: FileType.custom,
                                            allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
                                            withData: true,
                                          );
                                          if (res != null && res.files.isNotEmpty) {
                                            final raw = await _readFileBytes(res.files.first);
                                            if (raw != null && raw.isNotEmpty) {
                                              final cleaned = CustomerSignatureHelper.removeSignatureBackground(raw);
                                              setSheetState(() => oldSigBytes = cleaned);
                                            }
                                          }
                                        },
                                  icon: Icon(oldSigBytes != null ? Icons.check_circle : Icons.draw_outlined, size: 15),
                                  label: Text(
                                    oldSigBytes != null ? 'Old Consumer Sig ✓' : 'Old Signature',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                                if (oldSigBytes != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Stack(
                                      alignment: Alignment.topRight,
                                      children: [
                                        Container(
                                          height: 44,
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: Colors.blue.shade200),
                                          ),
                                          child: Image.memory(oldSigBytes!, fit: BoxFit.contain),
                                        ),
                                        InkWell(
                                          onTap: () => setSheetState(() => oldSigBytes = null),
                                          child: const Icon(Icons.close, size: 16, color: _red),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          final files = await _pickMultiFiles();
                          if (files.isNotEmpty) {
                            setSheetState(() => pickedFiles.addAll(files));
                          }
                        },
                  icon: const Icon(Icons.upload_file),
                  label: Text(
                    pickedFiles.isEmpty
                        ? 'Select Multiple PDF / Image Files'
                        : '${pickedFiles.length} file(s) selected • Add More',
                  ),
                ),
                if (pickedFiles.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: pickedFiles
                        .map(
                          (f) => Chip(
                            label: Text(f.name,
                                style: const TextStyle(fontSize: 11)),
                            onDeleted: submitting
                                ? null
                                : () => setSheetState(
                                    () => pickedFiles.remove(f)),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _navy),
                  onPressed: submitting
                      ? null
                      : () async {
                          if (custCtrl.text.trim().isEmpty ||
                              consCtrl.text.trim().isEmpty ||
                              mobileCtrl.text.trim().isEmpty ||
                              villageCtrl.text.trim().isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'Please fill Customer Name, Consumer No, Mobile & Village.'),
                                backgroundColor: _red,
                              ),
                            );
                            return;
                          }
                          setSheetState(() => submitting = true);
                          try {
                            final docs = <MsedclDocumentItem>[];
                            for (final f in pickedFiles) {
                              final bytes = await _readFileBytes(f);
                              if (bytes == null || bytes.isEmpty) continue;
                              docs.add(
                                await MobileMsedclChangeOfNameService
                                    .uploadDocumentFile(
                                  consumerNo: consCtrl.text.trim(),
                                  docType:
                                      MsedclDocumentType.otherSupportingDocs,
                                  fileName: f.name,
                                  bytes: bytes,
                                ),
                              );
                            }
                            await MobileMsedclChangeOfNameService
                                .submitSubVendorApplication(
                              subVendorId: widget.vendor.id,
                              subVendorName: widget.vendor.name,
                              customerName: custCtrl.text.trim(),
                              oldConsumerName: oldCustCtrl.text.trim(),
                              consumerNo: consCtrl.text.trim(),
                              mobileNo: mobileCtrl.text.trim(),
                              newAge: int.tryParse(ageCtrl.text.trim()) ?? 35,
                              propertyAddress: addressCtrl.text.trim().isNotEmpty
                                  ? addressCtrl.text.trim()
                                  : villageCtrl.text.trim(),
                              village: villageCtrl.text.trim(),
                              remarks: remarksCtrl.text.trim(),
                              newConsumerSignatureBase64:
                                  newSigBytes != null ? base64Encode(newSigBytes!) : null,
                              oldConsumerSignatureBase64:
                                  oldSigBytes != null ? base64Encode(oldSigBytes!) : null,
                              documents: docs,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            await _loadApplications(silent: false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Change of Name application submitted to Office.'),
                                  backgroundColor: _green,
                                ),
                              );
                            }
                          } catch (e) {
                            setSheetState(() => submitting = false);
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                    content: Text('Failed: $e'),
                                    backgroundColor: _red),
                              );
                            }
                          }
                        },
                  child: submitting
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Submit Application'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _uploadCorrectedDocuments(
    MsedclChangeOfNameApplication app,
  ) async {
    final files = await _pickMultiFiles();
    if (files.isEmpty) return;

    setState(() => _loading = true);
    try {
      final added = <MsedclDocumentItem>[];
      for (final f in files) {
        final bytes = await _readFileBytes(f);
        if (bytes == null || bytes.isEmpty) continue;
        added.add(
          await MobileMsedclChangeOfNameService.uploadDocumentFile(
            consumerNo: app.consumerNo,
            docType: MsedclDocumentType.otherSupportingDocs,
            fileName: f.name,
            bytes: bytes,
          ),
        );
      }
      await MobileMsedclChangeOfNameService.uploadCorrectedDocuments(
        existing: app,
        additionalDocs: added,
        subVendorName: widget.vendor.name,
      );
      await _loadApplications(silent: false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Uploaded ${added.length} corrected document(s) for ${app.applicationNo}.',
            ),
            backgroundColor: _green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e'), backgroundColor: _red),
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

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SIYA ONE — Change of Name',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
            ),
            Text(
              'MSEDCL Applications • Docs & Live Status',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => _loadApplications(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _amber,
        foregroundColor: Colors.white,
        onPressed: _openNewApplicationSheet,
        icon: const Icon(Icons.add),
        label: const Text('New Application'),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: 'Search customer name, consumer no, village...',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      'All',
                      ...MsedclSimplifiedStatus.all,
                    ].map((st) {
                      final count = st == 'All'
                          ? _apps.length
                          : _apps.where((a) => a.simplifiedStatus == st).length;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('$st ($count)'),
                          selected: _statusFilter == st,
                          onSelected: (_) => setState(() => _statusFilter = st),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _error != null && _apps.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, style: const TextStyle(color: _red)),
                          const SizedBox(height: 10),
                          OutlinedButton(
                            onPressed: () => _loadApplications(),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadApplications,
                    child: filtered.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 80),
                              Icon(Icons.assignment_ind_outlined,
                                  size: 48, color: Colors.grey),
                              SizedBox(height: 10),
                              Center(
                                child: Text(
                                  'No Change of Name applications yet.\nTap "+ New Application" to add one.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final app = filtered[i];
                              final simp = app.simplifiedStatus;
                              final col = _statusColor(simp);
                              final files = app.uploadedDocuments;
                              return Card(
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side:
                                      const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              app.computedNewFullName,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14.5,
                                                color: _navy,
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
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              simp,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5,
                                                color: col,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${app.applicationNo} • ${app.status} • ${_dateFmt.format(app.applicationDate)}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Consumer No: ${app.consumerNo} • Mobile: ${app.newMobileNo} • Village: ${app.village}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                      if (app.officeRemarks
                                          .trim()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFFBEB),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                                color: const Color(0xFFFDE68A)),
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
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: _busyPdf ? null : () => _previewPdf(app),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            icon: const Icon(Icons.visibility, size: 15),
                                            label: const Text('Preview PDF', style: TextStyle(fontSize: 12)),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: _busyPdf ? null : () => _downloadPdfToDevice(app),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            icon: const Icon(Icons.download, size: 15),
                                            label: const Text('Download', style: TextStyle(fontSize: 12)),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: _busyPdf ? null : () => _printPdf(app),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            icon: const Icon(Icons.print, size: 15),
                                            label: const Text('Print', style: TextStyle(fontSize: 12)),
                                          ),
                                          FilledButton.icon(
                                            onPressed: _busyPdf ? null : () => _sharePdfWhatsApp(app),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: const Color(0xFF16A34A),
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            icon: const Icon(Icons.share, size: 15),
                                            label: const Text('WhatsApp PDF', style: TextStyle(fontSize: 12)),
                                          ),
                                          if (!_isFinalizedStatus(app))
                                            OutlinedButton.icon(
                                              onPressed: () =>
                                                  _uploadCorrectedDocuments(app),
                                              style: OutlinedButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                minimumSize: Size.zero,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                              icon: const Icon(Icons.upload_file,
                                                  size: 15),
                                              label: const Text(
                                                  'Upload Corrected Docs',
                                                  style: TextStyle(fontSize: 12)),
                                            ),
                                          ...files.take(4).map(
                                                (d) => ActionChip(
                                                  avatar: const Icon(
                                                      Icons.attach_file,
                                                      size: 14),
                                                  label: Text(
                                                    d.fileName ?? 'Document',
                                                    style: const TextStyle(
                                                        fontSize: 11),
                                                  ),
                                                  onPressed: () async {
                                                    if (d.fileUrl != null &&
                                                        d.fileUrl!.isNotEmpty) {
                                                      final resolved = await StorageUrlHelper.resolveSignedUrl(
                                                            SupabaseService.client,
                                                            rawUrl: d.fileUrl,
                                                          ) ??
                                                          d.fileUrl!;
                                                      final u = Uri.tryParse(
                                                          resolved);
                                                      if (u != null &&
                                                          await canLaunchUrl(
                                                              u)) {
                                                        await launchUrl(
                                                          u,
                                                          mode: LaunchMode
                                                              .externalApplication,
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
          ),
        ],
      ),
    );
  }
}
