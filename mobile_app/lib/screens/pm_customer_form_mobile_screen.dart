import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/pm_surya_ghar_service.dart';

class PmCustomerFormMobileScreen extends StatefulWidget {
  final PmSuryaGharRegistration? initial;
  final List<PmBranch> branches;
  final List<PmVillage> villages;
  final List<PmStaffOption> staffList;

  const PmCustomerFormMobileScreen({
    super.key,
    this.initial,
    required this.branches,
    required this.villages,
    required this.staffList,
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
  String _selectedCapacityOption = '3kW';
  String _paymentType = PmPaymentType.notDecided;
  DateTime? _docReceivedDate;

  bool _isSaving = false;
  bool _isCheckingDup = false;
  PmDuplicateCheckResult? _dupCheck;
  bool _linkExisting = false;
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
      text: r?.quotationAmount != null && r!.quotationAmount! > 0 ? r.quotationAmount!.toStringAsFixed(0) : '',
    );
    _advanceCtrl = TextEditingController(
      text: r?.customerAdvance != null && r!.customerAdvance! > 0 ? r.customerAdvance!.toStringAsFixed(0) : '',
    );
    _bankNameCtrl = TextEditingController(text: r?.bankName ?? '');
    _appliedLoanCtrl = TextEditingController(
      text: r?.appliedLoanAmount != null && r!.appliedLoanAmount! > 0 ? r.appliedLoanAmount!.toStringAsFixed(0) : '',
    );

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
    _bankNameCtrl.dispose();
    _appliedLoanCtrl.dispose();
    super.dispose();
  }

  List<PmVillage> get _branchVillages {
    if (_selectedBranchId == null) return widget.villages;
    return widget.villages.where((v) => v.branchId == _selectedBranchId).toList();
  }

  String get _effectiveCapacity {
    if (_selectedCapacityOption == 'Other') {
      final c = _otherCapacityCtrl.text.trim();
      return c.isEmpty ? 'Other' : c;
    }
    return _selectedCapacityOption;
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
    if (_selectedBranchId == null || _selectedVillageId == null) {
      setState(() => _error = 'Please select authorized Branch and Village.');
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

        await MobilePmSuryaGharService.repo.createRegistration(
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
          linkExistingCustomerId: (_linkExisting || dup.hasConsumerRecord) ? dup.existingCustomerId : null,
          quotationAmount: double.tryParse(_quotationCtrl.text.trim()),
          customerAdvance: double.tryParse(_advanceCtrl.text.trim()),
          bankName: _bankNameCtrl.text.trim(),
          appliedLoanAmount: double.tryParse(_appliedLoanCtrl.text.trim()),
        );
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
          fullAddress: _addressCtrl.text.trim(),
          systemCapacity: _effectiveCapacity,
          documentReceivedDate: _docReceivedDate,
          assignedStaffId: staff?.id,
          assignedStaffName: staff?.fullName,
          paymentType: _paymentType,
          remarks: _remarksCtrl.text.trim(),
        );
      }

      if (mounted) Navigator.pop(context, true);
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

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Edit PM Customer' : 'Add PM Surya Ghar Customer'),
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
            const SizedBox(height: 12),
            TextFormField(
              controller: _discomCtrl,
              decoration: const InputDecoration(labelText: 'Electricity Distribution Company *'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'DISCOM is required' : null,
            ),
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
            DropdownButtonFormField<String>(
              initialValue: _selectedVillageId,
              decoration: const InputDecoration(labelText: 'Village Name *'),
              items: villages.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name))).toList(),
              onChanged: (v) => setState(() => _selectedVillageId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _addressCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Full Address *'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Full Address is required' : null,
            ),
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
              initialValue: _selectedStaffId,
              decoration: const InputDecoration(labelText: 'Assigned Staff'),
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('Unassigned')),
                ...widget.staffList.map((s) => DropdownMenuItem(value: s.id, child: Text(s.fullName))),
              ],
              onChanged: (v) => setState(() => _selectedStaffId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _paymentType,
              decoration: const InputDecoration(labelText: 'Payment Type *'),
              items: PmPaymentType.allTypes.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
              onChanged: (v) {
                if (v != null) setState(() => _paymentType = v);
              },
            ),
            if (!isEdit && _paymentType == PmPaymentType.cash) ...[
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
            ] else if (!isEdit && _paymentType == PmPaymentType.loan) ...[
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
              label: Text(isEdit ? 'Save Changes' : 'Save Customer'),
            ),
          ],
        ),
      ),
    );
  }
}
