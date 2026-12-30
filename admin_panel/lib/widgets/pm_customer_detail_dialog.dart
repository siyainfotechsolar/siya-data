import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/pm_surya_ghar_service.dart';
import 'pm_bulk_document_manager.dart';
import 'pm_customer_form_dialog.dart';

class PmCustomerDetailDialog extends StatefulWidget {
  final PmSuryaGharRegistration registration;
  final PmPortalSettings portalSettings;
  final List<PmBranch> branches;
  final List<PmVillage> villages;
  final List<PmStaffOption> staffList;
  final bool isAdmin;
  final bool canEdit;
  final bool canManageOfficialStatus;
  final bool isSalesPerson;
  final VoidCallback onUpdated;

  const PmCustomerDetailDialog({
    super.key,
    required this.registration,
    required this.portalSettings,
    required this.branches,
    required this.villages,
    required this.staffList,
    required this.isAdmin,
    required this.canEdit,
    this.canManageOfficialStatus = true,
    this.isSalesPerson = false,
    required this.onUpdated,
  });

  @override
  State<PmCustomerDetailDialog> createState() => _PmCustomerDetailDialogState();
}

class _PmCustomerDetailDialogState extends State<PmCustomerDetailDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late PmSuryaGharRegistration _reg;
  final DateFormat _df = DateFormat('dd/MM/yyyy');
  final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');

  List<PmStatusHistoryEntry> _statusHistory = [];
  List<PmPaymentTypeHistoryEntry> _paymentTypeHistory = [];
  List<Map<String, dynamic>> _cashTransactions = [];
  bool _isSaving = false;

  // Workflow & Completion controllers
  late String _selectedWorkflowStatus;
  late TextEditingController _statusRemarksCtrl;
  late TextEditingController _portalRegIdCtrl;
  late TextEditingController _finalRemarksCtrl;
  DateTime? _registrationDate;
  String? _registrationProofUrl;

  // Cash controllers
  late TextEditingController _quotationCtrl;
  late TextEditingController _advanceCtrl;
  late TextEditingController _cashRemarksCtrl;
  late String _cashPaymentStatus;

  // Loan controllers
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
    _initControllersFromReg();
    _loadAuditAndTransactions();
  }

  void _initControllersFromReg() {
    _selectedWorkflowStatus = _reg.registrationStatus;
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
    _cashPaymentStatus = _reg.cashPaymentStatus;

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

  Future<void> _loadAuditAndTransactions() async {
    try {
      final results = await Future.wait([
        PmSuryaGharService.repo.fetchStatusHistory(_reg.id),
        PmSuryaGharService.repo.fetchPaymentTypeHistory(_reg.id),
        PmSuryaGharService.repo.fetchCustomerPaymentTransactions(_reg.customerId),
      ]);
      if (mounted) {
        setState(() {
          _statusHistory = results[0] as List<PmStatusHistoryEntry>;
          _paymentTypeHistory = results[1] as List<PmPaymentTypeHistoryEntry>;
          _cashTransactions = results[2] as List<Map<String, dynamic>>;
        });
      }
    } catch (_) {}
  }

  Future<void> _refreshRegistration() async {
    try {
      final all = await PmSuryaGharService.repo.fetchRegistrations();
      final updated = all.where((r) => r.id == _reg.id).firstOrNull;
      if (updated != null && mounted) {
        setState(() {
          _reg = updated;
          _selectedWorkflowStatus = updated.registrationStatus;
          _portalRegIdCtrl.text = updated.portalRegistrationId ?? _portalRegIdCtrl.text;
          _registrationProofUrl = updated.registrationProofUrl ?? _registrationProofUrl;
        });
      }
      await _loadAuditAndTransactions();
      widget.onUpdated();
    } catch (_) {}
  }

  Future<void> _uploadRegistrationProof() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: FileType.custom,
      allowedExtensions: PmDocumentType.supportedExtensions,
    );
    if (picked == null || picked.files.isEmpty || picked.files.first.bytes == null) return;
    final f = picked.files.first;
    setState(() => _isSaving = true);
    try {
      final doc = await PmSuryaGharService.repo.uploadCustomerDocument(
        customerId: _reg.customerId,
        consumerNo: _reg.consumerNo,
        fileName: f.name,
        bytes: f.bytes!,
        documentType: PmDocumentType.registrationProof,
      );
      if (mounted) {
        setState(() {
          _registrationProofUrl = doc.fileUrl;
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Registration proof uploaded!'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        _showError('Proof upload failed: $e');
      }
    }
  }

  Future<void> _saveWorkflowAndCompletion() async {
    setState(() => _isSaving = true);
    try {
      await PmSuryaGharService.repo.updateWorkflowStatus(
        registration: _reg,
        newStatus: _selectedWorkflowStatus,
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
          const SnackBar(content: Text('Registration workflow updated.'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _approveLead() async {
    setState(() => _isSaving = true);
    try {
      await PmSuryaGharService.repo.approveLead(
        registration: _reg,
        remarks: _statusRemarksCtrl.text.trim().isEmpty ? null : _statusRemarksCtrl.text.trim(),
      );
      _statusRemarksCtrl.clear();
      await _refreshRegistration();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lead approved for registration!'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveCashDetails() async {
    setState(() => _isSaving = true);
    try {
      await PmSuryaGharService.repo.updateCashDetails(
        registration: _reg,
        quotationAmount: double.tryParse(_quotationCtrl.text.trim()),
        customerAdvance: double.tryParse(_advanceCtrl.text.trim()),
        paymentStatus: _cashPaymentStatus,
        paymentRemarks: _cashRemarksCtrl.text.trim(),
      );
      await _refreshRegistration();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cash payment details saved.'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _addCashReceiptDialog() async {
    final amtCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final remCtrl = TextEditingController();
    String mode = 'Cash';
    DateTime pDate = DateTime.now();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Record Cash Payment Receipt'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Amount Received (Rs.) *'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: 'Payment Mode'),
                  items: ['Cash', 'UPI', 'Bank Transfer', 'Cheque', 'Other']
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setS(() => mode = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'Reference / Receipt No (Unique)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: remCtrl,
                  decoration: const InputDecoration(labelText: 'Remarks'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Payment')),
          ],
        ),
      ),
    );

    if (ok == true) {
      final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
      try {
        await PmSuryaGharService.repo.recordCashPaymentTransaction(
          registration: _reg,
          amount: amt,
          paymentMode: mode,
          paymentDate: pDate,
          referenceNumber: refCtrl.text.trim(),
          remarks: remCtrl.text.trim(),
        );
        await _refreshRegistration();
      } catch (e) {
        _showError(e.toString().replaceAll('Exception: ', ''));
      }
    }
    amtCtrl.dispose();
    refCtrl.dispose();
    remCtrl.dispose();
  }

  Future<void> _saveLoanDetails() async {
    setState(() => _isSaving = true);
    try {
      await PmSuryaGharService.repo.updateLoanDetails(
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
      await _refreshRegistration();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Loan details saved.'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSaving = false);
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
    final statusColor = PmRegistrationStatus.color(_reg.registrationStatus);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 820),
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: statusColor.withValues(alpha: 0.14),
                    child: Icon(Icons.wb_sunny_rounded, color: statusColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_reg.customerName} (${_reg.consumerNo})',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${_reg.villageName}, ${_reg.branchName} • ${_reg.systemCapacity} • ${_reg.mobile}',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      _reg.registrationStatus,
                      style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.canEdit)
                    IconButton(
                      tooltip: 'Edit Customer Details',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) => PmCustomerFormDialog(
                            initial: _reg,
                            branches: widget.branches,
                            villages: widget.villages,
                            staffList: widget.staffList,
                            isSalesPerson: widget.isSalesPerson,
                            salesPersonId: _reg.salesPersonId,
                            salesPersonName: _reg.salesPersonName,
                            onSaved: _refreshRegistration,
                          ),
                        );
                      },
                    ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            TabBar(
              controller: _tabController,
              isScrollable: true,
              tabs: const [
                Tab(icon: Icon(Icons.person_outline), text: 'Overview'),
                Tab(icon: Icon(Icons.folder_copy_outlined), text: 'Documents & Verify'),
                Tab(icon: Icon(Icons.account_tree_outlined), text: 'Workflow & Completion'),
                Tab(icon: Icon(Icons.payments_outlined), text: 'Cash & Loan'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildOverviewTab(),
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: PmBulkDocumentManager(
                      registration: _reg,
                      canEdit: widget.canEdit,
                      canVerify: widget.canManageOfficialStatus,
                      onDocumentsUpdated: _refreshRegistration,
                    ),
                  ),
                  _buildWorkflowTab(),
                  _buildCashAndLoanTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              _infoTile('Customer Name', _reg.customerName),
              _infoTile('Mobile Number', _reg.mobile),
              _infoTile('Consumer Number', _reg.consumerNo),
              _infoTile('DISCOM', _reg.discomName),
              _infoTile('Branch', _reg.branchName),
              _infoTile('Village', _reg.villageName),
              _infoTile('System Capacity', _reg.systemCapacity),
              _infoTile('Assigned Staff', _reg.assignedStaffName ?? 'Unassigned'),
              _infoTile(
                'Lead Source',
                _reg.isSubVendorLead
                    ? 'Sub Vendor${(_reg.subVendorName ?? '').isNotEmpty ? ' (${_reg.subVendorName})' : ''}'
                    : (_reg.isSalesPersonLead
                        ? 'Sales Person${(_reg.salesPersonName ?? '').isNotEmpty ? ' (${_reg.salesPersonName})' : ''}'
                        : 'Office'),
              ),
              _infoTile('Payment Type', _reg.paymentType),
              _infoTile('Document Status', _reg.documentCompletionStatus),
              _infoTile(
                'Doc Received Date',
                _reg.documentReceivedDate != null ? _df.format(_reg.documentReceivedDate!) : '—',
              ),
              _infoTile('Portal Reg ID', _reg.portalRegistrationId ?? '—'),
            ],
          ),
          const SizedBox(height: 16),
          _infoTile('Full Address', _reg.fullAddress, fullWidth: true),
          if (_reg.remarks != null && _reg.remarks!.isNotEmpty) ...[
            const SizedBox(height: 12),
            _infoTile('Remarks', _reg.remarks!, fullWidth: true),
          ],
        ],
      ),
    );
  }

  Widget _infoTile(String label, String value, {bool fullWidth = false}) {
    return SizedBox(
      width: fullWidth ? double.infinity : 220,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 2),
            Text(value.isEmpty ? '—' : value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkflowTab() {
    final portalColor = PmPortalAvailability.statusColor(widget.portalSettings.portalStatus);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: portalColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: portalColor.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.public, color: portalColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Current Portal Availability: ${widget.portalSettings.portalStatus}. '
                    '${widget.portalSettings.isPortalOpen ? "Eligible customers can be registered." : "Keep eligible customers in Waiting for Portal; do not mark registered while closed."}',
                    style: TextStyle(fontWeight: FontWeight.w600, color: portalColor, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (widget.canManageOfficialStatus) ...[
            DropdownButtonFormField<String>(
              initialValue: widget.staffList.any((s) => s.id == _reg.assignedStaffId)
                  ? _reg.assignedStaffId
                  : null,
              decoration: const InputDecoration(
                labelText: 'Assign / Reassign Office Staff',
                prefixIcon: Icon(Icons.assignment_ind_outlined),
              ),
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('Unassigned')),
                ...widget.staffList.map(
                  (s) => DropdownMenuItem<String>(
                    value: s.id,
                    child: Text('${s.fullName} (${s.role})'),
                  ),
                ),
              ],
              onChanged: _isSaving
                  ? null
                  : (staffId) async {
                      final staff = staffId == null
                          ? null
                          : widget.staffList.where((s) => s.id == staffId).firstOrNull;
                      setState(() => _isSaving = true);
                      try {
                        await PmSuryaGharService.repo.assignStaffToLead(
                          registrationId: _reg.id,
                          assignedStaffId: staff?.id,
                          assignedStaffName: staff?.fullName,
                        );
                        await _refreshRegistration();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Lead assigned to ${staff?.fullName ?? 'Unassigned'}.'),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        _showError('Staff assignment failed: $e');
                      } finally {
                        if (mounted) setState(() => _isSaving = false);
                      }
                    },
            ),
            const SizedBox(height: 12),
          ],

          DropdownButtonFormField<String>(
            initialValue: PmRegistrationStatus.allStatuses.contains(_selectedWorkflowStatus)
                ? _selectedWorkflowStatus
                : PmRegistrationStatus.documentsPending,
            decoration: const InputDecoration(labelText: 'Registration Workflow Status'),
            items: PmRegistrationStatus.allStatuses
                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                .toList(),
            onChanged: widget.canManageOfficialStatus
                ? (v) {
                    if (v != null) setState(() => _selectedWorkflowStatus = v);
                  }
                : null,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _statusRemarksCtrl,
            readOnly: !widget.canManageOfficialStatus,
            decoration: const InputDecoration(
              labelText: 'Status Change / Office Remarks',
              hintText: 'Reason or notes for this status transition',
            ),
          ),
          const SizedBox(height: 18),

          const Text(
            'Registration Completion Details (Required before marking Registered Successfully)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _portalRegIdCtrl,
                  readOnly: !widget.canManageOfficialStatus,
                  decoration: const InputDecoration(labelText: 'Portal Registration ID'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: widget.canManageOfficialStatus
                      ? () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _registrationDate ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) setState(() => _registrationDate = picked);
                        }
                      : null,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Registration Date',
                      suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                    child: Text(_registrationDate != null ? _df.format(_registrationDate!) : 'Select date'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Registered By: ${_reg.registeredByName ?? 'Will be recorded on completion'}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              if (widget.canManageOfficialStatus)
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : _uploadRegistrationProof,
                  icon: const Icon(Icons.upload_file, size: 16),
                  label: Text(_registrationProofUrl == null ? 'Upload Proof / Screenshot' : 'Replace Proof'),
                ),
              if (_registrationProofUrl != null && _registrationProofUrl!.isNotEmpty) ...[
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () async {
                    final resolved = await StorageUrlHelper.resolveSignedUrl(
                      PmSuryaGharService.repo.client,
                      rawUrl: _registrationProofUrl,
                    );
                    if (resolved != null && resolved.isNotEmpty) {
                      await launchUrl(Uri.parse(resolved), mode: LaunchMode.externalApplication);
                    }
                  },
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('View Proof'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _finalRemarksCtrl,
            readOnly: !widget.canManageOfficialStatus,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Final / Office Remarks'),
          ),
          const SizedBox(height: 14),
          if (widget.canManageOfficialStatus)
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _isSaving ? null : _saveWorkflowAndCompletion,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save Workflow & Completion Details'),
                ),
                if (_reg.registrationStatus != PmRegistrationStatus.registeredSuccessfully)
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _approveLead,
                    icon: const Icon(Icons.verified_outlined),
                    label: const Text('Approve Lead'),
                  ),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.blueGrey.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Official registration status, verification, and portal confirmation can only be updated by Office Staff or Admin.',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ),

          const SizedBox(height: 20),
          const Text('Registration Status Audit History', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (_statusHistory.isEmpty)
            const Text('No status changes recorded yet.', style: TextStyle(color: Colors.grey))
          else
            ..._statusHistory.map((h) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.timeline, size: 18),
                  title: Text('${h.previousStatus ?? 'Initial'} → ${h.newStatus}'),
                  subtitle: Text(
                    'By: ${h.updatedByName ?? 'System'} • ${h.changedAt != null ? _dtf.format(h.changedAt!.toLocal()) : ''}'
                    '${h.remarks != null && h.remarks!.isNotEmpty ? '\n${h.remarks}' : ''}',
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildCashAndLoanTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Rules: Cash and Loan records are kept strictly separate. '
              'Loan sanction is never counted as disbursement, and expected loan amounts are never counted as received payments.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 16),

          // A. CASH SECTION
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.payments_outlined, color: Color(0xFF059669)),
                      const SizedBox(width: 8),
                      const Text('A. Cash Customer Management', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const Spacer(),
                      if (widget.canEdit && _reg.paymentType == PmPaymentType.cash)
                        OutlinedButton.icon(
                          onPressed: _addCashReceiptDialog,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add Cash Receipt'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _quotationCtrl,
                          keyboardType: TextInputType.number,
                          readOnly: !widget.canEdit,
                          decoration: const InputDecoration(labelText: 'Quotation Amount (Rs.)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _advanceCtrl,
                          keyboardType: TextInputType.number,
                          readOnly: !widget.canEdit,
                          decoration: const InputDecoration(labelText: 'Customer Advance (Rs.)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _cashPaymentStatus,
                          decoration: const InputDecoration(labelText: 'Payment Status'),
                          items: PmLoanStatuses.cashPaymentStatuses
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: widget.canEdit
                              ? (v) {
                                  if (v != null) setState(() => _cashPaymentStatus = v);
                                }
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _infoTile('Total Amount Received', 'Rs. ${_reg.totalAmountReceived.toStringAsFixed(0)}')),
                      const SizedBox(width: 12),
                      Expanded(child: _infoTile('Balance Amount', 'Rs. ${_reg.cashBalanceAmount.toStringAsFixed(0)}')),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _cashRemarksCtrl,
                    readOnly: !widget.canEdit,
                    decoration: const InputDecoration(labelText: 'Payment Remarks'),
                  ),
                  const SizedBox(height: 10),
                  if (widget.canEdit)
                    FilledButton(
                      onPressed: _isSaving ? null : _saveCashDetails,
                      child: const Text('Save as Cash Customer'),
                    ),
                  if (_cashTransactions.isNotEmpty) ...[
                    const Divider(height: 20),
                    const Text('Recorded Cash Receipts (SIYA ONE Payment Ledger)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    ..._cashTransactions.take(10).map((tx) => ListTile(
                          dense: true,
                          title: Text('Rs. ${tx['amount']} • ${tx['payment_mode']} (${tx['payment_date']})'),
                          subtitle: Text('Ref: ${tx['reference_number'] ?? '—'} • ${tx['remarks'] ?? ''}'),
                        )),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // B. LOAN SECTION
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.account_balance_outlined, color: Color(0xFF2563EB)),
                      SizedBox(width: 8),
                      Text('B. Loan Customer Management', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _bankNameCtrl,
                          readOnly: !widget.canEdit,
                          decoration: const InputDecoration(labelText: 'Bank Name'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          onTap: widget.canEdit
                              ? () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _loanAppDate ?? DateTime.now(),
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2035),
                                  );
                                  if (picked != null) setState(() => _loanAppDate = picked);
                                }
                              : null,
                          child: InputDecorator(
                            decoration: const InputDecoration(labelText: 'Loan Application Date'),
                            child: Text(_loanAppDate != null ? _df.format(_loanAppDate!) : 'Select date'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _loanAppStatus,
                          decoration: const InputDecoration(labelText: 'Loan Application Status'),
                          items: PmLoanStatuses.applicationStatuses
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: widget.canEdit
                              ? (v) {
                                  if (v != null) setState(() => _loanAppStatus = v);
                                }
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _appliedLoanCtrl,
                          keyboardType: TextInputType.number,
                          readOnly: !widget.canEdit,
                          decoration: const InputDecoration(labelText: 'Applied Loan Amount (Rs.)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _loanSanctionStatus,
                          decoration: const InputDecoration(labelText: 'Loan Sanction Status'),
                          items: PmLoanStatuses.sanctionStatuses
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: widget.canEdit
                              ? (v) {
                                  if (v != null) setState(() => _loanSanctionStatus = v);
                                }
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _sanctionedLoanCtrl,
                          keyboardType: TextInputType.number,
                          readOnly: !widget.canEdit,
                          decoration: const InputDecoration(labelText: 'Sanctioned Amount (Rs.)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _disbursementStatus,
                          decoration: const InputDecoration(labelText: 'Disbursement Status'),
                          items: PmLoanStatuses.disbursementStatuses
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: widget.canEdit
                              ? (v) {
                                  if (v != null) setState(() => _disbursementStatus = v);
                                }
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _disbursedLoanCtrl,
                          keyboardType: TextInputType.number,
                          readOnly: !widget.canEdit,
                          decoration: const InputDecoration(labelText: 'Disbursed Amount (Rs.)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _infoTile('Pending Loan Amount', 'Rs. ${_reg.pendingLoanAmount.toStringAsFixed(0)}', fullWidth: true),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _loanRemarksCtrl,
                    readOnly: !widget.canEdit,
                    decoration: const InputDecoration(labelText: 'Loan Remarks'),
                  ),
                  const SizedBox(height: 10),
                  if (widget.canEdit)
                    FilledButton(
                      onPressed: _isSaving ? null : _saveLoanDetails,
                      child: const Text('Save as Loan Customer'),
                    ),
                ],
              ),
            ),
          ),

          if (_paymentTypeHistory.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Payment Type Change Audit History', style: TextStyle(fontWeight: FontWeight.bold)),
            ..._paymentTypeHistory.map((h) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.swap_horiz, size: 18),
                  title: Text('${h.previousPaymentType ?? 'Initial'} → ${h.newPaymentType}'),
                  subtitle: Text(
                    'By: ${h.changedByName ?? 'System'} • ${h.changedAt != null ? _dtf.format(h.changedAt!.toLocal()) : ''}',
                  ),
                )),
          ],
        ],
      ),
    );
  }
}
