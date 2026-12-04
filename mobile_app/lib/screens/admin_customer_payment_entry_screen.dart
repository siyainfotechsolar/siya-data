import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';

/// Form 3: Customer Payment Entry (linked to existing Customer Master, Assigned Site & vendor_customer_payments)
class AdminCustomerPaymentEntryScreen extends StatefulWidget {
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorCustomerPayment>? preloadedPayments;
  final bool skipRoleGateForTest;

  const AdminCustomerPaymentEntryScreen({
    super.key,
    this.preloadedAssignments,
    this.preloadedPayments,
    this.skipRoleGateForTest = false,
  });

  @override
  State<AdminCustomerPaymentEntryScreen> createState() =>
      _AdminCustomerPaymentEntryScreenState();
}

class _AdminCustomerPaymentEntryScreenState
    extends State<AdminCustomerPaymentEntryScreen>
    with SingleTickerProviderStateMixin {
  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _dateFmt = DateFormat('dd MMM yyyy');
  late TabController _tabController;

  bool _loading = true;
  bool _isSubmitting = false;
  String? _loadError;

  List<VendorSiteAssignment> _assignments = [];
  List<VendorCustomerPayment> _payments = [];

  VendorCustomerPayment? _editingPayment;
  VendorSiteAssignment? _selectedAssignment;
  DateTime _paymentDate = DateTime.now();
  String _paymentType = 'CASH'; // 'CASH' or 'BANK_LOAN'
  String _paymentStage = 'PARTIAL';
  String _paymentMode = 'Bank Transfer';

  final _receiptCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _utrCtrl = TextEditingController();
  final _bankNameCtrl = TextEditingController();
  final _loanAppIdCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final _editReasonCtrl = TextEditingController();

  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  DateTime? _fromDate;
  DateTime? _toDate;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _receiptCtrl.dispose();
    _amountCtrl.dispose();
    _utrCtrl.dispose();
    _bankNameCtrl.dispose();
    _loanAppIdCtrl.dispose();
    _remarksCtrl.dispose();
    _editReasonCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (widget.preloadedAssignments != null) {
      setState(() {
        _assignments = widget.preloadedAssignments!;
        _payments = widget.preloadedPayments ?? [];
        _selectedAssignment ??= _activeAssignments.isNotEmpty ? _activeAssignments.first : null;
        _loading = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      if (!widget.skipRoleGateForTest) {
        await AdminSubVendorService.requireAdminRole();
      }
      final results = await Future.wait([
        AdminSubVendorService.fetchAllAssignments(),
        AdminSubVendorService.fetchCustomerPayments(),
      ]);
      if (!mounted) return;
      setState(() {
        _assignments = results[0] as List<VendorSiteAssignment>;
        _payments = results[1] as List<VendorCustomerPayment>;
        if (_selectedAssignment != null) {
          _selectedAssignment = _assignments.where((a) => a.id == _selectedAssignment!.id).firstOrNull;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
        _loading = false;
      });
    }
  }

  List<VendorSiteAssignment> get _activeAssignments =>
      _assignments.where((a) => a.status.toLowerCase() != 'cancelled').toList();

  void _resetForm() {
    setState(() {
      _editingPayment = null;
      _paymentDate = DateTime.now();
      _paymentType = 'CASH';
      _paymentStage = 'PARTIAL';
      _paymentMode = 'Bank Transfer';
      _receiptCtrl.clear();
      _amountCtrl.clear();
      _utrCtrl.clear();
      _bankNameCtrl.clear();
      _loanAppIdCtrl.clear();
      _remarksCtrl.clear();
      _editReasonCtrl.clear();
    });
  }

  void _startEdit(VendorCustomerPayment p) {
    final assignment = _assignments.where((a) => a.id == p.assignmentId).firstOrNull;
    setState(() {
      _editingPayment = p;
      _selectedAssignment = assignment ?? _selectedAssignment;
      _paymentDate = p.paymentDate;
      _paymentType = p.paymentType;
      _paymentStage = p.paymentStage;
      _paymentMode = p.paymentMode;
      _receiptCtrl.text = p.receiptNumber ?? '';
      _amountCtrl.text = p.amount.toStringAsFixed(2);
      _utrCtrl.text = p.referenceNumber ?? '';
      _bankNameCtrl.text = p.bankName ?? '';
      _loanAppIdCtrl.text = p.loanApplicationId ?? '';
      _remarksCtrl.text = p.remarks ?? '';
      _editReasonCtrl.clear();
    });
    _tabController.animateTo(0);
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (_selectedAssignment == null) {
      _showMsg('Please select a Customer / Assigned Site.', isError: true);
      return;
    }
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0.0;
    if (amount <= 0) {
      _showMsg('Please enter an Amount Received greater than zero.', isError: true);
      return;
    }
    if (_editingPayment != null && _editReasonCtrl.text.trim().isEmpty) {
      _showMsg('Please enter an edit reason.', isError: true);
      return;
    }

    final confirmed = await showReasonConfirmDialog(
      context,
      title: _editingPayment == null ? 'Save Customer Payment' : 'Update Customer Payment',
      message: '${_editingPayment == null ? 'Record' : 'Update'} ${_currency.format(amount)} from ${_selectedAssignment!.customerName ?? 'Customer'} (CA: ${_selectedAssignment!.consumerNo ?? '-'})?',
      confirmLabel: 'Confirm Save',
      confirmColor: kAdminGreen,
      requireReason: false,
    );
    if (confirmed == null) return;

    setState(() => _isSubmitting = true);
    try {
      if (_editingPayment == null) {
        await AdminSubVendorService.createCustomerPayment(
          assignment: _selectedAssignment!,
          paymentDate: _paymentDate,
          receiptNumber: _receiptCtrl.text.trim(),
          amount: amount,
          paymentType: _paymentType,
          paymentStage: _paymentStage,
          paymentMode: _paymentMode,
          referenceNumber: _utrCtrl.text.trim(),
          bankName: _bankNameCtrl.text.trim(),
          loanApplicationId: _loanAppIdCtrl.text.trim(),
          remarks: _remarksCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Customer payment ${_currency.format(amount)} saved & site balances updated!');
      } else {
        await AdminSubVendorService.updateCustomerPayment(
          existing: _editingPayment!,
          assignment: _selectedAssignment!,
          paymentDate: _paymentDate,
          receiptNumber: _receiptCtrl.text.trim(),
          amount: amount,
          paymentType: _paymentType,
          paymentStage: _paymentStage,
          paymentMode: _paymentMode,
          referenceNumber: _utrCtrl.text.trim(),
          bankName: _bankNameCtrl.text.trim(),
          loanApplicationId: _loanAppIdCtrl.text.trim(),
          remarks: _remarksCtrl.text.trim(),
          editReason: _editReasonCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Customer payment updated cleanly.');
      }
      _resetForm();
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Failed to save Customer Payment: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleSoftCancel(VendorCustomerPayment p) async {
    final reason = await showReasonConfirmDialog(
      context,
      title: 'Cancel Payment (${_currency.format(p.amount)})',
      message: 'Soft-cancels this customer payment (status Rejected) and recalculates customer balance automatically.',
      confirmLabel: 'Confirm Cancel',
    );
    if (reason == null) return;
    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.softCancelCustomerPayment(existing: p, reason: reason);
      if (!mounted) return;
      _showMsg('Customer payment soft-cancelled cleanly.');
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Cancel failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openAudit(VendorCustomerPayment p) async {
    final audits = await SubVendorService.fetchTransactionAudits(p.vendorId);
    if (!mounted) return;
    await showAdminEntityAuditSheet(
      context,
      title: 'Audit • Customer Payment',
      audits: audits.where((a) => a.entityId == p.id).toList(),
    );
  }

  void _showMsg(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: isError ? Colors.red.shade700 : kAdminGreen),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kAdminNavy,
        foregroundColor: Colors.white,
        title: const Text('3. Customer Payment Entry', style: TextStyle(fontSize: 16.5)),
        actions: [
          if (_editingPayment != null)
            TextButton.icon(
              onPressed: _resetForm,
              icon: const Icon(Icons.add_circle_outline, color: Colors.white, size: 18),
              label: const Text('New', style: TextStyle(color: Colors.white)),
            ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadData),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(text: _editingPayment == null ? 'New Payment' : 'Edit Payment'),
            Tab(text: 'History (${_payments.length})'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Error: $_loadError', style: const TextStyle(color: Colors.red))))
              : TabBarView(
                  controller: _tabController,
                  children: [_buildForm(), _buildHistory()],
                ),
    );
  }

  Widget _buildForm() {
    final a = _selectedAssignment;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SearchableSelectorField(
          label: 'Select Customer & Assigned Site *',
          valueText: a?.customerName,
          subtitleText: a == null
              ? null
              : 'CA: ${a.consumerNo ?? '-'} • Vendor: ${a.vendorName ?? '-'} • Pending: ${_currency.format(a.effectiveCustomerOutstanding)}',
          placeholder: 'Tap to search Customer / CA No / Sub-Vendor...',
          icon: Icons.person_search_outlined,
          onTap: () async {
            final picked = await showSearchablePickerSheet<VendorSiteAssignment>(
              context,
              title: 'Select Customer Site',
              items: _activeAssignments,
              labelOf: (x) => '${x.customerName ?? 'Customer'} (CA: ${x.consumerNo ?? '-'})',
              subtitleOf: (x) => 'Vendor: ${x.vendorName ?? '-'} • Site: ${_currency.format(x.effectiveSiteAmount)} • Pending: ${_currency.format(x.effectiveCustomerOutstanding)}',
              keyOf: (x) => x.id,
              selectedKey: a?.id,
            );
            if (picked != null) setState(() => _selectedAssignment = picked);
          },
        ),
        if (a != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Column(
              children: [
                adminSummaryRow('Sub-Vendor:', a.vendorName ?? '-'),
                adminSummaryRow('Total Quotation:', _currency.format(a.effectiveSiteAmount)),
                adminSummaryRow('Total Received:', _currency.format(a.effectiveReceivedAmount), color: kAdminGreen),
                adminSummaryRow('Pending Customer Balance:', _currency.format(a.effectiveCustomerOutstanding), bold: true, color: kAdminNavy),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),

        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'CASH', label: Text('Cash / Customer Direct')),
            ButtonSegment(value: 'BANK_LOAN', label: Text('Bank Loan Credit')),
          ],
          selected: {_paymentType},
          onSelectionChanged: (s) => setState(() {
            _paymentType = s.first;
            if (_paymentType == 'BANK_LOAN') {
              _paymentStage = 'LOAN_CREDIT';
              _paymentMode = 'NEFT/RTGS';
            } else {
              _paymentStage = 'PARTIAL';
            }
          }),
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: AdminDateField(
                label: 'Payment Date *',
                date: _paymentDate,
                onPicked: (d) => setState(() => _paymentDate = d),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _receiptCtrl,
                decoration: InputDecoration(labelText: 'Receipt / Tx ID', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount Received (₹) *',
                  prefixText: '₹ ',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: ['Bank Transfer', 'NEFT/RTGS', 'UPI', 'Cheque', 'Cash'].contains(_paymentMode) ? _paymentMode : 'Bank Transfer',
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Payment Mode', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                items: const [
                  DropdownMenuItem(value: 'Bank Transfer', child: Text('Bank Transfer')),
                  DropdownMenuItem(value: 'NEFT/RTGS', child: Text('NEFT/RTGS')),
                  DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                  DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                ],
                onChanged: (v) => setState(() => _paymentMode = v ?? 'Bank Transfer'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _utrCtrl,
                decoration: InputDecoration(labelText: 'UTR / Reference Number', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: ['ADVANCE', 'PARTIAL', 'FINAL', 'LOAN_CREDIT'].contains(_paymentStage) ? _paymentStage : 'PARTIAL',
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Payment Stage', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                items: const [
                  DropdownMenuItem(value: 'ADVANCE', child: Text('Advance')),
                  DropdownMenuItem(value: 'PARTIAL', child: Text('Partial')),
                  DropdownMenuItem(value: 'FINAL', child: Text('Final')),
                  DropdownMenuItem(value: 'LOAN_CREDIT', child: Text('Loan Credit')),
                ],
                onChanged: (v) => setState(() => _paymentStage = v ?? 'PARTIAL'),
              ),
            ),
          ],
        ),
        if (_paymentType == 'BANK_LOAN') ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _bankNameCtrl,
                  decoration: InputDecoration(labelText: 'Bank Name', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _loanAppIdCtrl,
                  decoration: InputDecoration(labelText: 'Loan App ID', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _remarksCtrl,
          decoration: InputDecoration(labelText: 'Remarks', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        if (_editingPayment != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _editReasonCtrl,
            decoration: InputDecoration(labelText: 'Edit Reason (Required) *', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
          ),
        ],
        const SizedBox(height: 16),

        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: kAdminGreen, foregroundColor: Colors.white),
            icon: _isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded),
            label: Text(_isSubmitting
                ? 'Saving...'
                : (_editingPayment == null ? 'Save Customer Payment' : 'Update Customer Payment')),
            onPressed: _isSubmitting ? null : _submit,
          ),
        ),
      ],
    );
  }

  Widget _buildHistory() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _payments.where((p) {
      if (_fromDate != null && p.paymentDate.isBefore(DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day))) return false;
      if (_toDate != null && p.paymentDate.isAfter(DateTime(_toDate!.year, _toDate!.month, _toDate!.day, 23, 59, 59))) return false;
      if (q.isEmpty) return true;
      return '${p.customerName ?? ''} ${p.consumerNo ?? ''} ${p.vendorName ?? ''} ${p.receiptNumber ?? ''} ${p.referenceNumber ?? ''} ${p.remarks ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      children: [
        AdminHistoryFilterBar(
          searchController: _searchCtrl,
          onSearchChanged: (v) => setState(() => _searchQuery = v),
          fromDate: _fromDate,
          toDate: _toDate,
          onFromDateChanged: (d) => setState(() => _fromDate = d),
          onToDateChanged: (d) => setState(() => _toDate = d),
          onClearFilters: () => setState(() {
            _searchCtrl.clear();
            _searchQuery = '';
            _fromDate = null;
            _toDate = null;
          }),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Customer Payments found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final p = filtered[idx];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${p.customerName ?? 'Customer'} (CA: ${p.consumerNo ?? '-'})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: kAdminNavy),
                                  ),
                                ),
                                Text(
                                  _currency.format(p.amount),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: p.isCancelled ? Colors.red : kAdminGreen,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_dateFmt.format(p.paymentDate)} • ${p.paymentType} (${p.paymentStage}) • ${p.paymentMode} • UTR: ${p.referenceNumber ?? '-'} • ${p.status}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                            ),
                            if (p.receiptNumber != null && p.receiptNumber!.isNotEmpty)
                              Text('Receipt ID: ${p.receiptNumber}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (!p.isCancelled)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.edit, size: 15),
                                    label: const Text('Edit'),
                                    onPressed: _isSubmitting ? null : () => _startEdit(p),
                                  ),
                                if (!p.isCancelled)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                                    icon: const Icon(Icons.cancel_outlined, size: 15),
                                    label: const Text('Cancel'),
                                    onPressed: _isSubmitting ? null : () => _handleSoftCancel(p),
                                  ),
                                TextButton.icon(
                                  icon: const Icon(Icons.history, size: 15),
                                  label: const Text('Audit'),
                                  onPressed: () => _openAudit(p),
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
    );
  }
}
