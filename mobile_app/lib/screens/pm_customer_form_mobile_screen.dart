import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/pm_surya_ghar_service.dart';

class _PendingMobileDoc {
  final String fileName;
  final Uint8List bytes;
  String documentType;
  final String? error;

  _PendingMobileDoc({
    required this.fileName,
    required this.bytes,
    required this.documentType,
    this.error,
  });
}

class PmCustomerFormMobileScreen extends StatefulWidget {
  final PmSuryaGharRegistration? initial;
  final List<PmBranch> branches;
  final List<PmVillage> villages;
  final List<PmStaffOption> staffList;
  final bool isSubVendor;
  final String? subVendorId;
  final String? subVendorName;
  final bool isSalesPerson;
  final String? salesPersonId;
  final String? salesPersonName;

  const PmCustomerFormMobileScreen({
    super.key,
    this.initial,
    required this.branches,
    required this.villages,
    required this.staffList,
    this.isSubVendor = false,
    this.subVendorId,
    this.subVendorName,
    this.isSalesPerson = false,
    this.salesPersonId,
    this.salesPersonName,
  });

  @override
  State<PmCustomerFormMobileScreen> createState() => _PmCustomerFormMobileScreenState();
}

class _PmCustomerFormMobileScreenState extends State<PmCustomerFormMobileScreen> {
  final _formKey = GlobalKey<FormState>();
  final DateFormat _df = DateFormat('dd/MM/yyyy');

  late final TextEditingController _nameCtrl;
  late final TextEditingController _mobileCtrl;
  late final TextEditingController _consumerNoCtrl;
  late final TextEditingController _discomCtrl;
  late final TextEditingController _villageNameCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _otherCapacityCtrl;
  late final TextEditingController _remarksCtrl;
  late final TextEditingController _quotationCtrl;
  late final TextEditingController _advanceCtrl;
  late final TextEditingController _bankNameCtrl;
  late final TextEditingController _appliedLoanCtrl;

  String? _selectedBranchId;
  String? _selectedVillageId;
  String? _selectedStaffId;
  String _sourceType = PmLeadSource.office;
  late List<PmVillage> _allVillages;
  String _selectedCapacityOption = '3kW';
  String _paymentType = PmPaymentType.notDecided;
  DateTime? _docReceivedDate;

  bool _isSaving = false;
  bool _isCheckingDup = false;
  PmDuplicateCheckResult? _dupCheck;
  bool _linkExisting = false;
  String? _error;
  final List<_PendingMobileDoc> _queuedDocs = [];

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    _nameCtrl = TextEditingController(text: r?.customerName ?? '');
    _mobileCtrl = TextEditingController(text: r?.mobile ?? '');
    _consumerNoCtrl = TextEditingController(text: r?.consumerNo ?? '');
    _discomCtrl = TextEditingController(text: r?.discomName ?? 'MSEDCL');
    _addressCtrl = TextEditingController(text: r?.fullAddress ?? '');
    _remarksCtrl = TextEditingController(text: r?.remarks ?? '');
    _quotationCtrl = TextEditingController(
      text: r?.quotationAmount != null && r!.quotationAmount! > 0 ? r.quotationAmount!.toStringAsFixed(0) : '',
    );
    _advanceCtrl = TextEditingController(
      text: r?.customerAdvance != null && r!.customerAdvance! > 0 ? r.customerAdvance!.toStringAsFixed(0) : '',
    );
    _bankNameCtrl = TextEditingController(text: r?.bankName ?? '');
    _appliedLoanCtrl = TextEditingController(
      text: r?.appliedLoanAmount != null && r!.appliedLoanAmount! > 0 ? r.appliedLoanAmount!.toStringAsFixed(0) : '',
    );

