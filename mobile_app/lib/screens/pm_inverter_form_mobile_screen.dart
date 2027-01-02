import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/site_gps_capture_service.dart';
import '../services/supabase_service.dart';
import 'pm_barcode_scanner_screen.dart';

/// Converts captured/picked image bytes to valid JPEG bytes cleanly.
Uint8List? _toJpegBytes(Uint8List rawBytes) {
  if (PmInverterEngine.isValidJpegBytes(rawBytes)) return rawBytes;
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 88));
}

class PmInverterFormMobileScreen extends StatefulWidget {
  final PmCompletedInstallationItem? initialCustomer;
  final List<PmCompletedInstallationItem> pendingCustomers;
  final List<String> initialManufacturers;
  final bool isAdmin;
  final bool requireSiteGps;

  const PmInverterFormMobileScreen({
    super.key,
    this.initialCustomer,
    this.pendingCustomers = const [],
    this.initialManufacturers = PmInverterManufacturer.defaultList,
    required this.isAdmin,
    this.requireSiteGps = false,
  });

  @override
  State<PmInverterFormMobileScreen> createState() =>
      _PmInverterFormMobileScreenState();
}

class _PmInverterFormMobileScreenState
    extends State<PmInverterFormMobileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _serialCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  PmCompletedInstallationItem? _selectedCustomer;
  late List<String> _manufacturers;
  String? _manufacturer;
  Uint8List? _newJpegBytes;
  String? _newFileName;
  String? _existingSignedUrl;
  String? _duplicateError;
  bool _isCheckingDup = false;
  bool _isSaving = false;
  bool _capturingGps = false;
  bool _didUpdateGps = false;

  PmInverterRepository get _repo => PmInverterRepository(SupabaseService.client);

  bool get _isEditing => widget.initialCustomer?.hasInverterDetails == true;
  bool get _isInverterLocked => _isEditing && !widget.isAdmin;

  @override
  void initState() {
    super.initState();
    _selectedCustomer = widget.initialCustomer;
    final inv = widget.initialCustomer?.inverterRecord;
    _manufacturers = PmInverterManufacturer.mergeOptions(
      widget.initialManufacturers,
      inv?.manufacturerName,
    );
    if (inv != null) {
      _manufacturer = inv.manufacturerName;
      _serialCtrl.text = inv.serialNumber;
      _remarksCtrl.text = inv.remarks ?? '';
      _loadExistingPhoto(inv);
    }
    _refreshManufacturers();
  }

  Future<void> _refreshManufacturers() async {
    try {
      final list = await _repo.fetchManufacturers();
      if (mounted) {
        setState(() {
          _manufacturers = PmInverterManufacturer.mergeOptions(list, _manufacturer);
        });
      }
    } catch (_) {}
  }

  Future<void> _openAddCompanyDialog() async {
    final ctrl = TextEditingController();
    final addedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Company'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Manufacturer Company Name *',
            hintText: 'e.g. Growatt, Luminous, Deye',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final val = ctrl.text.trim();
              if (val.length >= 2) Navigator.pop(ctx, val);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (addedName == null || addedName.trim().isEmpty) return;

    String resolved = addedName.trim();
    try {
      resolved = await _repo.addManufacturer(resolved);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _manufacturers = PmInverterManufacturer.mergeOptions(_manufacturers, resolved);
      _manufacturer = resolved;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Company "$resolved" selected.'),
        backgroundColor: Colors.green,
      ),
    );
  }

  @override
  void dispose() {
    _serialCtrl.dispose();
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingPhoto(PmInverterRecord inv) async {
    try {
      final url = await _repo.resolvePhotoSignedUrl(inv);
      if (mounted && url != null && url.isNotEmpty) {
        setState(() => _existingSignedUrl = url);
      }
    } catch (_) {}
  }

  Future<void> _pickCustomerSheet() async {
    if (widget.pendingCustomers.isEmpty) return;
    final searchCtrl = TextEditingController();
    final picked = await showModalBottomSheet<PmCompletedInstallationItem>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final filtered = PmInverterEngine.searchItems(
            widget.pendingCustomers,
            searchCtrl.text,
          );
          return DraggableScrollableSheet(
            initialChildSize: 0.78,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            expand: false,
            builder: (_, scrollCtrl) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search Customer Name / Consumer No / Village...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scrollCtrl,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final c = filtered[i];
                      return ListTile(
                        title: Text(
                          c.customerName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Consumer: ${c.normalizedConsumerNo} • Village: ${c.displayVillage}'
                          '${c.mobile.trim().isNotEmpty ? "\nMobile: ${c.mobile.trim()}" : ""}',
                        ),
                        trailing: c.systemCapacity.isNotEmpty
                            ? Chip(label: Text(c.systemCapacity))
                            : null,
                        onTap: () => Navigator.pop(ctx, c),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (picked != null && mounted) {
      setState(() {
        _selectedCustomer = picked;
        _duplicateError = null;
      });
    }
  }

  Future<void> _scanBarcodeOrQr() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PmBarcodeScannerScreen()),
    );
    if (scanned == null || scanned.trim().isEmpty) return;
    setState(() {
      _serialCtrl.text = scanned.trim();
      _duplicateError = null;
    });
    await _checkDuplicate();
  }

  Future<void> _captureOrPickJpeg(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (file == null) return;
      final rawBytes = await file.readAsBytes();
      final jpegBytes = _toJpegBytes(rawBytes);
      if (jpegBytes == null || !PmInverterEngine.isValidJpegBytes(jpegBytes)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invalid photo format. Please capture or upload a JPEG photo.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      if (jpegBytes.length > PmInverterEngine.maxPhotoBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('JPEG photo exceeds 15 MB limit.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      final baseName = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      setState(() {
        _newJpegBytes = jpegBytes;
        _newFileName = '${baseName.isNotEmpty ? baseName : "inverter_serial"}.jpg';
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo capture error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<bool> _checkDuplicate() async {
    final serial = _serialCtrl.text.trim();
    if (PmInverterEngine.normalizeSerial(serial).length < 3) {
      setState(() => _duplicateError = null);
      return false;
    }
    setState(() => _isCheckingDup = true);
    try {
      final res = await _repo.checkDuplicateSerial(
        serial,
        excludeCustomerId: _selectedCustomer?.customerId,
        isAdminFallback: widget.isAdmin,
      );
      if (mounted) {
        setState(() {
          _isCheckingDup = false;
          _duplicateError = res.exists
              ? res.buildDuplicateMessage(isAdmin: widget.isAdmin)
              : null;
        });
      }
      return res.exists;
    } catch (_) {
      if (mounted) setState(() => _isCheckingDup = false);
      return false;
    }
  }

  void _showZoomPreview() {
    if (_newJpegBytes == null && _existingSignedUrl == null) return;
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        child: InteractiveViewer(
          child: _newJpegBytes != null
              ? Image.memory(_newJpegBytes!, fit: BoxFit.contain)
              : Image.network(_existingSignedUrl!, fit: BoxFit.contain),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final cust = _selectedCustomer;
    if (_isInverterLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Inverter Data is already uploaded and locked. Ask Admin to delete if invalid.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    if (widget.requireSiteGps && cust != null && !cust.hasSiteGps) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Site GPS Location is compulsory. Please tap "Add GPS" first.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final validationErr = PmInverterEngine.validateSubmission(
      customerId: cust?.customerId,
      manufacturerName: _manufacturer,
      serialNumber: _serialCtrl.text.trim(),
      newPhotoBytes: _newJpegBytes,
      newPhotoFileName: _newFileName,
      existingPhotoStoragePath: cust?.inverterRecord?.photoStoragePath,
    );
    if (validationErr != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(validationErr), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await _repo.saveInverterRecord(
        customer: cust!,
        manufacturerName: _manufacturer!,
        serialNumber: _serialCtrl.text.trim(),
        isAdmin: widget.isAdmin,
        newJpegBytes: _newJpegBytes,
        newFileName: _newFileName,
        remarks: _remarksCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing
                  ? 'Inverter details updated for ${cust.customerName}.'
                  : 'Inverter details uploaded for ${cust.customerName}.',
            ),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      if (mounted) {
        if (msg.toLowerCase().contains('duplicate')) {
          setState(() => _duplicateError = msg);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openUrl(String url, String fallbackError) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(fallbackError), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _callCustomer(String mobile) async {
    final dialUrl = SiteGpsHelper.buildPhoneDialUrl(mobile);
    if (dialUrl == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Valid customer mobile number is not available.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }
    await _openUrl(dialUrl, 'Unable to open phone dialer.');
  }

  Future<void> _captureAndSaveGps() async {
    final cust = _selectedCustomer;
    if (cust == null || _capturingGps || _isSaving) return;
    setState(() => _capturingGps = true);
    try {
      final res = await SiteGpsCaptureService.captureLiveGps();
      if (!mounted) return;
      await _repo.saveCustomerSiteGps(
        customerId: cust.customerId,
        latitude: res.latitude,
        longitude: res.longitude,
        accuracyMeters: res.accuracyMeters,
        source: 'gps',
      );
      if (!mounted) return;
      setState(() {
        _didUpdateGps = true;
        _selectedCustomer = cust.copyWith(
          siteLatitude: res.latitude,
          siteLongitude: res.longitude,
          siteGpsAccuracyMeters: res.accuracyMeters,
          siteGpsSource: 'gps',
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'GPS saved: ${SiteGpsHelper.formatCoordinates(res.latitude, res.longitude)}',
          ),
          backgroundColor: const Color(0xFF059669),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('GPS save failed: ${e.toString().replaceAll("Exception: ", "")}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _capturingGps = false);
    }
  }

  Future<void> _shareCustomerGps() async {
    final cust = _selectedCustomer;
    if (cust == null || !cust.hasSiteGps) return;
    final msg = SiteGpsHelper.buildShareLocationMessage(
      customerName: cust.customerName,
      consumerNo: cust.normalizedConsumerNo,
      mobile: cust.mobile,
      village: cust.displayVillage,
      address: cust.address,
      latitude: cust.siteLatitude!,
      longitude: cust.siteLongitude!,
    );
    await SharePlus.instance.share(
      ShareParams(
        text: msg,
        subject: 'SIYA ONE Site Location - ${cust.customerName}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mfgOptions = PmInverterManufacturer.dropdownOptions(_manufacturer, _manufacturers);
    final cust = _selectedCustomer;
    final custMobile = cust?.mobile.trim() ?? '';
    final dialUrl = SiteGpsHelper.buildPhoneDialUrl(custMobile);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_didUpdateGps);
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Inverter Details' : 'Upload Inverter Data'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 1. Customer Selection + Mobile Call Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: cs.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: widget.initialCustomer == null ? _pickCustomerSheet : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: Color(0xFFE6FFFA),
                            child: Icon(Icons.person_outline, color: Color(0xFF0F766E)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cust?.customerName ?? 'Select Completed Customer *',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  cust != null
                                      ? 'Consumer No: ${cust.normalizedConsumerNo} • Village: ${cust.displayVillage}'
                                      : 'Tap to choose from completed PM Surya Ghar installations',
                                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          if (widget.initialCustomer == null)
                            const Icon(Icons.search_rounded),
                        ],
                      ),
                    ),
                    if (cust != null && custMobile.isNotEmpty) ...[
                      const Divider(height: 16),
                      Row(
                        children: [
                          Icon(Icons.phone_outlined, size: 16, color: cs.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Mobile: $custMobile',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (dialUrl != null)
                            FilledButton.tonalIcon(
                              onPressed: () => _callCustomer(custMobile),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFECFDF5),
                                foregroundColor: const Color(0xFF059669),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.call_rounded, size: 16),
                              label: const Text('Call Customer'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (cust != null) ...[
              const SizedBox(height: 12),
              // 1B. Add / Update Site GPS Location Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cust.hasSiteGps
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: cust.hasSiteGps
                        ? const Color(0xFF6EE7B7)
                        : const Color(0xFFFCD34D),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          cust.hasSiteGps
                              ? Icons.location_on_rounded
                              : Icons.add_location_alt_outlined,
                          size: 18,
                          color: cust.hasSiteGps
                              ? const Color(0xFF059669)
                              : const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            cust.hasSiteGps
                                ? 'Site GPS Saved'
                                : (widget.requireSiteGps
                                    ? 'Site GPS Location * (Compulsory)'
                                    : 'Site GPS Location (Optional)'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: cust.hasSiteGps
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (cust.hasSiteGps) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${SiteGpsHelper.formatCoordinates(cust.siteLatitude!, cust.siteLongitude!)} '
                        '(${SiteGpsHelper.accuracyQualityLabel(cust.siteGpsAccuracyMeters, source: cust.siteGpsSource)})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF065F46),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _capturingGps ? null : _captureAndSaveGps,
                          icon: _capturingGps
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.my_location_rounded, size: 16),
                          label: Text(
                            _capturingGps
                                ? 'Capturing GPS...'
                                : (cust.hasSiteGps ? 'Update GPS' : 'Add GPS'),
                          ),
                        ),
                        if (cust.hasSiteGps) ...[
                          OutlinedButton.icon(
                            onPressed: () => _openUrl(
                              cust.googleMapsNavigateUrl!,
                              'Unable to launch Google Maps.',
                            ),
                            icon: const Icon(Icons.directions_rounded, size: 16),
                            label: const Text('Navigate'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _shareCustomerGps,
                            icon: const Icon(Icons.share_rounded, size: 16),
                            label: const Text('Share'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),

            // 2. Manufacturer Name Dropdown + Add Company Option
            if (_isInverterLocked) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF6EE7B7)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.lock_outline_rounded, color: Color(0xFF065F46), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Inverter Data Uploaded & Locked. Only Admin can delete an invalid serial number. You can still Add/Update GPS and Call Customer above.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: mfgOptions.contains(_manufacturer) ? _manufacturer : null,
                    decoration: const InputDecoration(
                      labelText: 'Manufacturer Name *',
                      prefixIcon: Icon(Icons.factory_outlined),
                      border: OutlineInputBorder(),
                    ),
                    items: mfgOptions
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: _isInverterLocked
                        ? null
                        : (v) => setState(() => _manufacturer = v),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Manufacturer Name is required' : null,
                  ),
                ),
                if (!_isInverterLocked) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 56,
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _openAddCompanyDialog,
                      icon: const Icon(Icons.add_business_outlined, size: 18),
                      label: const Text('Add'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),

            // 3. Barcode / QR Scanner + Manual Serial Input
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _serialCtrl,
                    readOnly: _isInverterLocked,
                    enabled: !_isInverterLocked,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Inverter Serial Number *',
                      hintText: 'Scan barcode or type manually',
                      prefixIcon: const Icon(Icons.numbers_rounded),
                      border: const OutlineInputBorder(),
                      suffixIcon: _isInverterLocked
                          ? const Icon(Icons.lock_outline_rounded, color: Color(0xFF059669))
                          : (_isCheckingDup
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Verify duplicate',
                                  onPressed: _checkDuplicate,
                                  icon: const Icon(Icons.verified_outlined),
                                )),
                    ),
                    onChanged: _isInverterLocked
                        ? null
                        : (_) {
                            if (_duplicateError != null) {
                              setState(() => _duplicateError = null);
                            }
                          },
                    onEditingComplete: _isInverterLocked ? null : _checkDuplicate,
                    validator: (v) {
                      if (PmInverterEngine.normalizeSerial(v ?? '').length < 3) {
                        return 'Serial number is required';
                      }
                      return null;
                    },
                  ),
                ),
                if (!_isInverterLocked) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 56,
                    child: FilledButton.icon(
                      onPressed: _isSaving ? null : _scanBarcodeOrQr,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                      ),
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('Scan'),
                    ),
                  ),
                ],
              ],
            ),

            if (_duplicateError != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade300),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _duplicateError!,
                        style: TextStyle(
                          color: Colors.red.shade900,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),

            // 4. Camera Capture / JPEG Upload + Preview
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isInverterLocked
                        ? 'Inverter Serial Number Photo (JPEG — Locked)'
                        : 'Inverter Serial Number Photo (JPEG) *',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  if (!_isInverterLocked) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _isSaving
                                ? null
                                : () => _captureOrPickJpeg(ImageSource.camera),
                            icon: const Icon(Icons.camera_alt_rounded, size: 18),
                            label: Text(_isEditing ? 'Replace Camera' : 'Camera Photo'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isSaving
                                ? null
                                : () => _captureOrPickJpeg(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined, size: 18),
                            label: Text(_isEditing ? 'Replace JPEG' : 'Upload JPEG'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (_newJpegBytes != null) ...[
                    GestureDetector(
                      onTap: _showZoomPreview,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          _newJpegBytes!,
                          height: 200,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'JPEG Preview (Tap to zoom): ${_newFileName ?? "photo.jpg"} (${(_newJpegBytes!.length / 1024).toStringAsFixed(0)} KB)',
                      style: TextStyle(fontSize: 11.5, color: Colors.green.shade800),
                    ),
                  ] else if (_existingSignedUrl != null) ...[
                    GestureDetector(
                      onTap: _showZoomPreview,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          _existingSignedUrl!,
                          height: 200,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('Unable to load existing photo preview.'),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Saved photo (Tap to zoom): ${_selectedCustomer?.inverterRecord?.photoFileName ?? "photo.jpg"}',
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  ] else
                    Text(
                      'Capture a clear JPEG photo of the inverter serial number sticker.',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: _remarksCtrl,
              readOnly: _isInverterLocked,
              enabled: !_isInverterLocked,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Remarks (Optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 22),

            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: (_isSaving || _isInverterLocked) ? null : _submit,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _isInverterLocked
                            ? Icons.lock_outline_rounded
                            : Icons.cloud_upload_rounded,
                      ),
                label: Text(
                  _isInverterLocked
                      ? 'Inverter Data Uploaded & Locked'
                      : (_isSaving
                          ? 'Saving...'
                          : (_isEditing ? 'Update Inverter Data' : 'Submit Inverter Data')),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
