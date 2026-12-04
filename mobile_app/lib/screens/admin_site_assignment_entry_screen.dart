import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';

/// Form 5: Site Assignment Entry (Assign / Reassign Customer Site to Sub-Vendor + Audit History)
class AdminSiteAssignmentEntryScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<ConsumerSiteOption>? preloadedCustomers;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<VendorMaterialTransaction>? preloadedMaterials;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final bool skipRoleGateForTest;

  const AdminSiteAssignmentEntryScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedCustomers,
    this.preloadedAssignments,
    this.preloadedMaterials,
    this.preloadedOutwards,
    this.skipRoleGateForTest = false,
  });

  @override
  State<AdminSiteAssignmentEntryScreen> createState() =>
      _AdminSiteAssignmentEntryScreenState();
}

class _AdminSiteAssignmentEntryScreenState
    extends State<AdminSiteAssignmentEntryScreen>
    with SingleTickerProviderStateMixin {
  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _dateFmt = DateFormat('dd MMM yyyy');
  late TabController _tabController;

  bool _loading = true;
  bool _isSubmitting = false;
  String? _loadError;

  List<SubVendor> _vendors = [];
  List<ConsumerSiteOption> _customers = [];
  List<VendorSiteAssignment> _assignments = [];
  List<VendorMaterialTransaction> _materials = [];
  List<SubVendorMaterialOutward> _outwards = [];
  bool _onlyUnissued = false;

  VendorSiteAssignment? _editingAssignment;
  SubVendor? _selectedVendor;
  ConsumerSiteOption? _selectedCustomer;
  DateTime _assignedDate = DateTime.now();

  final _capacityCtrl = TextEditingController(text: '3.0');
  final _rateCtrl = TextEditingController(text: '1000');
  final _expensesCtrl = TextEditingController(text: '0');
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
    _capacityCtrl.dispose();
    _rateCtrl.dispose();
    _expensesCtrl.dispose();
    _remarksCtrl.dispose();
    _editReasonCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (widget.preloadedVendors != null) {
      setState(() {
        _vendors = widget.preloadedVendors!;
        _customers = widget.preloadedCustomers ?? [];
        _assignments = widget.preloadedAssignments ?? [];
        _materials = widget.preloadedMaterials ?? [];
        _outwards = widget.preloadedOutwards ?? [];
        _selectedVendor ??= _vendors.isNotEmpty ? _vendors.first : null;
        if (_selectedVendor != null) {
          _rateCtrl.text = _selectedVendor!.defaultRatePerKw.toStringAsFixed(0);
        }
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
        AdminSubVendorService.fetchCustomers(),
        AdminSubVendorService.fetchAllAssignments(),
        AdminSubVendorService.fetchMaterialTransactions(),
        AdminSubVendorService.fetchOutwards(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _customers = results[1] as List<ConsumerSiteOption>;
        _assignments = results[2] as List<VendorSiteAssignment>;
        _materials = results[3] as List<VendorMaterialTransaction>;
        _outwards = results[4] as List<SubVendorMaterialOutward>;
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
      _editingAssignment = null;
      _selectedCustomer = null;
      _assignedDate = DateTime.now();
      _capacityCtrl.text = '3.0';
      _rateCtrl.text = (_selectedVendor?.defaultRatePerKw ?? 1000.0).toStringAsFixed(0);
      _expensesCtrl.text = '0';
      _remarksCtrl.clear();
      _editReasonCtrl.clear();
    });
  }

  void _startEdit(VendorSiteAssignment a) {
    final vendor = _vendors.where((v) => v.id == a.vendorId).firstOrNull;
    final cust = _customers.where((c) => c.id == a.customerId).firstOrNull ??
        ConsumerSiteOption(
          id: a.customerId,
          name: a.customerName ?? 'Customer',
          consumerNo: a.consumerNo ?? '',
          capacityKw: a.siteCapacityKw,
        );
    setState(() {
      _editingAssignment = a;
      _selectedVendor = vendor ?? _selectedVendor;
      _selectedCustomer = cust;
      _assignedDate = a.assignedDate;
      _capacityCtrl.text = a.siteCapacityKw.toStringAsFixed(2);
      _rateCtrl.text = a.ratePerKw.toStringAsFixed(2);
      _expensesCtrl.text = a.otherExpenses.toStringAsFixed(2);
      _remarksCtrl.text = a.notes ?? '';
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
    if (_selectedCustomer == null) {
      _showMsg('Please select a Customer / Site.', isError: true);
      return;
    }
    final cap = double.tryParse(_capacityCtrl.text.trim()) ?? 0.0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? -1.0;
    final exp = double.tryParse(_expensesCtrl.text.trim()) ?? 0.0;
    if (cap <= 0) {
      _showMsg('Site capacity must be greater than 0 kW.', isError: true);
      return;
    }
    if (rate < 0) {
      _showMsg('Rate per kW cannot be negative.', isError: true);
      return;
    }

    if (_editingAssignment != null) {
      if (_editReasonCtrl.text.trim().isEmpty) {
        _showMsg('Please enter an edit reason.', isError: true);
        return;
      }
      setState(() => _isSubmitting = true);
      try {
        await AdminSubVendorService.updateSiteAssignment(
          existing: _editingAssignment!,
          assignedDate: _assignedDate,
          siteCapacityKw: cap,
          ratePerKw: rate,
          otherExpenses: exp,
          notes: _remarksCtrl.text.trim(),
          editReason: _editReasonCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Site assignment updated cleanly.');
        _resetForm();
        await _loadData();
      } catch (e) {
        if (mounted) _showMsg('Update failed: $e', isError: true);
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
      return;
    }

    final check = AdminSubVendorService.classifySiteAssignment(
      vendorId: _selectedVendor!.id,
      customerId: _selectedCustomer!.id,
      allAssignments: _assignments,
    );

    if (check.kind == SiteAssignmentCheckKind.duplicateSameVendor) {
      _showMsg(
        'Duplicate prevented: ${_selectedCustomer!.displayLabel} is already actively assigned to ${_selectedVendor!.name}.',
        isError: true,
      );
      return;
    }

    bool allowReassign = false;
    if (check.kind == SiteAssignmentCheckKind.reassignOtherVendor) {
      final oldVendor = check.conflictingAssignment?.vendorName ?? 'another Sub-Vendor';
      final confirm = await showReasonConfirmDialog(
        context,
        title: 'Reassign Site to ${_selectedVendor!.name}?',
        message: 'Site ${_selectedCustomer!.displayLabel} is currently assigned to "$oldVendor". '
            'Reassigning will cancel "$oldVendor"\'s active assignment, move it to ${_selectedVendor!.name}\'s My Sites, and log complete history.',
        confirmLabel: 'Confirm Reassign',
        confirmColor: kAdminAmber,
        requireReason: false,
      );
      if (confirm == null) return;
      allowReassign = true;
    } else {
      final confirm = await showReasonConfirmDialog(
        context,
        title: 'Assign Site to ${_selectedVendor!.name}',
        message: 'Assign ${_selectedCustomer!.displayLabel} (${cap.toStringAsFixed(2)} kW) to ${_selectedVendor!.name}?',
        confirmLabel: 'Assign Site',
        confirmColor: kAdminNavy,
        requireReason: false,
      );
      if (confirm == null) return;
    }

    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.assignOrReassignSite(
        vendor: _selectedVendor!,
        customer: _selectedCustomer!,
        assignedDate: _assignedDate,
        siteCapacityKw: cap,
        ratePerKw: rate,
        otherExpenses: exp,
        remarks: _remarksCtrl.text.trim(),
        allowReassign: allowReassign,
        allAssignments: _assignments,
      );
      if (!mounted) return;
      _showMsg(allowReassign
          ? 'Site reassigned to ${_selectedVendor!.name} with audit history!'
          : 'Site assigned to ${_selectedVendor!.name}!');
      _resetForm();
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Assignment failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleCancelAssignment(VendorSiteAssignment a) async {
    final reason = await showReasonConfirmDialog(
      context,
      title: 'Unassign Site (${a.customerName ?? 'Site'})',
      message: 'Unassigns this site from ${a.vendorName ?? 'Sub-Vendor'}\'s active My Sites while keeping audit & financial history intact.',
      confirmLabel: 'Confirm Unassign',
    );
    if (reason == null) return;
    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.softCancelSiteAssignment(existing: a, reason: reason);
      if (!mounted) return;
      _showMsg('Site unassigned cleanly with audit trail.');
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Unassign failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openAudit(VendorSiteAssignment a) async {
    final audits = await SubVendorService.fetchTransactionAudits(a.vendorId);
    if (!mounted) return;
    await showAdminEntityAuditSheet(
      context,
      title: 'Assignment Audit • ${a.customerName ?? 'Site'}',
      audits: audits.where((x) => x.entityType == 'SITE_ASSIGNMENT').toList(),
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
        title: const Text('5. Site Assignment Entry', style: TextStyle(fontSize: 16.5)),
        actions: [
          if (_editingAssignment != null)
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
            Tab(text: _editingAssignment == null ? 'Assign / Reassign' : 'Edit Assignment'),
            Tab(text: 'Assignments (${_assignments.length})'),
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
    SiteAssignmentCheckResult? check;
    if (_editingAssignment == null && _selectedVendor != null && _selectedCustomer != null) {
      check = AdminSubVendorService.classifySiteAssignment(
        vendorId: _selectedVendor!.id,
        customerId: _selectedCustomer!.id,
        allAssignments: _assignments,
      );
    }
    final cap = double.tryParse(_capacityCtrl.text.trim()) ?? 0.0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
    final computedCharges = SubVendorFinancialEngine.round2(cap * rate);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SearchableSelectorField(
          label: 'Select Sub-Vendor *',
          valueText: _selectedVendor?.name,
          subtitleText: _selectedVendor?.vendorCode,
          enabled: _editingAssignment == null,
          onTap: () async {
            final picked = await showSearchablePickerSheet<SubVendor>(
              context,
              title: 'Select Sub-Vendor',
              items: _vendors,
              labelOf: (v) => v.name,
              subtitleOf: (v) => '${v.vendorCode} • Default ₹${v.defaultRatePerKw.toStringAsFixed(0)}/kW',
              keyOf: (v) => v.id,
              selectedKey: _selectedVendor?.id,
            );
            if (picked != null) {
              setState(() {
                _selectedVendor = picked;
                _rateCtrl.text = picked.defaultRatePerKw.toStringAsFixed(0);
              });
            }
          },
        ),
        const SizedBox(height: 10),

        SearchableSelectorField(
          label: 'Select Customer / Site *',
          valueText: _selectedCustomer?.displayLabel,
          subtitleText: _selectedCustomer != null
              ? '${_selectedCustomer!.villageCity} • ${_selectedCustomer!.capacityKw} kW • Total ${_currency.format(_selectedCustomer!.totalAmount)}'
              : null,
          placeholder: 'Tap to search existing Customer / CA No...',
          icon: Icons.home_work_outlined,
          enabled: _editingAssignment == null,
          onTap: () async {
            final picked = await showSearchablePickerSheet<ConsumerSiteOption>(
              context,
              title: 'Select Customer / Site',
              items: _customers,
              labelOf: (c) => c.displayLabel,
              subtitleOf: (c) {
                final existing = _assignments
                    .where((a) => a.customerId == c.id && a.status.toLowerCase() != 'cancelled')
                    .firstOrNull;
                final assignBadge = existing == null
                    ? 'Unassigned'
                    : 'Assigned to: ${existing.vendorName ?? existing.vendorId}';
                return '${c.villageCity.isEmpty ? c.mobile : c.villageCity} • ${c.capacityKw} kW • $assignBadge';
              },
              keyOf: (c) => c.id,
              selectedKey: _selectedCustomer?.id,
            );
            if (picked != null) {
              setState(() {
                _selectedCustomer = picked;
                _capacityCtrl.text = picked.capacityKw > 0 ? picked.capacityKw.toStringAsFixed(2) : '3.0';
              });
            }
          },
        ),

        if (check != null && check.kind == SiteAssignmentCheckKind.duplicateSameVendor) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.red)),
            child: Text(
              'Duplicate Blocked: This site is already actively assigned to ${_selectedVendor!.name}.',
              style: TextStyle(color: Colors.red.shade800, fontWeight: FontWeight.bold, fontSize: 12.5),
            ),
          ),
        ] else if (check != null && check.kind == SiteAssignmentCheckKind.reassignOtherVendor) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10), border: Border.all(color: kAdminAmber)),
            child: Text(
              'Currently assigned to ${check.conflictingAssignment?.vendorName ?? 'another vendor'}. Saving will reassign it and preserve audit history.',
              style: const TextStyle(color: Color(0xFF92400E), fontWeight: FontWeight.w600, fontSize: 12.5),
            ),
          ),
        ],
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: AdminDateField(
                label: 'Assignment Date *',
                date: _assignedDate,
                onPicked: (d) => setState(() => _assignedDate = d),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _capacityCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: 'Capacity (kW) *', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: 'Rate / kW (₹)', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _expensesCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Other Expenses (₹)', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        TextField(
          controller: _remarksCtrl,
          maxLines: 2,
          decoration: InputDecoration(labelText: 'Assignment / Reassignment Remarks', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        if (_editingAssignment != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _editReasonCtrl,
            decoration: InputDecoration(labelText: 'Edit Reason (Required) *', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
          ),
        ],
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
          child: adminSummaryRow('Calculated Vendor Charges:', _currency.format(computedCharges), bold: true, color: kAdminNavy),
        ),
        const SizedBox(height: 14),

        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: kAdminNavy, foregroundColor: Colors.white),
            icon: _isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.assignment_turned_in_outlined),
            label: Text(_isSubmitting
                ? 'Saving...'
                : (_editingAssignment != null
                    ? 'Save Assignment Changes'
                    : (check?.kind == SiteAssignmentCheckKind.reassignOtherVendor ? 'Reassign Site & Save' : 'Assign Site'))),
            onPressed: _isSubmitting || check?.kind == SiteAssignmentCheckKind.duplicateSameVendor
                ? null
                : _submit,
          ),
        ),
      ],
    );
  }

  Widget _buildHistory() {
    final q = _searchQuery.trim().toLowerCase();
    final unissuedCount = _assignments
        .where((a) =>
            a.status.toLowerCase() != 'cancelled' &&
            !SubVendorFinancialEngine.hasSiteMaterialIssued(
              a,
              materials: _materials,
              outwards: _outwards,
            ))
        .length;
    final filtered = _assignments.where((a) {
      if (_onlyUnissued &&
          (a.status.toLowerCase() == 'cancelled' ||
              SubVendorFinancialEngine.hasSiteMaterialIssued(
                a,
                materials: _materials,
                outwards: _outwards,
              ))) {
        return false;
      }
      if (_fromDate != null && a.assignedDate.isBefore(DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day))) return false;
      if (_toDate != null && a.assignedDate.isAfter(DateTime(_toDate!.year, _toDate!.month, _toDate!.day, 23, 59, 59))) return false;
      if (q.isEmpty) return true;
      return '${a.customerName ?? ''} ${a.consumerNo ?? ''} ${a.vendorName ?? ''} ${a.status} ${a.notes ?? ''}'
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
            _onlyUnissued = false;
          }),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          color: const Color(0xFFF8FAFC),
          child: Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: Text('Material Not Issued ($unissuedCount)', style: const TextStyle(fontSize: 12)),
                selected: _onlyUnissued,
                selectedColor: Colors.amber.shade100,
                onSelected: (v) => setState(() => _onlyUnissued = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Site Assignments found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final a = filtered[idx];
                    final isCancelled = a.status.toLowerCase() == 'cancelled';
                    final hasMat = SubVendorFinancialEngine.hasSiteMaterialIssued(
                      a,
                      materials: _materials,
                      outwards: _outwards,
                    );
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
                                    '${a.customerName ?? 'Site'} (CA: ${a.consumerNo ?? '-'})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: kAdminNavy),
                                  ),
                                ),
                                if (!isCancelled && !hasMat) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.shade50,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Colors.amber.shade300),
                                    ),
                                    child: Text(
                                      'No Material',
                                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isCancelled ? Colors.red.shade50 : Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    a.status,
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isCancelled ? Colors.red : kAdminGreen),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Vendor: ${a.vendorName ?? '-'} • ${_dateFmt.format(a.assignedDate)} • ${a.siteCapacityKw} kW × ₹${a.ratePerKw.toStringAsFixed(0)} = ${_currency.format(a.vendorCharges)}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                            ),
                            if (a.notes != null && a.notes!.isNotEmpty)
                              Text(a.notes!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (!isCancelled)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.edit, size: 15),
                                    label: const Text('Edit'),
                                    onPressed: _isSubmitting ? null : () => _startEdit(a),
                                  ),
                                if (!isCancelled)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                                    icon: const Icon(Icons.link_off, size: 15),
                                    label: const Text('Unassign'),
                                    onPressed: _isSubmitting ? null : () => _handleCancelAssignment(a),
                                  ),
                                TextButton.icon(
                                  icon: const Icon(Icons.history, size: 15),
                                  label: const Text('Audit'),
                                  onPressed: () => _openAudit(a),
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