    _allVillages = List<PmVillage>.of(widget.villages);
    _selectedBranchId = r?.branchId ?? (widget.branches.isNotEmpty ? widget.branches.first.id : null);
    _selectedVillageId = r?.villageId;
    final initialVillageName = r?.villageName.trim().isNotEmpty == true
        ? r!.villageName.trim()
        : (_selectedVillageId != null
            ? (_allVillages.where((v) => v.id == _selectedVillageId).firstOrNull?.name ?? '')
            : '');
    _villageNameCtrl = TextEditingController(text: initialVillageName);
    _selectedStaffId = r?.assignedStaffId;
    _sourceType = widget.isSubVendor
        ? PmLeadSource.subVendor
        : (widget.isSalesPerson ? PmLeadSource.salesPerson : (r?.sourceType ?? PmLeadSource.office));
    _docReceivedDate = r?.documentReceivedDate;
    _paymentType = r?.paymentType ?? PmPaymentType.notDecided;

    final cap = r?.systemCapacity ?? '3kW';
    if (['1kW', '2kW', '3kW'].contains(cap)) {
      _selectedCapacityOption = cap;
      _otherCapacityCtrl = TextEditingController();
    } else {
      _selectedCapacityOption = 'Other';
      _otherCapacityCtrl = TextEditingController(text: cap == 'Other' ? '' : cap);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _consumerNoCtrl.dispose();
    _discomCtrl.dispose();
    _villageNameCtrl.dispose();
    _addressCtrl.dispose();
    _otherCapacityCtrl.dispose();
    _remarksCtrl.dispose();
    _quotationCtrl.dispose();
    _advanceCtrl.dispose();
    _bankNameCtrl.dispose();
    _appliedLoanCtrl.dispose();
    super.dispose();
  }

  List<PmVillage> get _branchVillages {
    if (_selectedBranchId == null) return _allVillages;
    return _allVillages.where((v) => v.branchId == _selectedBranchId).toList();
  }

