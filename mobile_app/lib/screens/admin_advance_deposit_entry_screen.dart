import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';

/// Form 6: Advance / Deposit Entry
/// Updates ONLY the Advance/Deposit Ledger (`ADVANCE_GIVEN` / `ADVANCE_REFUND`),
/// strictly separated from Material Receivable and Customer Payments.
class AdminAdvanceDepositEntryScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<SubVendorAccountLedgerEntry>? preloadedAdvanceEntries;
  final bool skipRoleGateForTest;

  const AdminAdvanceDepositEntryScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedAdvanceEntries,
    this.skipRoleGateForTest = false,
  });

  @override
  State<AdminAdvanceDepositEntryScreen> createState() =>
      _AdminAdvanceDepositEntryScreenState();
}

class _AdminAdvanceDepositEntryScreenState
    extends State<AdminAdvanceDepositEntryScreen>
    with SingleTickerProviderStateMixin {
  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _dateFmt = DateFormat('dd MMM yyyy');
  late TabController _tabController;

  bool _loading = true;
  bool _isSubmitting = false;
  String? _loadError;

  List<SubVendor> _vendors = [];
  List<SubVendorAccountLedgerEntry> _entries = [];

  SubVendorAccountLedgerEntry? _editingEntry;
  SubVendor? _selectedVendor;
  DateTime _txDate = DateTime.now();
  String _txType = 'ADVANCE_GIVEN'; // 'ADVANCE_GIVEN' | 'ADVANCE_REFUND'
  String _paymentMode = 'Bank Transfer';

  final _amountCtrl = TextEditingController();
  final _utrCtrl = TextEditingController();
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
    _amountCtrl.dispose();
    _utrCtrl.dispose();
    _remarksCtrl.dispose();
    _editReasonCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (widget.preloadedVendors != null) {
      setState(() {
        _vendors = widget.preloadedVendors!;
        _entries = widget.preloadedAdvanceEntries ?? [];
        _selectedVendor ??= _vendors.isNotEmpty ? _vendors.first : null;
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
        AdminSubVendorService.fetchVendors(activeOnly: true),
        AdminSubVendorService.fetchAdvanceLedgerEntries(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _entries = results[1] as List<SubVendorAccountLedgerEntry>;
        if (_selectedVendor != null) {
          _selectedVendor = _vendors.where((v) => v.id == _selectedVendor!.id).firstOrNull;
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

  void _resetForm() {
    setState(() {
      _editingEntry = null;
      _txDate = DateTime.now();
      _txType = 'ADVANCE_GIVEN';
      _paymentMode = 'Bank Transfer';
      _amountCtrl.clear();
      _utrCtrl.clear();
      _remarksCtrl.clear();
      _editReasonCtrl.clear();
    });
  }

  void _startEdit(SubVendorAccountLedgerEntry e) {
    final vendor = _vendors.where((v) => v.id == e.vendorId).firstOrNull;
    setState(() {
      _editingEntry = e;
      _selectedVendor = vendor ?? _selectedVendor;
      _txDate = e.transactionDate;
      _txType = e.transactionType.toUpperCase() == 'ADVANCE_REFUND' ? 'ADVANCE_REFUND' : 'ADVANCE_GIVEN';
      _paymentMode = e.paymentMode;
      final amt = e.debitAmount > 0 ? e.debitAmount : e.creditAmount;
      _amountCtrl.text = amt.toStringAsFixed(2);
      _utrCtrl.text = e.referenceNumber == '-' ? '' : e.referenceNumber;
      _remarksCtrl.text = e.remarks ?? '';
      _editReasonCtrl.clear();
    });
    _tabController.animateTo(0);
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (_selectedVendor == null) {
      _showMsg('Please select a Sub-Vendor.', isError: true);
      return;
    }
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0.0;
    if (amount <= 0) {
      _showMsg('Please enter an amount greater than zero.', isError: true);
      return;
    }
    if (_editingEntry != null && _editReasonCtrl.text.trim().isEmpty) {
      _showMsg('Edit reason is required.', isError: true);
      return;
    }

    final isGiven = _txType == 'ADVANCE_GIVEN';
    final confirmed = await showReasonConfirmDialog(
      context,
      title: isGiven ? 'Record Advance Given' : 'Record Advance / Deposit Refund',
      message: '${isGiven ? 'Advance Given' : 'Advance Refund Received'} of ${_currency.format(amount)} for ${_selectedVendor!.name} (Advance Ledger ONLY)?',
      confirmLabel: 'Confirm Save',
      confirmColor: isGiven ? kAdminAmber : Colors.teal,
      requireReason: false,
    );
    if (confirmed == null) return;

    setState(() => _isSubmitting = true);
    try {
      if (_editingEntry == null) {
        await AdminSubVendorService.createAdvanceEntry(
          vendor: _selectedVendor!,
          transactionDate: _txDate,
          transactionType: _txType,
          amount: amount,
          paymentMode: _paymentMode,
          referenceNumber: _utrCtrl.text.trim(),
          remarks: _remarksCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('${isGiven ? 'Advance Given' : 'Advance Refund'} saved in Advance Ledger!');
      } else {
        await AdminSubVendorService.updateAdvanceEntry(
          existing: _editingEntry!,
          transactionDate: _txDate,
          transactionType: _txType,
          amount: amount,
          paymentMode: _paymentMode,
          referenceNumber: _utrCtrl.text.trim(),
          remarks: _remarksCtrl.text.trim(),
          editReason: _editReasonCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Advance entry updated with audit trail.');
      }
      _resetForm();
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Failed to save Advance entry: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleSoftCancel(SubVendorAccountLedgerEntry e) async {
    final reason = await showReasonConfirmDialog(
      context,
      title: 'Cancel Advance Entry',
      message: 'Soft-cancels this Advance Ledger entry and recalculates Advance Balance cleanly.',
      confirmLabel: 'Confirm Cancel',
    );
    if (reason == null) return;
    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.softCancelAdvanceEntry(existing: e, reason: reason);
      if (!mounted) return;
      _showMsg('Advance entry soft-cancelled.');
      await _loadData();
    } catch (err) {
      if (mounted) _showMsg('Cancel failed: $err', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openAudit(SubVendorAccountLedgerEntry e) async {
    final audits = await SubVendorService.fetchTransactionAudits(e.vendorId);
    if (!mounted) return;
    await showAdminEntityAuditSheet(
      context,
      title: 'Audit • Advance Ledger',
      audits: audits.where((a) => a.entityId == e.id).toList(),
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
        title: const Text('6. Advance / Deposit Entry', style: TextStyle(fontSize: 16.5)),
        actions: [
          if (_editingEntry != null)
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
            Tab(text: _editingEntry == null ? 'New Advance Entry' : 'Edit Advance'),
            Tab(text: 'Advance Ledger (${_entries.length})'),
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
    final vendorEntries = _selectedVendor == null
        ? const <SubVendorAccountLedgerEntry>[]
        : _entries.where((e) => e.vendorId == _selectedVendor!.id && e.isActive).toList();
    final totalGiven = vendorEntries
        .where((e) => e.transactionType.toUpperCase() == 'ADVANCE_GIVEN')
        .fold<double>(0.0, (s, e) => s + (e.debitAmount > 0 ? e.debitAmount : e.creditAmount));
    final totalRefund = vendorEntries
        .where((e) => e.transactionType.toUpperCase() == 'ADVANCE_REFUND')
        .fold<double>(0.0, (s, e) => s + (e.creditAmount > 0 ? e.creditAmount : e.debitAmount));
    final netAdvance = SubVendorFinancialEngine.round2(totalGiven - totalRefund);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFA7F3D0)),
          ),
          child: const Text(
            'Updates ONLY the Sub-Vendor Advance/Deposit Ledger — strictly separated from Material Receivable and Customer Payments.',
            style: TextStyle(fontSize: 12, color: kAdminGreen, fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(height: 12),

        SearchableSelectorField(
          label: 'Select Sub-Vendor *',
          valueText: _selectedVendor?.name,
          subtitleText: _selectedVendor?.vendorCode,
          onTap: () async {
            final picked = await showSearchablePickerSheet<SubVendor>(
              context,
              title: 'Select Sub-Vendor',
              items: _vendors,
              labelOf: (v) => v.name,
              subtitleOf: (v) => '${v.vendorCode} • ${v.mobile}',
              keyOf: (v) => v.id,
              selectedKey: _selectedVendor?.id,
            );
            if (picked != null) setState(() => _selectedVendor = picked);
          },
        ),
        if (_selectedVendor != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
            child: Column(
              children: [
                adminSummaryRow('Total Advance Given:', _currency.format(totalGiven), color: kAdminAmber),
                adminSummaryRow('Total Advance Refunds:', _currency.format(totalRefund), color: kAdminGreen),
                const Divider(height: 10),
                adminSummaryRow('Net Advance / Deposit Balance:', _currency.format(netAdvance), bold: true, color: kAdminNavy),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),

        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'ADVANCE_GIVEN', label: Text('Advance Given')),
            ButtonSegment(value: 'ADVANCE_REFUND', label: Text('Refund Received')),
          ],
          selected: {_txType},
          onSelectionChanged: (s) => setState(() => _txType = s.first),
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: AdminDateField(
                label: 'Transaction Date *',
                date: _txDate,
                onPicked: (d) => setState(() => _txDate = d),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount (₹) *',
                  prefixText: '₹ ',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _utrCtrl,
                decoration: InputDecoration(labelText: 'UTR / Reference Number', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _remarksCtrl,
          decoration: InputDecoration(labelText: 'Remarks', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        if (_editingEntry != null) ...[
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
            style: ElevatedButton.styleFrom(
              backgroundColor: _txType == 'ADVANCE_GIVEN' ? kAdminAmber : kAdminGreen,
              foregroundColor: Colors.white,
            ),
            icon: _isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded),
            label: Text(_isSubmitting
                ? 'Saving...'
                : (_editingEntry == null ? 'Save Advance / Deposit Entry' : 'Update Advance Entry')),
            onPressed: _isSubmitting ? null : _submit,
          ),
        ),
      ],
    );
  }

  Widget _buildHistory() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _entries.where((e) {
      if (_fromDate != null && e.transactionDate.isBefore(DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day))) return false;
      if (_toDate != null && e.transactionDate.isAfter(DateTime(_toDate!.year, _toDate!.month, _toDate!.day, 23, 59, 59))) return false;
      if (q.isEmpty) return true;
      return '${e.vendorName} ${e.transactionType} ${e.referenceNumber} ${e.particulars} ${e.remarks ?? ''}'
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
              ? const Center(child: Text('No Advance / Deposit entries found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final e = filtered[idx];
                    final amt = e.debitAmount > 0 ? e.debitAmount : e.creditAmount;
                    final isGiven = e.transactionType.toUpperCase() == 'ADVANCE_GIVEN';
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
                                    '${e.vendorName} • ${isGiven ? 'Advance Given' : 'Advance Refund Received'}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: kAdminNavy),
                                  ),
                                ),
                                Text(
                                  _currency.format(amt),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: e.isCancelled ? Colors.red : (isGiven ? kAdminAmber : kAdminGreen),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_dateFmt.format(e.transactionDate)} • ${e.paymentMode} • UTR: ${e.referenceNumber} • ${e.status}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                            ),
                            if (e.remarks != null && e.remarks!.isNotEmpty)
                              Text(e.remarks!, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (!e.isCancelled)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.edit, size: 15),
                                    label: const Text('Edit'),
                                    onPressed: _isSubmitting ? null : () => _startEdit(e),
                                  ),
                                if (!e.isCancelled)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                                    icon: const Icon(Icons.cancel_outlined, size: 15),
                                    label: const Text('Cancel'),
                                    onPressed: _isSubmitting ? null : () => _handleSoftCancel(e),
                                  ),
                                TextButton.icon(
                                  icon: const Icon(Icons.history, size: 15),
                                  label: const Text('Audit'),
                                  onPressed: () => _openAudit(e),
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
