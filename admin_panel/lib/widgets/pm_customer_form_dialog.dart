import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/pm_surya_ghar_service.dart';

class PmCustomerFormDialog extends StatefulWidget {
  final PmSuryaGharRegistration? initial;
  final List<PmBranch> branches;
  final List<PmVillage> villages;
  final List<PmStaffOption> staffList;
  final VoidCallback onSaved;

  const PmCustomerFormDialog({
    super.key,
    this.initial,
    required this.branches,
    required this.villages,
    required this.staffList,
    required this.onSaved,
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
  String _selectedCapacityOption = '3kW';
  String _paymentType = PmPaymentType.notDecided;
  DateTime? _docReceivedDate;

  bool _isSaving = false;
  bool _isCheckingDup = false;
  PmDuplicateCheckResult? _dupCheck;
  bool _linkExistingCustomer = false;
  String? _error;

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

    _selectedBranchId = r?.branchId ?? (widget.branches.isNotEmpty ? widget.branches.first.id : null);
    _selectedVillageId = r?.villageId;
    _selectedStaffId = r?.assignedStaffId;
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
    if (_selectedBranchId == null) return widget.villages;
    return widget.villages.where((v) => v.branchId == _selectedBranchId).toList();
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

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedBranchId == null || _selectedVillageId == null) {
      setState(() => _error = 'Please select both Branch and Village from master data.');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final branch = widget.branches.firstWhere((b) => b.id == _selectedBranchId);
      final village = widget.villages.firstWhere((v) => v.id == _selectedVillageId);
      final staff = _selectedStaffId != null
          ? widget.staffList.where((s) => s.id == _selectedStaffId).firstOrNull
          : null;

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

        await PmSuryaGharService.repo.createRegistration(
          customerName: _nameCtrl.text.trim(),
          mobile: _mobileCtrl.text.trim(),
          consumerNo: _consumerNoCtrl.text.trim(),
          discomName: _discomCtrl.text.trim(),
          branchId: branch.id,
          branchName: branch.name,
          villageId: village.id,
          villageName: village.name,
          fullAddress: _addressCtrl.text.trim(),
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: _docReceivedDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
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
      } else {
        await PmSuryaGharService.repo.updateRegistrationDetails(
          current: widget.initial!,
          customerName: _nameCtrl.text.trim(),
          mobile: _mobileCtrl.text.trim(),
          discomName: _discomCtrl.text.trim(),
          branchId: branch.id,
          branchName: branch.name,
          villageId: village.id,
          villageName: village.name,
          fullAddress: _addressCtrl.text.trim(),
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: _docReceivedDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
          paymentType: _paymentType,
          remarks: _remarksCtrl.text.trim(),
        );
      }

      if (mounted) {
        widget.onSaved();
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
    if (_selectedVillageId != null && !villages.any((v) => v.id == _selectedVillageId)) {
      _selectedVillageId = villages.isNotEmpty ? villages.first.id : null;
    }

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
                      isEdit ? 'Edit PM Surya Ghar Customer' : 'New PM Surya Ghar Customer Registration',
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
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _discomCtrl,
                              decoration: const InputDecoration(labelText: 'Electricity Distribution Company *'),
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'DISCOM is required' : null,
                            ),
                          ),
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
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedVillageId,
                              decoration: const InputDecoration(labelText: 'Village Name *'),
                              items: villages
                                  .map((v) => DropdownMenuItem(value: v.id, child: Text(v.name)))
                                  .toList(),
                              onChanged: (v) => setState(() => _selectedVillageId = v),
                            ),
                          ),
                        ],
                      ),
                      if (villages.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'No villages configured for this branch yet. Ask Admin to add villages in Masters & Portal.',
                            style: TextStyle(color: Colors.orange, fontSize: 12),
                          ),
                        ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _addressCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(labelText: 'Full Address *'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Full Address is required' : null,
                      ),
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
                      ),
                      const SizedBox(height: 12),

                      Row(
                        children: [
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
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _paymentType,
                              decoration: const InputDecoration(labelText: 'Payment Type *'),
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

                      if (!isEdit && _paymentType == PmPaymentType.cash) ...[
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
                      ] else if (!isEdit && _paymentType == PmPaymentType.loan) ...[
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
                    label: Text(isEdit ? 'Save Changes' : 'Register Customer'),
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
