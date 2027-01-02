import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:siya_shared/siya_shared.dart';
import '../services/supabase_service.dart';

/// Ensures any picked image bytes (JPEG/PNG/WebP) are converted to valid JPEG bytes.
Uint8List? normalizeToJpegBytes(Uint8List rawBytes, String fileName) {
  if (PmInverterEngine.isValidJpegBytes(rawBytes)) {
    return rawBytes;
  }
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 88));
}

class PmInverterFormDialog extends StatefulWidget {
  final PmCompletedInstallationItem? initialCustomer;
  final List<PmCompletedInstallationItem> availableCustomers;
  final List<String> initialManufacturers;
  final bool isAdmin;
  final VoidCallback onSaved;

  const PmInverterFormDialog({
    super.key,
    this.initialCustomer,
    required this.availableCustomers,
    this.initialManufacturers = PmInverterManufacturer.defaultList,
    required this.isAdmin,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    PmCompletedInstallationItem? customer,
    required List<PmCompletedInstallationItem> availableCustomers,
    List<String> initialManufacturers = PmInverterManufacturer.defaultList,
    required bool isAdmin,
    required VoidCallback onSaved,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PmInverterFormDialog(
        initialCustomer: customer,
        availableCustomers: availableCustomers,
        initialManufacturers: initialManufacturers,
        isAdmin: isAdmin,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<PmInverterFormDialog> createState() => _PmInverterFormDialogState();
}

class _PmInverterFormDialogState extends State<PmInverterFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _serialCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();

  PmCompletedInstallationItem? _selectedCustomer;
  late List<String> _manufacturers;
  String? _manufacturer;
  Uint8List? _newJpegBytes;
  String? _newFileName;
  String? _existingSignedUrl;
  String? _duplicateError;
  bool _isCheckingDup = false;
  bool _isSaving = false;

  PmInverterRepository get _repo => PmInverterRepository(SupabaseService.client);

  bool get _isEditing => widget.initialCustomer?.hasInverterDetails == true;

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

  Future<void> _openAddManufacturerDialog() async {
    final ctrl = TextEditingController();
    final addedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Inverter Manufacturer Company'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Company Name *',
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
            child: const Text('Add Company'),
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

  Future<void> _pickJpegPhoto() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final picked = res.files.first;
    final rawBytes = picked.bytes;
    if (rawBytes == null || rawBytes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not read the selected image file.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    final jpegBytes = normalizeToJpegBytes(rawBytes, picked.name);
    if (jpegBytes == null || !PmInverterEngine.isValidJpegBytes(jpegBytes)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please select a valid JPEG photo (.jpg / .jpeg).'),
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
            content: Text('Photo exceeds 15 MB limit. Choose a smaller JPEG.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    final base = picked.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    setState(() {
      _newJpegBytes = jpegBytes;
      _newFileName = '$base.jpg';
    });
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

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final cust = _selectedCustomer;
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
      widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing
                  ? 'Inverter details updated for ${cust.customerName}.'
                  : 'Inverter details saved for ${cust.customerName}.',
            ),
            backgroundColor: Colors.green,
          ),
        );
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mfgOptions = PmInverterManufacturer.dropdownOptions(_manufacturer, _manufacturers);

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F766E).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.bolt_rounded, color: Color(0xFF0F766E)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isEditing
                  ? 'Edit Inverter Details'
                  : 'Upload PM Surya Ghar Inverter Data',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.initialCustomer != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.initialCustomer!.customerName,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Consumer No: ${widget.initialCustomer!.normalizedConsumerNo} • '
                          'Village: ${widget.initialCustomer!.displayVillage}'
                          '${widget.initialCustomer!.systemCapacity.isNotEmpty ? " • ${widget.initialCustomer!.systemCapacity}" : ""}',
                          style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: _selectedCustomer?.customerId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Completed Customer *',
                      prefixIcon: Icon(Icons.person_outline),
                      border: OutlineInputBorder(),
                    ),
                    items: widget.availableCustomers
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c.customerId,
                            child: Text(
                              '${c.customerName} (${c.normalizedConsumerNo}) — ${c.displayVillage}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (id) {
                      final match = widget.availableCustomers.where((c) => c.customerId == id);
                      setState(() {
                        _selectedCustomer = match.isNotEmpty ? match.first : null;
                        _duplicateError = null;
                      });
                    },
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'Please select a completed customer' : null,
                  ),
                const SizedBox(height: 14),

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
                        onChanged: (v) => setState(() => _manufacturer = v),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Manufacturer Name is required' : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 56,
                      child: OutlinedButton.icon(
                        onPressed: _isSaving ? null : _openAddManufacturerDialog,
                        icon: const Icon(Icons.add_business_outlined, size: 18),
                        label: const Text('Add Company'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                TextFormField(
                  controller: _serialCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Inverter Serial Number *',
                    hintText: 'Enter or paste serial number',
                    prefixIcon: const Icon(Icons.qr_code_2_rounded),
                    border: const OutlineInputBorder(),
                    suffixIcon: _isCheckingDup
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Check for duplicate serial number',
                            onPressed: _checkDuplicate,
                            icon: const Icon(Icons.verified_outlined),
                          ),
                  ),
                  onChanged: (_) {
                    if (_duplicateError != null) {
                      setState(() => _duplicateError = null);
                    }
                  },
                  onEditingComplete: _checkDuplicate,
                  validator: (v) {
                    if (PmInverterEngine.normalizeSerial(v ?? '').length < 3) {
                      return 'Inverter Serial Number is required (min 3 characters)';
                    }
                    return null;
                  },
                ),

                if (_duplicateError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.shade300),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.error_outline, color: Colors.red.shade700, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _duplicateError!,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.red.shade900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                // JPEG Photo Upload + Preview
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.photo_camera_outlined, size: 18),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Inverter Serial Number Photo (JPEG) *',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _isSaving ? null : _pickJpegPhoto,
                            icon: const Icon(Icons.upload_file_rounded, size: 16),
                            label: Text(
                              (_newJpegBytes != null || _existingSignedUrl != null)
                                  ? 'Replace JPEG'
                                  : 'Select JPEG',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_newJpegBytes != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            _newJpegBytes!,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Ready to upload: ${_newFileName ?? "photo.jpg"} (${(_newJpegBytes!.length / 1024).toStringAsFixed(1)} KB)',
                          style: TextStyle(fontSize: 11.5, color: Colors.green.shade800),
                        ),
                      ] else if (_existingSignedUrl != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            _existingSignedUrl!,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('Unable to load preview. Replace photo if needed.'),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Current photo: ${_selectedCustomer?.inverterRecord?.photoFileName ?? "uploaded.jpg"}',
                          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                        ),
                      ] else
                        Text(
                          'No JPEG photo selected yet. Upload a clear photo showing the inverter serial number sticker.',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _remarksCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Remarks (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _submit,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(_isSaving ? 'Saving...' : (_isEditing ? 'Update Inverter' : 'Save Inverter')),
        ),
      ],
    );
  }
}