  Future<void> _quickAddVillage() async {
    final branchId = _selectedBranchId;
    if (branchId == null) {
      setState(() => _error = 'Please select a Branch first.');
      return;
    }
    final branchName = widget.branches.where((b) => b.id == branchId).firstOrNull?.name ?? 'Branch';
    final nameCtrl = TextEditingController();
    final talukaCtrl = TextEditingController();
    String? dialogErr;
    bool saving = false;

    final created = await showDialog<PmVillage>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Add Village ($branchName)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dialogErr != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(dialogErr!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Village Name *',
                  hintText: 'e.g. Betawad, Nardana',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: talukaCtrl,
                decoration: const InputDecoration(labelText: 'Taluka (Optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      final vName = nameCtrl.text.trim();
                      if (vName.isEmpty) {
                        setS(() => dialogErr = 'Please enter a village name.');
                        return;
                      }
                      setS(() {
                        saving = true;
                        dialogErr = null;
                      });
                      try {
                        final v = await MobilePmSuryaGharService.repo.quickAddVillage(
                          branchId: branchId,
                          name: vName,
                          taluka: talukaCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx, v);
                      } catch (e) {
                        setS(() {
                          saving = false;
                          dialogErr = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              icon: saving
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.add_location_alt_outlined, size: 16),
              label: const Text('Add & Select'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    talukaCtrl.dispose();

    if (created != null && mounted) {
      setState(() {
        final idx = _allVillages.indexWhere((v) => v.id == created.id);
        if (idx >= 0) {
          _allVillages[idx] = created;
        } else {
          _allVillages.add(created);
          _allVillages.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        }
        _selectedVillageId = created.id;
        _villageNameCtrl.text = created.name;
        _error = null;
      });
    }
  }

  Future<PmVillage> _resolveOrCreateVillage(String branchId, String rawName) async {
    final clean = rawName.trim();
    final existing = _allVillages.where(
      (v) => v.branchId == branchId && v.name.trim().toLowerCase() == clean.toLowerCase(),
    ).firstOrNull;
    if (existing != null) return existing;

    final created = await MobilePmSuryaGharService.repo.quickAddVillage(
      branchId: branchId,
      name: clean,
    );
    if (mounted) {
      setState(() {
        final idx = _allVillages.indexWhere((v) => v.id == created.id);
        if (idx >= 0) {
          _allVillages[idx] = created;
        } else {
          _allVillages.add(created);
          _allVillages.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        }
        _selectedVillageId = created.id;
      });
    }
    return created;
  }

  String get _effectiveCapacity {
    if (_selectedCapacityOption == 'Other') {
      final c = _otherCapacityCtrl.text.trim();
      return c.isEmpty ? 'Other' : c;
    }
    return _selectedCapacityOption;
  }

  Future<void> _pickDocFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return;
    final added = <_PendingMobileDoc>[];
    for (final f in picked.files) {
      final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
      if (bytes == null) continue;
      added.add(
        _PendingMobileDoc(
          fileName: f.name,
          bytes: bytes,
          documentType: PmSuryaGharEngine.suggestDocumentTypeFromName(f.name),
          error: PmSuryaGharEngine.validateDocumentFile(fileName: f.name, byteLength: bytes.length),
        ),
      );
    }
    if (added.isNotEmpty && mounted) {
      setState(() {
        _queuedDocs.addAll(added);
        _docReceivedDate ??= DateTime.now();
      });
    }
  }

  Future<void> _pickDocPhotos() async {
    final images = await ImagePicker().pickMultiImage(imageQuality: 88);
    if (images.isEmpty) return;
    final added = <_PendingMobileDoc>[];
    for (final img in images) {
      final bytes = await img.readAsBytes();
      added.add(
        _PendingMobileDoc(
          fileName: img.name,
          bytes: bytes,
          documentType: PmSuryaGharEngine.suggestDocumentTypeFromName(img.name),
          error: PmSuryaGharEngine.validateDocumentFile(fileName: img.name, byteLength: bytes.length),
        ),
      );
    }
    if (added.isNotEmpty && mounted) {
      setState(() {
        _queuedDocs.addAll(added);
        _docReceivedDate ??= DateTime.now();
      });
    }
  }

  Future<void> _checkDup() async {
    final val = _consumerNoCtrl.text.trim();
    if (val.isEmpty || widget.initial != null) return;
    setState(() => _isCheckingDup = true);
    try {
      final res = await MobilePmSuryaGharService.repo.checkConsumerNoDuplicate(val);
      if (mounted) {
        setState(() {
          _dupCheck = res;
          _isCheckingDup = false;
          if (res.hasConsumerRecord && !res.hasRegistrationConflict && _nameCtrl.text.trim().isEmpty) {
            _nameCtrl.text = res.existingCustomerName ?? '';
            _mobileCtrl.text = res.existingMobile ?? '';
            _linkExisting = true;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isCheckingDup = false);
    }
  }

  Future<void> _submitDuplicateReview() async {
    if (_dupCheck == null) return;
    final reasonCtrl = TextEditingController(text: 'Genuine duplicate review requested from Mobile');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Submit Duplicate Review Case'),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Reason for Admin Review'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
        ],
      ),
    );
    if (ok == true) {
      await MobilePmSuryaGharService.repo.submitDuplicateCase(
        conflict: _dupCheck!,
        consumerNo: _consumerNoCtrl.text.trim(),
        proposedName: _nameCtrl.text.trim().isEmpty ? 'Pending Name' : _nameCtrl.text.trim(),
        proposedMobile: _mobileCtrl.text.trim(),
        proposedBranchId: _selectedBranchId,
        proposedVillageId: _selectedVillageId,
        reason: reasonCtrl.text.trim(),
      );
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Duplicate case submitted for Admin review.'), backgroundColor: Colors.orange),
        );
      }
    }
    reasonCtrl.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final cleanVillageName = _villageNameCtrl.text.trim();
    if (_selectedBranchId == null || cleanVillageName.isEmpty) {
      setState(() => _error = 'Please select Branch and enter Village Name.');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final branch = widget.branches.firstWhere((b) => b.id == _selectedBranchId);
      final village = await _resolveOrCreateVillage(branch.id, cleanVillageName);
      final staff = _selectedStaffId != null
          ? widget.staffList.where((s) => s.id == _selectedStaffId).firstOrNull
          : null;

      final validDocs = _queuedDocs.where((d) => d.error == null).toList();
      final effectiveDocDate = _docReceivedDate ?? (validDocs.isNotEmpty ? DateTime.now() : null);

      late final String targetCustomerId;
      late final String targetConsumerNo;

      if (widget.initial == null) {
        final dup = await MobilePmSuryaGharService.repo.checkConsumerNoDuplicate(_consumerNoCtrl.text.trim());
        if (dup.hasRegistrationConflict) {
          setState(() {
            _dupCheck = dup;
            _isSaving = false;
            _error =
                'Consumer No "${_consumerNoCtrl.text.trim()}" already exists for ${dup.existingCustomerName}.';
          });
          return;
        }

        final created = await MobilePmSuryaGharService.repo.createRegistration(
          customerName: _nameCtrl.text.trim(),
          mobile: _mobileCtrl.text.trim(),
          consumerNo: _consumerNoCtrl.text.trim(),
          discomName: _discomCtrl.text.trim(),
          branchId: branch.id,
          branchName: branch.name,
          villageId: village.id,
          villageName: village.name,
          fullAddress: _addressCtrl.text.trim().isNotEmpty ? _addressCtrl.text.trim() : village.name,
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: effectiveDocDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
          salesPersonId: widget.isSalesPerson ? widget.salesPersonId : null,
          salesPersonName: widget.isSalesPerson ? widget.salesPersonName : null,
          subVendorId: widget.isSubVendor ? widget.subVendorId : null,
          subVendorName: widget.isSubVendor ? widget.subVendorName : null,
          sourceType: widget.isSubVendor
              ? PmLeadSource.subVendor
              : (widget.isSalesPerson ? PmLeadSource.salesPerson : _sourceType),
          leadDate: DateTime.now(),
          paymentType: _paymentType,
          remarks: _remarksCtrl.text.trim(),
          linkExistingCustomerId: (_linkExisting || dup.hasConsumerRecord) ? dup.existingCustomerId : null,
          quotationAmount: double.tryParse(_quotationCtrl.text.trim()),
          customerAdvance: double.tryParse(_advanceCtrl.text.trim()),
          bankName: _bankNameCtrl.text.trim(),
          appliedLoanAmount: double.tryParse(_appliedLoanCtrl.text.trim()),
        );
        targetCustomerId = created.customerId;
        targetConsumerNo = created.consumerNo;
      } else {
        await MobilePmSuryaGharService.repo.updateRegistrationDetails(
          current: widget.initial!,
          customerName: _nameCtrl.text.trim(),
          mobile: _mobileCtrl.text.trim(),
          discomName: _discomCtrl.text.trim(),
          branchId: branch.id,
          branchName: branch.name,
          villageId: village.id,
          villageName: village.name,
          fullAddress: _addressCtrl.text.trim().isNotEmpty ? _addressCtrl.text.trim() : village.name,
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: effectiveDocDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
          salesPersonId: widget.isSalesPerson ? widget.salesPersonId : null,
          salesPersonName: widget.isSalesPerson ? widget.salesPersonName : null,
          subVendorId: widget.isSubVendor ? widget.subVendorId : null,
          subVendorName: widget.isSubVendor ? widget.subVendorName : null,
          sourceType: widget.isSubVendor
              ? PmLeadSource.subVendor
              : (widget.isSalesPerson ? PmLeadSource.salesPerson : _sourceType),
          paymentType: _paymentType,
          remarks: _remarksCtrl.text.trim(),
        );
        targetCustomerId = widget.initial!.customerId;
        targetConsumerNo = widget.initial!.consumerNo;
      }

      int uploadedCount = 0;
      int failedCount = 0;
      for (final d in validDocs) {
        try {
          await MobilePmSuryaGharService.repo.uploadCustomerDocument(
            customerId: targetCustomerId,
            consumerNo: targetConsumerNo,
            fileName: d.fileName,
            bytes: d.bytes,
            documentType: d.documentType,
          );
          uploadedCount++;
        } catch (_) {
          failedCount++;
        }
      }

      if (mounted) {
        if (validDocs.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                failedCount == 0
                    ? 'Saved customer and uploaded $uploadedCount document(s).'
                    : 'Customer saved ($uploadedCount uploaded, $failedCount failed).',
              ),
              backgroundColor: failedCount == 0 ? Colors.green : Colors.orange,
            ),
          );
        }
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initial != null;
    final villages = _branchVillages;
    final typedVillage = _villageNameCtrl.text.trim().toLowerCase();
    final villageSuggestions = villages
        .where((v) => typedVillage.isEmpty || v.name.toLowerCase().contains(typedVillage))
        .take(6)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEdit
              ? 'Edit Lead'
              : (widget.isSalesPerson ? 'Add New Lead' : 'Add PM Surya Ghar Customer'),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_error!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                    if (_dupCheck?.hasRegistrationConflict == true)
                      TextButton.icon(
                        onPressed: _submitDuplicateReview,
                        icon: const Icon(Icons.flag_outlined, size: 16),
                        label: const Text('Submit Duplicate Case to Admin'),
                      ),
                  ],
                ),
              ),
            ],
            TextFormField(
              controller: _consumerNoCtrl,
              readOnly: isEdit,
              decoration: InputDecoration(
                labelText: 'Consumer Number *',
                suffixIcon: _isCheckingDup
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : (!isEdit
                        ? IconButton(icon: const Icon(Icons.verified_outlined), onPressed: _checkDup)
                        : null),
              ),
              onEditingComplete: _checkDup,
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Consumer Number is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Customer Name *'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Customer Name is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mobileCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Mobile Number *'),
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                return digits.length < 10 ? 'Enter 10-digit mobile number' : null;
              },
            ),
            if (!widget.isSalesPerson) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _discomCtrl,
                decoration: const InputDecoration(labelText: 'Electricity Distribution Company *'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'DISCOM is required' : null,
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _selectedBranchId,
              decoration: const InputDecoration(labelText: 'Branch Name *'),
              items: widget.branches.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
              onChanged: (v) => setState(() {
                _selectedBranchId = v;
                _selectedVillageId = null;
              }),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _villageNameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Village Name *',
                      hintText: 'Type village name or pick from list',
                      suffixIcon: villages.isNotEmpty
                          ? PopupMenuButton<PmVillage>(
                              icon: const Icon(Icons.arrow_drop_down_circle_outlined),
                              tooltip: 'Select existing village',
                              onSelected: (v) {
                                setState(() {
                                  _selectedVillageId = v.id;
                                  _villageNameCtrl.text = v.name;
                                  _error = null;
                                });
                              },
                              itemBuilder: (_) => villages
                                  .map((v) => PopupMenuItem<PmVillage>(value: v, child: Text(v.name)))
                                  .toList(),
                            )
                          : null,
                    ),
                    onChanged: (val) {
                      final norm = val.trim().toLowerCase();
                      final match = villages
                          .where((v) => v.name.trim().toLowerCase() == norm)
                          .firstOrNull;
                      setState(() => _selectedVillageId = match?.id);
                    },
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Village Name is required' : null,
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    onPressed: _selectedBranchId == null ? null : _quickAddVillage,
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('Add'),
                  ),
                ),
              ],
            ),
            if (villageSuggestions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: villageSuggestions.map((v) {
                    final selected = _selectedVillageId == v.id;
                    return ActionChip(
                      label: Text(v.name, style: const TextStyle(fontSize: 11.5)),
                      avatar: Icon(
                        selected ? Icons.check_circle : Icons.location_on_outlined,
                        size: 14,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() {
                          _selectedVillageId = v.id;
                          _villageNameCtrl.text = v.name;
                          _error = null;
                        });
                      },
                    );
                  }).toList(),
                ),
              ),
            if (!widget.isSalesPerson) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Full Address *'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Full Address is required' : null,
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _selectedCapacityOption,
              decoration: const InputDecoration(labelText: 'System Capacity *'),
              items: PmSystemCapacityOptions.defaults.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedCapacityOption = v);
              },
            ),
            if (_selectedCapacityOption == 'Other') ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _otherCapacityCtrl,
                decoration: const InputDecoration(labelText: 'Custom Capacity (e.g. 5kW)'),
              ),
            ],
            if (!widget.isSalesPerson) ...[
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _docReceivedDate ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (picked != null) setState(() => _docReceivedDate = picked);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Document Received Date'),
                  child: Text(_docReceivedDate != null ? _df.format(_docReceivedDate!) : 'Not received yet'),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: PmLeadSource.allSources.contains(_sourceType) ? _sourceType : PmLeadSource.office,
                decoration: const InputDecoration(labelText: 'Lead Source *'),
                items: PmLeadSource.allSources.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (widget.isSubVendor || widget.isSalesPerson)
                    ? null
                    : (v) {
                        if (v != null) setState(() => _sourceType = v);
                      },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _selectedStaffId,
                decoration: const InputDecoration(labelText: 'Assigned Staff'),
                items: [
                  const DropdownMenuItem<String>(value: null, child: Text('Unassigned')),
                  ...widget.staffList.map((s) => DropdownMenuItem(value: s.id, child: Text(s.fullName))),
                ],
                onChanged: (v) => setState(() => _selectedStaffId = v),
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _paymentType,
              decoration: InputDecoration(
                labelText: widget.isSalesPerson ? 'Cash / Loan *' : 'Payment Type *',
              ),
              items: PmPaymentType.allTypes.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
              onChanged: (v) {
                if (v != null) setState(() => _paymentType = v);
              },
            ),
            if (!widget.isSalesPerson && !isEdit && _paymentType == PmPaymentType.cash) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _quotationCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quotation Amount (Optional)'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _advanceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Customer Advance (Optional)'),
              ),
            ] else if (!widget.isSalesPerson && !isEdit && _paymentType == PmPaymentType.loan) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _bankNameCtrl,
                decoration: const InputDecoration(labelText: 'Bank Name (Optional)'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _appliedLoanCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Applied Loan Amount (Optional)'),
              ),
            ],
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Upload Documents (PDF / JPG / PNG • Max 15 MB)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : _pickDocFiles,
                          icon: const Icon(Icons.upload_file, size: 18),
                          label: const Text('Select Documents'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isSaving ? null : _pickDocPhotos,
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: const Text('Pick Photos'),
                        ),
                      ],
                    ),
                    if (_queuedDocs.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ..._queuedDocs.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final doc = entry.value;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: doc.error != null ? Colors.red.shade300 : Colors.grey.shade300,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      doc.fileName,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: _isSaving ? null : () => setState(() => _queuedDocs.removeAt(idx)),
                                  ),
                                ],
                              ),
                              if (doc.error != null)
                                Text(doc.error!, style: const TextStyle(color: Colors.red, fontSize: 11))
                              else
                                DropdownButtonFormField<String>(
                                  initialValue: doc.documentType,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration: const InputDecoration(labelText: 'Document Type'),
                                  items: PmDocumentType.allTypes
                                      .map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => doc.documentType = v);
                                  },
                                ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _remarksCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Remarks'),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: Text(isEdit ? 'Save Changes' : (widget.isSalesPerson ? 'Submit Lead' : 'Save Customer')),
            ),
          ],
        ),
      ),
    );
  }
}
