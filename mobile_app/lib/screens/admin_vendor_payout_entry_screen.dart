import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';

/// Form 4: Sub-Vendor Payment Entry (`vendor_payouts`)
/// Kept strictly separate from Customer Payments, Material Outwards, and Advance Ledger.
class AdminVendorPayoutEntryScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorPayout>? preloadedPayouts;
  final bool skipRoleGateForTest;

  const AdminVendorPayoutEntryScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedAssignments,
    this.preloadedPayouts,
    this.skipRoleGateForTest = false,
  });

  @override
  State<AdminVendorPayoutEntryScreen> createState() =>
      _AdminVendorPayoutEntryScreenState();
}

class _AdminVendorPayoutEntryScreenState
    extends State<AdminVendorPayoutEntryScreen>
    with SingleTickerProviderStateMixin {
  static const List<String> _purposes = [
    'Site Work Payout',
    'Final Settlement Payment',
    'Commission / Labor Payment',
    'Expense Reimbursement',
    'Other Sub-Vendor Payment',
  ];

  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _dateFmt = DateFormat('dd MMM yyyy');
  late TabController _tabController;

  bool _loading = true;
  bool _isSubmitting = false;
  String? _loadError;

  List<SubVendor> _vendors = [];
  List<VendorSiteAssignment> _assignments = [];
  List<VendorPayout> _payouts = [];

  VendorPayout? _editingPayout;
  SubVendor? _selectedVendor;
  VendorSiteAssignment? _selectedSite;
  DateTime _payoutDate = DateTime.now();
  String _paymentMode = 'Bank Transfer';
  String _paymentPurpose = _purposes.first;

  final _amountCtrl = TextEditingController();
  final _utrCtrl = TextEditingController();
  final _bankNameCtrl = TextEditingController();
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
    _bankNameCtrl.dispose();
    _remarksCtrl.dispose();
    _editReasonCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (widget.preloadedVendors != null) {
      setState(() {
        _vendors = widget.preloadedVendors!;
        _assignments = widget.preloadedAssignments ?? [];
        _payouts = widget.preloadedPayouts ?? [];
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
        AdminSubVendorService.fetchAllAssignments(),
        AdminSubVendorService.fetchVendorPayouts(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _assignments = results[1] as List<VendorSiteAssignment>;
        _payouts = results[2] as List<VendorPayout>;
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

  List<VendorSiteAssignment> get _vendorSites => _selectedVendor == null
      ? []
      : _assignments
          .where((a) => a.vendorId == _selectedVendor!.id && a.status.toLowerCase() != 'cancelled')
          .toList();

  void _resetForm() {
    setState(() {
      _editingPayout = null;
      _selectedSite = null;
      _payoutDate = DateTime.now();
      _paymentMode = 'Bank Transfer';
      _paymentPurpose = _purposes.first;
      _amountCtrl.clear();
      _utrCtrl.clear();
      _bankNameCtrl.clear();
      _remarksCtrl.clear();
      _editReasonCtrl.clear();
    });
  }

  void _startEdit(VendorPayout p) {
    final vendor = _vendors.where((v) => v.id == p.vendorId).firstOrNull;
    final site = p.assignmentId == null
        ? null
        : _assignments.where((a) => a.id == p.assignmentId).firstOrNull;
    setState(() {
      _editingPayout = p;
      _selectedVendor = vendor ?? _selectedVendor;
      _selectedSite = site;
      _payoutDate = p.payoutDate;
      _paymentMode = p.paymentMode;
      _paymentPurpose = p.paymentPurpose != null && _purposes.contains(p.paymentPurpose)
          ? p.paymentPurpose!
          : _purposes.first;
      _amountCtrl.text = p.amount.toStringAsFixed(2);
      _utrCtrl.text = p.referenceNumber ?? '';
      _bankNameCtrl.text = p.bankName ?? '';
      _remarksCtrl.text = p.remarks ?? '';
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
    if (_editingPayout != null && _editReasonCtrl.text.trim().isEmpty) {
      _showMsg('Edit reason is required.', isError: true);
      return;
    }

    final confirmed = await showReasonConfirmDialog(
      context,
      title: _editingPayout == null ? 'Save Sub-Vendor Payment' : 'Update Sub-Vendor Payment',
      message: '${_editingPayout == null ? 'Save' : 'Update'} ${_currency.format(amount)} ($_paymentPurpose) to ${_selectedVendor!.name}?',
      confirmLabel: 'Confirm Save',
      confirmColor: kAdminNavy,
      requireReason: false,
    );
    if (confirmed == null) return;

    setState(() => _isSubmitting = true);
    try {
      if (_editingPayout == null) {
        await AdminSubVendorService.createVendorPayout(
          vendor: _selectedVendor!,
          assignmentId: _selectedSite?.id,
          payoutDate: _payoutDate,
          amount: amount,
          paymentMode: _paymentMode,
          referenceNumber: _utrCtrl.text.trim(),
          bankName: _bankNameCtrl.text.trim(),
          paymentPurpose: _paymentPurpose,
          remarks: _remarksCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Sub-Vendor payment ${_currency.format(amount)} saved!');
      } else {
        await AdminSubVendorService.updateVendorPayout(
          existing: _editingPayout!,
          assignmentId: _selectedSite?.id,
          payoutDate: _payoutDate,
          amount: amount,
          paymentMode: _paymentMode,
          referenceNumber: _utrCtrl.text.trim(),
          bankName: _bankNameCtrl.text.trim(),
          paymentPurpose: _paymentPurpose,
          remarks: _remarksCtrl.text.trim(),
          editReason: _editReasonCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Sub-Vendor payment updated cleanly.');
      }
      _resetForm();
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Failed to save Sub-Vendor payment: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleSoftCancel(VendorPayout p) async {
    final reason = await showReasonConfirmDialog(
      context,
      title: 'Cancel Payment (${_currency.format(p.amount)})',
      message: 'Soft-cancels this Sub-Vendor payment and preserves full audit trail.',
      confirmLabel: 'Confirm Cancel',
    );
    if (reason == null) return;
    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.softCancelVendorPayout(existing: p, reason: reason);
      if (!mounted) return;
      _showMsg('Sub-Vendor payment soft-cancelled cleanly.');
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Cancel failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openAudit(VendorPayout p) async {
    final audits = await SubVendorService.fetchTransactionAudits(p.vendorId);
    if (!mounted) return;
    await showAdminEntityAuditSheet(
      context,
      title: 'Audit • Sub-Vendor Payment',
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
        title: const Text('4. Sub-Vendor Payment Entry', style: TextStyle(fontSize: 16.5)),
        actions: [
          if (_editingPayout != null)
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
            Tab(text: _editingPayout == null ? 'New Payment' : 'Edit Payment'),
            Tab(text: 'History (${_payouts.length})'),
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
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFBFDBFE)),
          ),
          child: const Text(
            'Sub-Vendor Payout workflow — updates vendor payout ledger only, kept separate from Customer Payments, Material Outwards, and Advance/Deposit Ledger.',
            style: TextStyle(fontSize: 12, color: kAdminNavy, fontWeight: FontWeight.w500),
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
            if (picked != null) {
              setState(() {
                _selectedVendor = picked;
                _selectedSite = null;
              });
            }
          },
        ),
        const SizedBox(height: 10),

        SearchableSelectorField(
          label: 'Link to Specific Site (Optional)',
          valueText: _selectedSite?.customerName,
          subtitleText: _selectedSite != null ? 'CA: ${_selectedSite!.consumerNo ?? '-'} • ${_selectedSite!.siteCapacityKw} kW' : null,
          placeholder: 'General Vendor Account / All Sites',
          icon: Icons.home_work_outlined,
          onClear: _selectedSite == null ? null : () => setState(() => _selectedSite = null),
          onTap: _selectedVendor == null
              ? null
              : () async {
                  final picked = await showSearchablePickerSheet<VendorSiteAssignment>(
                    context,
                    title: 'Link Site (Optional)',
                    items: _vendorSites,
                    labelOf: (a) => a.customerName ?? 'Site',
                    subtitleOf: (a) => 'CA: ${a.consumerNo ?? '-'} • ${a.siteCapacityKw} kW',
                    keyOf: (a) => a.id,
                    selectedKey: _selectedSite?.id,
                  );
                  if (picked != null) setState(() => _selectedSite = picked);
                },
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: AdminDateField(
                label: 'Payment Date *',
                date: _payoutDate,
                onPicked: (d) => setState(() => _payoutDate = d),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _paymentPurpose,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Payment Purpose / Type *', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                items: _purposes
                    .map((p) => DropdownMenuItem(value: p, child: Text(p, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) => setState(() => _paymentPurpose = v ?? _purposes.first),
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
                  labelText: 'Amount Paid (₹) *',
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
              child: TextField(
                controller: _bankNameCtrl,
                decoration: InputDecoration(labelText: 'Bank Name (Optional)', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _remarksCtrl,
          decoration: InputDecoration(labelText: 'Remarks', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        if (_editingPayout != null) ...[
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
            style: ElevatedButton.styleFrom(backgroundColor: kAdminNavy, foregroundColor: Colors.white),
            icon: _isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded),
            label: Text(_isSubmitting
                ? 'Saving...'
                : (_editingPayout == null ? 'Save Sub-Vendor Payment' : 'Update Sub-Vendor Payment')),
            onPressed: _isSubmitting ? null : _submit,
          ),
        ),
      ],
    );
  }

  Widget _buildHistory() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _payouts.where((p) {
      if (_fromDate != null && p.payoutDate.isBefore(DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day))) return false;
      if (_toDate != null && p.payoutDate.isAfter(DateTime(_toDate!.year, _toDate!.month, _toDate!.day, 23, 59, 59))) return false;
      if (q.isEmpty) return true;
      return '${p.vendorName ?? ''} ${p.customerName ?? ''} ${p.referenceNumber ?? ''} ${p.paymentPurpose ?? ''} ${p.remarks ?? ''}'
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
              ? const Center(child: Text('No Sub-Vendor Payments found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final p = filtered[idx];
                    final isCancelled = p.isCancelled || (p.remarks ?? '').contains('[Cancelled:');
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
                                    '${p.vendorName ?? 'Sub-Vendor'} • ${p.paymentPurpose ?? 'Vendor Payout'}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: kAdminNavy),
                                  ),
                                ),
                                Text(
                                  _currency.format(p.amount),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: isCancelled ? Colors.red : kAdminNavy,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_dateFmt.format(p.payoutDate)} • ${p.paymentMode} • UTR: ${p.referenceNumber ?? '-'} • ${isCancelled ? 'Cancelled' : p.status}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                            ),
                            if (p.customerName != null)
                              Text('Site: ${p.customerName} (CA: ${p.siteConsumerNo ?? '-'})', style: const TextStyle(fontSize: 12)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (!isCancelled)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.edit, size: 15),
                                    label: const Text('Edit'),
                                    onPressed: _isSubmitting ? null : () => _startEdit(p),
                                  ),
                                if (!isCancelled)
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
