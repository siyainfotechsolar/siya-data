import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/pm_surya_ghar_service.dart';
import 'pm_web_drop_zone.dart';

class _PendingFormDoc {
  final String fileName;
  final Uint8List bytes;
  String documentType;
  final String? error;

  _PendingFormDoc({
    required this.fileName,
    required this.bytes,
    required this.documentType,
    this.error,
  });
}

class PmCustomerFormDialog extends StatefulWidget {
  final PmSuryaGharRegistration? initial;
  final List<PmBranch> branches;
  final List<PmVillage> villages;
  final List<PmStaffOption> staffList;
  final bool isSalesPerson;
  final String? salesPersonId;
  final String? salesPersonName;
  final VoidCallback onSaved;
  final ValueChanged<PmVillage>? onVillageAdded;

  const PmCustomerFormDialog({
    super.key,
    this.initial,
    required this.branches,
    required this.villages,
    required this.staffList,
    this.isSalesPerson = false,
    this.salesPersonId,
    this.salesPersonName,
    required this.onSaved,
    this.onVillageAdded,
  });

  @override
  State<PmCustomerFormDialog> createState() => _PmCustomerFormDialogState();
}

class _PmCustomerFormDialogState extends State<PmCustomerFormDialog> {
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

  // Cash optional fields
  late final TextEditingController _quotationCtrl;
  late final TextEditingController _advanceCtrl;
  late final TextEditingController _cashRemarksCtrl;

  // Loan optional fields
  late final TextEditingController _bankNameCtrl;
  late final TextEditingController _appliedLoanCtrl;
  late final TextEditingController _loanRemarksCtrl;

  String? _selectedBranchId;
  String? _selectedVillageId;
  String? _selectedStaffId;
  String? _selectedSalesPersonId;
  String _sourceType = PmLeadSource.office;
  late List<PmVillage> _allVillages;
  String _selectedCapacityOption = '3kW';
  String _paymentType = PmPaymentType.notDecided;
  DateTime? _docReceivedDate;

  bool _isSaving = false;
  bool _isCheckingDup = false;
  PmDuplicateCheckResult? _dupCheck;
  bool _linkExistingCustomer = false;
  String? _error;
  final List<_PendingFormDoc> _queuedDocs = [];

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
      text: r?.quotationAmount != null && r!.quotationAmount! > 0
          ? r.quotationAmount!.toStringAsFixed(0)
          : '',
    );
    _advanceCtrl = TextEditingController(
      text: r?.customerAdvance != null && r!.customerAdvance! > 0
          ? r.customerAdvance!.toStringAsFixed(0)
          : '',
    );
    _cashRemarksCtrl = TextEditingController(text: r?.cashPaymentRemarks ?? '');

    _bankNameCtrl = TextEditingController(text: r?.bankName ?? '');
    _appliedLoanCtrl = TextEditingController(
      text: r?.appliedLoanAmount != null && r!.appliedLoanAmount! > 0
          ? r.appliedLoanAmount!.toStringAsFixed(0)
          : '',
    );
    _loanRemarksCtrl = TextEditingController(text: r?.loanRemarks ?? '');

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
    _sourceType = widget.isSalesPerson
        ? PmLeadSource.salesPerson
        : (r?.sourceType ?? PmLeadSource.office);
    _selectedSalesPersonId = widget.isSalesPerson
        ? (r?.salesPersonId ?? widget.salesPersonId)
        : r?.salesPersonId;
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
    _cashRemarksCtrl.dispose();
    _bankNameCtrl.dispose();
    _appliedLoanCtrl.dispose();
    _loanRemarksCtrl.dispose();
    super.dispose();
  }

  List<PmVillage> get _branchVillages {
    if (_selectedBranchId == null) return _allVillages;
    return _allVillages.where((v) => v.branchId == _selectedBranchId).toList();
  }

  Future<void> _quickAddVillage() async {
    final branchId = _selectedBranchId;
    if (branchId == null) {
      setState(() => _error = 'Please select a Branch before adding a village.');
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
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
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
                        final v = await PmSuryaGharService.repo.quickAddVillage(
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
      widget.onVillageAdded?.call(created);
    }
  }

  Future<PmVillage> _resolveOrCreateVillage(String branchId, String rawName) async {
    final clean = rawName.trim();
    final existing = _allVillages.where(
      (v) => v.branchId == branchId && v.name.trim().toLowerCase() == clean.toLowerCase(),
    ).firstOrNull;
    if (existing != null) return existing;

    final created = await PmSuryaGharService.repo.quickAddVillage(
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
      widget.onVillageAdded?.call(created);
    }
    return created;
  }

  Future<void> _checkConsumerDuplicate() async {
    final val = _consumerNoCtrl.text.trim();
    if (val.isEmpty || widget.initial != null) return;
    setState(() => _isCheckingDup = true);
    try {
      final res = await PmSuryaGharService.repo.checkConsumerNoDuplicate(val);
      if (mounted) {
        setState(() {
          _dupCheck = res;
          _isCheckingDup = false;
          if (res.hasConsumerRecord && !res.hasRegistrationConflict && _nameCtrl.text.trim().isEmpty) {
            _nameCtrl.text = res.existingCustomerName ?? '';
            _mobileCtrl.text = res.existingMobile ?? '';
            _linkExistingCustomer = true;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isCheckingDup = false);
    }
  }

  Future<void> _submitDuplicateReview() async {
    if (_dupCheck == null) return;
    final reasonCtrl = TextEditingController(text: 'Genuine duplicate case / review requested');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Submit Duplicate Case for Admin Review'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: reasonCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason / Explanation',
              hintText: 'Explain why this consumer number is being submitted',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit Case')),
        ],
      ),
    );
    if (ok == true) {
      await PmSuryaGharService.repo.submitDuplicateCase(
        conflict: _dupCheck!,
        consumerNo: _consumerNoCtrl.text.trim(),
        proposedName: _nameCtrl.text.trim().isEmpty ? 'Pending Name' : _nameCtrl.text.trim(),
        proposedMobile: _mobileCtrl.text.trim(),
        proposedBranchId: _selectedBranchId,
        proposedVillageId: _selectedVillageId,
        reason: reasonCtrl.text.trim(),
        proposedPayload: {
          'address': _addressCtrl.text.trim(),
          'system_capacity': _effectiveCapacity,
          'payment_type': _paymentType,
        },
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Duplicate review case submitted for Admin resolution.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    }
    reasonCtrl.dispose();
  }

  String get _effectiveCapacity {
    if (_selectedCapacityOption == 'Other') {
      final custom = _otherCapacityCtrl.text.trim();
      return custom.isEmpty ? 'Other' : custom;
    }
    return _selectedCapacityOption;
  }

  Future<void> _pickDocuments() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return;
    final dropped = picked.files
        .where((f) => f.bytes != null)
        .map((f) => DroppedUploadFile(name: f.name, bytes: f.bytes!))
        .toList();
    _enqueueDroppedFiles(dropped);
  }

  void _enqueueDroppedFiles(List<DroppedUploadFile> files) {
    if (files.isEmpty) return;
    setState(() {
      for (final f in files) {
        final err = PmSuryaGharEngine.validateDocumentFile(
          fileName: f.name,
          byteLength: f.bytes.length,
        );
        _queuedDocs.add(
          _PendingFormDoc(
            fileName: f.name,
            bytes: f.bytes,
            documentType: PmSuryaGharEngine.suggestDocumentTypeFromName(f.name),
            error: err,
          ),
        );
      }
      _docReceivedDate ??= DateTime.now();
    });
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
      final salesPerson = _selectedSalesPersonId != null
          ? widget.staffList.where((s) => s.id == _selectedSalesPersonId).firstOrNull
          : null;
      final resolvedSpId = widget.isSalesPerson
          ? (widget.salesPersonId ?? salesPerson?.id)
          : (_sourceType == PmLeadSource.salesPerson ? salesPerson?.id : null);
      final resolvedSpName = widget.isSalesPerson
          ? (widget.salesPersonName ?? salesPerson?.fullName)
          : (_sourceType == PmLeadSource.salesPerson ? salesPerson?.fullName : null);

      final validDocs = _queuedDocs.where((d) => d.error == null).toList();
      final effectiveDocDate = _docReceivedDate ?? (validDocs.isNotEmpty ? DateTime.now() : null);

      late final String targetCustomerId;
      late final String targetConsumerNo;

      if (widget.initial == null) {
        final dup = await PmSuryaGharService.repo.checkConsumerNoDuplicate(_consumerNoCtrl.text.trim());
        if (dup.hasRegistrationConflict) {
          setState(() {
            _dupCheck = dup;
            _isSaving = false;
            _error =
                'Consumer No "${_consumerNoCtrl.text.trim()}" is already registered to ${dup.existingCustomerName}. Submit a Duplicate Review Case if this is a genuine case.';
          });
          return;
        }

        final resolvedAddress = _addressCtrl.text.trim().isNotEmpty
            ? _addressCtrl.text.trim()
            : village.name;
        final resolvedDiscom = _discomCtrl.text.trim().isNotEmpty
            ? _discomCtrl.text.trim()
            : (branch.discomName.isNotEmpty ? branch.discomName : 'MSEDCL');
        final created = await PmSuryaGharService.repo.createRegistration(
          customerName: _nameCtrl.text.trim(),
          mobile: _mobileCtrl.text.trim(),
          consumerNo: _consumerNoCtrl.text.trim(),
          discomName: resolvedDiscom,
          branchId: branch.id,
          branchName: branch.name,
          villageId: village.id,
          villageName: village.name,
          fullAddress: resolvedAddress,
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: effectiveDocDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
          salesPersonId: resolvedSpId,
          salesPersonName: resolvedSpName,
          sourceType: _sourceType,
          paymentType: _paymentType,
          remarks: _remarksCtrl.text.trim(),
          linkExistingCustomerId:
              (_linkExistingCustomer || dup.hasConsumerRecord) ? dup.existingCustomerId : null,
          quotationAmount: double.tryParse(_quotationCtrl.text.trim()),
          customerAdvance: double.tryParse(_advanceCtrl.text.trim()),
          cashPaymentRemarks: _cashRemarksCtrl.text.trim(),
          bankName: _bankNameCtrl.text.trim(),
          appliedLoanAmount: double.tryParse(_appliedLoanCtrl.text.trim()),
          loanRemarks: _loanRemarksCtrl.text.trim(),
        );
        targetCustomerId = created.customerId;
        targetConsumerNo = created.consumerNo;
      } else {
        final resolvedAddress = _addressCtrl.text.trim().isNotEmpty
            ? _addressCtrl.text.trim()
            : village.name;
        final resolvedDiscom = _discomCtrl.text.trim().isNotEmpty
            ? _discomCtrl.text.trim()
            : (branch.discomName.isNotEmpty ? branch.discomName : 'MSEDCL');
        await PmSuryaGharService.repo.updateRegistrationDetails(
          current: widget.initial!,
          customerName: _nameCtrl.text.trim(),
          mobile: _mobileCtrl.text.trim(),
          discomName: resolvedDiscom,
          branchId: branch.id,
          branchName: branch.name,
          villageId: village.id,
          villageName: village.name,
          fullAddress: resolvedAddress,
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: effectiveDocDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
          salesPersonId: resolvedSpId ?? '',
          salesPersonName: resolvedSpName ?? '',
          sourceType: _sourceType,
          paymentType: _paymentType,
          remarks: _remarksCtrl.text.trim(),
        );
        targetCustomerId = widget.initial!.customerId;
        targetConsumerNo = widget.initial!.consumerNo;
      }

      int uploadedCount = 0;
      final failedUploads = <String>[];
      for (final d in validDocs) {
        try {
          await PmSuryaGharService.repo.uploadCustomerDocument(
            customerId: targetCustomerId,
            consumerNo: targetConsumerNo,
            fileName: d.fileName,
            bytes: d.bytes,
            documentType: d.documentType,
          );
          uploadedCount++;
        } catch (e) {
          failedUploads.add('${d.fileName}: $e');
        }
      }

      if (mounted) {
        widget.onSaved();
        if (validDocs.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                failedUploads.isEmpty
                    ? 'Saved customer and uploaded $uploadedCount document(s).'
                    : 'Customer saved ($uploadedCount uploaded, ${failedUploads.length} failed).',
              ),
              backgroundColor: failedUploads.isEmpty ? Colors.green : Colors.orange,
            ),
          );
        }
        Navigator.pop(context);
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

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740, maxHeight: 760),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  const Icon(Icons.wb_sunny_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.isSalesPerson
                          ? (isEdit ? 'Edit Lead Details' : 'Add New Lead')
                          : (isEdit ? 'Edit PM Surya Ghar Customer' : 'New PM Surya Ghar Customer Registration'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error != null) ...[
                        Container(
                          width: double.infinity,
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
                              if (_dupCheck?.hasRegistrationConflict == true) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: _submitDuplicateReview,
                                  icon: const Icon(Icons.flag_outlined, size: 16),
                                  label: const Text('Submit Duplicate Case to Admin'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],

                      if (!isEdit && _dupCheck != null && _dupCheck!.hasConsumerRecord && !_dupCheck!.hasRegistrationConflict)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.blue.withValues(alpha: 0.3)),
                          ),
                          child: CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: _linkExistingCustomer,
                            onChanged: (v) => setState(() => _linkExistingCustomer = v ?? true),
                            title: Text(
                              'Existing SIYA ONE Customer found: ${_dupCheck!.existingCustomerName} (${_dupCheck!.existingMobile ?? ''})',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            subtitle: const Text('Link this PM Surya Ghar entry to the existing master customer record (recommended).'),
                          ),
                        ),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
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
                                        ? IconButton(
                                            tooltip: 'Check duplicate',
                                            icon: const Icon(Icons.verified_outlined),
                                            onPressed: _checkConsumerDuplicate,
                                          )
                                        : null),
                              ),
                              onEditingComplete: _checkConsumerDuplicate,
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'Consumer Number is required' : null,
                            ),
                          ),
                          if (!widget.isSalesPerson) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _discomCtrl,
                                decoration: const InputDecoration(labelText: 'Electricity Distribution Company *'),
                                validator: (v) => (v == null || v.trim().isEmpty) ? 'DISCOM is required' : null,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(labelText: 'Customer Name *'),
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'Customer Name is required' : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _mobileCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(labelText: 'Mobile Number *'),
                              validator: (v) {
                                final digits = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                                if (digits.length < 10) return 'Enter valid 10-digit mobile number';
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
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedBranchId,
                              decoration: const InputDecoration(labelText: 'Branch Name *'),
                              items: widget.branches
                                  .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
                                  .toList(),
                              onChanged: (v) {
                                setState(() {
                                  _selectedBranchId = v;
                                  final b = widget.branches.where((x) => x.id == v).firstOrNull;
                                  if (b != null && b.discomName.isNotEmpty) {
                                    _discomCtrl.text = b.discomName;
                                  }
                                  _selectedVillageId = null;
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Row(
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
                                                  .map((v) => PopupMenuItem<PmVillage>(
                                                        value: v,
                                                        child: Text(v.name),
                                                      ))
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
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty) ? 'Village Name is required' : null,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: OutlinedButton.icon(
                                    onPressed: _selectedBranchId == null ? null : _quickAddVillage,
                                    icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                                    label: const Text('Add'),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                                    ),
                                  ),
                                ),
                              ],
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
                      if (villages.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              const Text(
                                'No villages in this branch yet. Type a village name above or',
                                style: TextStyle(color: Colors.orange, fontSize: 12),
                              ),
                              TextButton.icon(
                                onPressed: _selectedBranchId == null ? null : _quickAddVillage,
                                icon: const Icon(Icons.add_circle_outline, size: 15),
                                label: const Text('Add Village Now'),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                ),
                              ),
                            ],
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

                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedCapacityOption,
                              decoration: const InputDecoration(labelText: 'System Capacity *'),
                              items: PmSystemCapacityOptions.defaults
                                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _selectedCapacityOption = v);
                              },
                            ),
                          ),
                          if (_selectedCapacityOption == 'Other') ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _otherCapacityCtrl,
                                decoration: const InputDecoration(labelText: 'Specify Capacity (e.g. 5kW)'),
                              ),
                            ),
                          ],
                          if (!widget.isSalesPerson) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: InkWell(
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
                                  decoration: InputDecoration(
                                    labelText: 'Document Received Date',
                                    suffixIcon: _docReceivedDate != null
                                        ? IconButton(
                                            icon: const Icon(Icons.clear, size: 18),
                                            onPressed: () => setState(() => _docReceivedDate = null),
                                          )
                                        : const Icon(Icons.calendar_today_outlined, size: 18),
                                  ),
                                  child: Text(
                                    _docReceivedDate != null ? _df.format(_docReceivedDate!) : 'Not received yet',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (!widget.isSalesPerson) ...[
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: PmLeadSource.allSources.contains(_sourceType) ? _sourceType : PmLeadSource.office,
                                decoration: const InputDecoration(labelText: 'Lead Source *'),
                                items: PmLeadSource.allSources
                                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() {
                                      _sourceType = v;
                                      if (v != PmLeadSource.salesPerson) _selectedSalesPersonId = null;
                                    });
                                  }
                                },
                              ),
                            ),
                            if (_sourceType == PmLeadSource.salesPerson) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedSalesPersonId,
                                  decoration: const InputDecoration(labelText: 'Sales Person'),
                                  items: [
                                    const DropdownMenuItem<String>(value: null, child: Text('Select Sales Person')),
                                    ...widget.staffList.map(
                                      (s) => DropdownMenuItem<String>(
                                        value: s.id,
                                        child: Text(s.fullName),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => setState(() => _selectedSalesPersonId = v),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],

                      Row(
                        children: [
                          if (!widget.isSalesPerson) ...[
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: _selectedStaffId,
                                decoration: const InputDecoration(labelText: 'Assigned Staff'),
                                items: [
                                  const DropdownMenuItem<String>(value: null, child: Text('Unassigned')),
                                  ...widget.staffList.map(
                                    (s) => DropdownMenuItem<String>(
                                      value: s.id,
                                      child: Text('${s.fullName} (${s.role})'),
                                    ),
                                  ),
                                ],
                                onChanged: (v) => setState(() => _selectedStaffId = v),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _paymentType,
                              decoration: InputDecoration(
                                labelText: widget.isSalesPerson ? 'Cash / Loan *' : 'Payment Type *',
                              ),
                              items: PmPaymentType.allTypes
                                  .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _paymentType = v);
                              },
                            ),
                          ),
                        ],
                      ),

                      if (!widget.isSalesPerson && !isEdit && _paymentType == PmPaymentType.cash) ...[
                        const SizedBox(height: 14),
                        const Text('Optional Cash Details (Leave blank if not decided yet)',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _quotationCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Quotation Amount (Rs.)'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _advanceCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Customer Advance (Rs.)'),
                              ),
                            ),
                          ],
                        ),
                      ] else if (!widget.isSalesPerson && !isEdit && _paymentType == PmPaymentType.loan) ...[
                        const SizedBox(height: 14),
                        const Text('Optional Loan Details (Leave blank if not applied yet)',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _bankNameCtrl,
                                decoration: const InputDecoration(labelText: 'Bank Name'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _appliedLoanCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Applied Loan Amount (Rs.)'),
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 14),
                      PmWebDropZone(
                        onFilesDropped: _enqueueDroppedFiles,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.blue.withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.upload_file_rounded, size: 18, color: Color(0xFF1D4ED8)),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'Upload Documents (PDF / JPG / PNG • Max 15 MB)',
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _isSaving ? null : _pickDocuments,
                                    icon: const Icon(Icons.attach_file, size: 16),
                                    label: const Text('Select Documents'),
                                  ),
                                ],
                              ),
                              if (_queuedDocs.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.only(top: 4),
                                  child: Text(
                                    'Drag & drop or click "Select Documents" to attach Bill, Aadhaar, Passbook, Photo now.',
                                    style: TextStyle(fontSize: 12, color: Colors.grey),
                                  ),
                                )
                              else ...[
                                const SizedBox(height: 8),
                                ..._queuedDocs.asMap().entries.map((entry) {
                                  final idx = entry.key;
                                  final doc = entry.value;
                                  final kb = (doc.bytes.length / 1024).toStringAsFixed(0);
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: doc.error != null ? Colors.red.withValues(alpha: 0.08) : Colors.white,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: doc.error != null ? Colors.red.shade300 : Colors.grey.shade300,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          doc.fileName.toLowerCase().endsWith('.pdf')
                                              ? Icons.picture_as_pdf
                                              : Icons.image_outlined,
                                          size: 18,
                                          color: doc.error != null ? Colors.red : const Color(0xFF1D4ED8),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 3,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(doc.fileName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                                              Text(doc.error ?? '$kb KB • Will upload on save', style: TextStyle(fontSize: 11, color: doc.error != null ? Colors.red : Colors.grey.shade700)),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 2,
                                          child: DropdownButtonFormField<String>(
                                            initialValue: doc.documentType,
                                            isDense: true,
                                            isExpanded: true,
                                            decoration: const InputDecoration(
                                              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                              border: OutlineInputBorder(),
                                            ),
                                            items: PmDocumentType.allTypes
                                                .map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))))
                                                .toList(),
                                            onChanged: (v) {
                                              if (v != null) setState(() => doc.documentType = v);
                                            },
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Remove',
                                          icon: const Icon(Icons.close, size: 16),
                                          onPressed: _isSaving ? null : () => setState(() => _queuedDocs.removeAt(idx)),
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
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      widget.isSalesPerson
                          ? (isEdit ? 'Save Changes' : 'Submit Lead')
                          : (isEdit ? 'Save Changes' : 'Register Customer'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
