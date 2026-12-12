import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/sub_vendor_realtime_sync.dart';
import '../services/sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';
import '../widgets/material_date_group_header.dart';

class _EditableOutwardRow {
  String? materialId;
  final TextEditingController itemCodeCtrl;
  final TextEditingController nameCtrl;
  String unit;
  final TextEditingController qtyCtrl;
  final TextEditingController rateCtrl;
  double gstPercentage;
  String taxCategory;
  double? availableStock;

  _EditableOutwardRow({
    this.materialId,
    String itemCode = '',
    String materialName = '',
    this.unit = 'NOS',
    double quantity = 1,
    double unitRate = 0,
    this.gstPercentage = 5.0,
    this.taxCategory = 'TAXABLE',
    this.availableStock,
  })  : itemCodeCtrl = TextEditingController(text: itemCode),
        nameCtrl = TextEditingController(text: materialName),
        qtyCtrl = TextEditingController(text: quantity == quantity.roundToDouble() ? quantity.toInt().toString() : quantity.toString()),
        rateCtrl = TextEditingController(text: unitRate > 0 ? unitRate.toStringAsFixed(2) : '');

  void dispose() {
    itemCodeCtrl.dispose();
    nameCtrl.dispose();
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }

  OutwardDispatchItemDraft toDraft(String supplyType, String gstMode) =>
      OutwardDispatchItemDraft(
        materialId: materialId,
        itemCode: itemCodeCtrl.text.trim(),
        materialName: nameCtrl.text.trim(),
        unit: unit,
        quantity: double.tryParse(qtyCtrl.text.trim()) ?? 0,
        unitRate: double.tryParse(rateCtrl.text.trim()) ?? 0,
        gstMode: gstMode,
        taxSupplyType: supplyType,
        taxCategory: taxCategory,
        gstPercentage: taxCategory == 'TAXABLE' ? gstPercentage : 0.0,
      );
}

/// Form 1: Admin Material Outward Entry (Multi-item, Item Code, Stock Check, CGST/SGST/IGST, Edit/Cancel/History)
class AdminMaterialOutwardScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<MaterialMasterItem>? preloadedCatalog;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final bool skipRoleGateForTest;

  const AdminMaterialOutwardScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedAssignments,
    this.preloadedCatalog,
    this.preloadedOutwards,
    this.skipRoleGateForTest = false,
  });

  @override
  State<AdminMaterialOutwardScreen> createState() =>
      _AdminMaterialOutwardScreenState();
}

class _AdminMaterialOutwardScreenState extends State<AdminMaterialOutwardScreen>
    with SingleTickerProviderStateMixin {
  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  late TabController _tabController;

  bool _loading = true;
  bool _isSubmitting = false;
  String? _loadError;

  List<SubVendor> _vendors = [];
  List<VendorSiteAssignment> _assignments = [];
  List<MaterialMasterItem> _catalog = [];
  List<SubVendorMaterialOutward> _outwards = [];

  // Entry form state
  SubVendorMaterialOutward? _editingOutward;
  SubVendor? _selectedVendor;
  VendorSiteAssignment? _selectedSite;
  DateTime _outwardDate = DateTime.now();
  String _taxSupplyType = 'INTRA_STATE';
  String _gstMode = 'EXCLUSIVE';
  bool _gstInvoiceIssued = false;
  final _remarksCtrl = TextEditingController();
  final _editReasonCtrl = TextEditingController();
  final List<_EditableOutwardRow> _rows = [];

  // History filters
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _historyDescending = true;
  SubVendorRealtimeSyncManager? _realtimeSync;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _rows.add(_EditableOutwardRow());
    if (widget.preloadedVendors == null && !widget.skipRoleGateForTest) {
      _realtimeSync = SubVendorRealtimeSyncManager(
        onSyncRequested: _loadDataSilent,
      )..start(channelPrefix: 'admin_mobile_outwards');
    }
    _loadData();
  }

  Future<void> _loadDataSilent() async {
    if (widget.preloadedVendors != null) return;
    try {
      final results = await Future.wait([
        AdminSubVendorService.fetchVendors(activeOnly: true),
        AdminSubVendorService.fetchAllAssignments(),
        AdminSubVendorService.fetchMaterialCatalog(),
        AdminSubVendorService.fetchOutwards(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _assignments = results[1] as List<VendorSiteAssignment>;
        _catalog = results[2] as List<MaterialMasterItem>;
        _outwards = results[3] as List<SubVendorMaterialOutward>;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _realtimeSync?.dispose();
    _realtimeSync = null;
    _tabController.dispose();
    _remarksCtrl.dispose();
    _editReasonCtrl.dispose();
    _searchCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadData() async {
    if (widget.preloadedVendors != null) {
      setState(() {
        _vendors = widget.preloadedVendors!;
        _assignments = widget.preloadedAssignments ?? [];
        _catalog = widget.preloadedCatalog ?? [];
        _outwards = widget.preloadedOutwards ?? [];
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
        AdminSubVendorService.fetchMaterialCatalog(),
        AdminSubVendorService.fetchOutwards(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _assignments = results[1] as List<VendorSiteAssignment>;
        _catalog = results[2] as List<MaterialMasterItem>;
        _outwards = results[3] as List<SubVendorMaterialOutward>;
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

  List<VendorSiteAssignment> get _vendorActiveSites => _selectedVendor == null
      ? []
      : _assignments
          .where((a) => a.vendorId == _selectedVendor!.id && a.status.toLowerCase() != 'cancelled')
          .toList();

  void _resetFormToAdd() {
    for (final r in _rows) {
      r.dispose();
    }
    setState(() {
      _editingOutward = null;
      _outwardDate = DateTime.now();
      _taxSupplyType = 'INTRA_STATE';
      _gstMode = 'EXCLUSIVE';
      _gstInvoiceIssued = false;
      _remarksCtrl.clear();
      _editReasonCtrl.clear();
      _rows
        ..clear()
        ..add(_EditableOutwardRow());
    });
  }

  void _startEditOutward(SubVendorMaterialOutward outward) {
    final vendor = _vendors.where((v) => v.id == outward.vendorId).firstOrNull;
    final site = outward.assignmentId == null
        ? null
        : _assignments.where((a) => a.id == outward.assignmentId).firstOrNull;
    final masterMap = {for (final m in _catalog) m.id: m};

    for (final r in _rows) {
      r.dispose();
    }
    final loadedRows = outward.items.isEmpty
        ? [_EditableOutwardRow()]
        : outward.items.map((item) {
            final master = item.materialId != null ? masterMap[item.materialId!] : null;
            return _EditableOutwardRow(
              materialId: item.materialId,
              itemCode: item.itemCode ?? (master != null ? AdminSubVendorService.defaultItemCode(master) : ''),
              materialName: item.materialName,
              unit: item.unit,
              quantity: item.quantity,
              unitRate: item.unitRate,
              gstPercentage: item.gstPercentage,
              taxCategory: item.taxCategory,
              availableStock: master?.availableStock,
            );
          }).toList();

    setState(() {
      _editingOutward = outward;
      _selectedVendor = vendor ?? _selectedVendor;
      _selectedSite = site;
      _outwardDate = outward.outwardDate;
      _taxSupplyType = outward.taxSupplyType;
      _gstMode = outward.gstMode;
      _gstInvoiceIssued = outward.gstInvoiceIssued;
      _remarksCtrl.text = outward.remarks ?? '';
      _editReasonCtrl.clear();
      _rows
        ..clear()
        ..addAll(loadedRows);
    });
    _tabController.animateTo(0);
  }

  Future<void> _submitForm() async {
    if (_isSubmitting) return;
    if (_selectedVendor == null) {
      _showMsg('Please select a Sub-Vendor.', isError: true);
      return;
    }

    final drafts = _rows.map((r) => r.toDraft(_taxSupplyType, _gstMode)).toList();

    try {
      AdminSubVendorService.validateOutwardRequest(
        vendorId: _selectedVendor!.id,
        items: drafts,
        catalog: _catalog,
        editingExisting: _editingOutward,
        editReason: _editingOutward != null ? _editReasonCtrl.text : null,
      );
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Invalid argument(s): ', ''), isError: true);
      return;
    }

    final actionLabel = _editingOutward == null ? 'Record Material Outward' : 'Save Outward Changes';
    final confirmed = await showReasonConfirmDialog(
      context,
      title: actionLabel,
      message: _editingOutward == null
          ? 'Dispatch ${drafts.length} material row(s) to ${_selectedVendor!.name}?'
          : 'Update Material Outward ${_editingOutward!.outwardNumber} and update Sub-Vendor ledger?',
      confirmLabel: actionLabel,
      confirmColor: kAdminNavy,
      requireReason: false,
    );
    if (confirmed == null) return;

    setState(() => _isSubmitting = true);
    try {
      if (_editingOutward == null) {
        final created = await AdminSubVendorService.createOutward(
          vendorId: _selectedVendor!.id,
          vendorName: _selectedVendor!.name,
          outwardDate: _outwardDate,
          assignmentId: _selectedSite?.id,
          customerId: _selectedSite?.customerId,
          customerName: _selectedSite?.customerName,
          consumerNo: _selectedSite?.consumerNo,
          taxSupplyType: _taxSupplyType,
          gstMode: _gstMode,
          gstInvoiceIssued: _gstInvoiceIssued,
          remarks: _remarksCtrl.text.trim().isEmpty ? null : _remarksCtrl.text.trim(),
          items: drafts,
          catalog: _catalog,
        );
        if (!mounted) return;
        _showMsg('Material Outward ${created.outwardNumber} saved (${_currency.format(created.totalValue)})!');
      } else {
        final updated = await AdminSubVendorService.updateOutward(
          existing: _editingOutward!,
          vendorId: _selectedVendor!.id,
          vendorName: _selectedVendor!.name,
          outwardDate: _outwardDate,
          assignmentId: _selectedSite?.id,
          customerId: _selectedSite?.customerId,
          customerName: _selectedSite?.customerName,
          consumerNo: _selectedSite?.consumerNo,
          taxSupplyType: _taxSupplyType,
          gstMode: _gstMode,
          gstInvoiceIssued: _gstInvoiceIssued,
          remarks: _remarksCtrl.text.trim().isEmpty ? null : _remarksCtrl.text.trim(),
          items: drafts,
          catalog: _catalog,
          editReason: _editReasonCtrl.text.trim(),
        );
        if (!mounted) return;
        _showMsg('Material Outward ${updated.outwardNumber} updated cleanly!');
      }
      _resetFormToAdd();
      await _loadData();
    } catch (e) {
      // Keep entered values intact on failure!
      if (mounted) _showMsg('Failed to save Material Outward: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleCancelOutward(SubVendorMaterialOutward outward) async {
    final reason = await showReasonConfirmDialog(
      context,
      title: 'Cancel Outward ${outward.outwardNumber}',
      message: 'This preserves the record as Cancelled and reverses the debit in Sub-Vendor Ledger with full audit history.',
      confirmLabel: 'Confirm Cancel',
    );
    if (reason == null) return;
    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.softCancelOutward(existing: outward, reason: reason);
      if (!mounted) return;
      _showMsg('Outward ${outward.outwardNumber} soft-cancelled with audit trail.');
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Cancel failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openAuditForVendor(SubVendorMaterialOutward outward) async {
    final audits = await SubVendorService.fetchTransactionAudits(outward.vendorId);
    if (!mounted) return;
    final filtered = audits
        .where((a) => a.entityType == 'MATERIAL_OUTWARD' && a.entityId == outward.id)
        .toList();
    await showAdminEntityAuditSheet(
      context,
      title: 'Audit History • ${outward.outwardNumber}',
      audits: filtered,
    );
  }

  void _showMsg(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : kAdminGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kAdminNavy,
        foregroundColor: Colors.white,
        title: const Text('1. Material Outward Entry', style: TextStyle(fontSize: 16.5)),
        actions: [
          if (_editingOutward != null)
            TextButton.icon(
              onPressed: _resetFormToAdd,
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
            Tab(text: _editingOutward == null ? 'New Outward' : 'Edit ${_editingOutward!.outwardNumber}'),
            Tab(text: 'History (${_outwards.length})'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Error: $_loadError', style: const TextStyle(color: Colors.red))))
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildEntryForm(),
                    _buildHistoryList(),
                  ],
                ),
    );
  }

  Widget _buildEntryForm() {
    final drafts = _rows.map((r) => r.toDraft(_taxSupplyType, _gstMode)).toList();
    final outwardItems = drafts.map((d) => d.toOutwardItem()).toList();
    final totals = SubVendorFinancialEngine.calculateOutwardTotals(outwardItems);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_editingOutward != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kAdminAmber),
            ),
            child: Row(
              children: [
                const Icon(Icons.edit_note, color: Color(0xFF92400E)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Editing ${_editingOutward!.outwardNumber} — existing audit log preserved.',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                  ),
                ),
                TextButton(onPressed: _resetFormToAdd, child: const Text('Cancel Edit')),
              ],
            ),
          ),

        SearchableSelectorField(
          label: 'Select Sub-Vendor *',
          valueText: _selectedVendor?.name,
          subtitleText: _selectedVendor?.vendorCode,
          placeholder: 'Tap to search Sub-Vendor...',
          icon: Icons.engineering,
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
          label: 'Assigned Site (Optional)',
          valueText: _selectedSite?.customerName,
          subtitleText: _selectedSite != null ? 'CA: ${_selectedSite!.consumerNo ?? '-'} • ${_selectedSite!.siteCapacityKw} kW' : null,
          placeholder: _selectedVendor == null ? 'Select Sub-Vendor first' : 'Tap to search assigned site (or leave unallocated)...',
          icon: Icons.home_work_outlined,
          onClear: _selectedSite == null ? null : () => setState(() => _selectedSite = null),
          onTap: _selectedVendor == null
              ? null
              : () async {
                  final picked = await showSearchablePickerSheet<VendorSiteAssignment>(
                    context,
                    title: 'Select Assigned Site',
                    items: _vendorActiveSites,
                    labelOf: (a) => a.customerName ?? 'Site',
                    subtitleOf: (a) => 'CA: ${a.consumerNo ?? '-'} • ${a.siteCapacityKw} kW • ${a.status}',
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
                label: 'Outward Date *',
                date: _outwardDate,
                onPicked: (d) => setState(() => _outwardDate = d),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _taxSupplyType,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'GST Supply Type',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: const [
                  DropdownMenuItem(value: 'INTRA_STATE', child: Text('Intra-State (CGST+SGST)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'INTER_STATE', child: Text('Inter-State (IGST)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _taxSupplyType = v ?? 'INTRA_STATE'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _gstMode,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'GST Pricing Mode',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: const [
                  DropdownMenuItem(value: 'EXCLUSIVE', child: Text('Exclusive (+ GST)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'INCLUSIVE', child: Text('Inclusive (GST incl.)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _gstMode = v ?? 'EXCLUSIVE'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SwitchListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: const Text('GST Invoice', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                value: _gstInvoiceIssued,
                onChanged: (v) => setState(() => _gstInvoiceIssued = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        Row(
          children: [
            Expanded(
              child: Text(
                'Materials (${_rows.length})',
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: kAdminNavy),
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: kAdminNavy,
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add Material'),
              onPressed: () => setState(() => _rows.add(_EditableOutwardRow())),
            ),
          ],
        ),
        const SizedBox(height: 8),

        ...List.generate(_rows.length, _buildItemCard),

        const SizedBox(height: 10),
        TextField(
          controller: _remarksCtrl,
          decoration: InputDecoration(
            labelText: 'Remarks / Challan / Vehicle Note',
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        if (_editingOutward != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _editReasonCtrl,
            decoration: InputDecoration(
              labelText: 'Edit Reason (Required for Audit) *',
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Column(
            children: [
              adminSummaryRow('Total Items / Qty:', '${totals.totalItems} item(s) • ${totals.totalQuantity.toStringAsFixed(2)}'),
              adminSummaryRow('Taxable Amount:', _currency.format(totals.subtotal)),
              if (_taxSupplyType == 'INTRA_STATE') ...[
                adminSummaryRow('CGST:', _currency.format(totals.totalCgst)),
                adminSummaryRow('SGST:', _currency.format(totals.totalSgst)),
              ] else
                adminSummaryRow('IGST:', _currency.format(totals.totalIgst)),
              adminSummaryRow('Total GST:', _currency.format(totals.totalGst), color: kAdminAmber),
              const Divider(height: 12),
              adminSummaryRow('Final Outward Amount:', _currency.format(totals.grandTotal), bold: true, color: kAdminNavy),
            ],
          ),
        ),
        const SizedBox(height: 14),

        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: kAdminNavy,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: _isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded),
            label: Text(
              _isSubmitting
                  ? 'Saving...'
                  : (_editingOutward == null ? 'Save Material Outward' : 'Save Updated Outward'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            onPressed: _isSubmitting ? null : _submitForm,
          ),
        ),
      ],
    );
  }

  Widget _buildItemCard(int idx) {
    final row = _rows[idx];
    final calc = row.toDraft(_taxSupplyType, _gstMode).calculate();
    final master = row.materialId != null
        ? _catalog.where((m) => m.id == row.materialId).firstOrNull
        : null;
    double? availStock = row.availableStock ?? master?.availableStock;
    if (availStock != null && _editingOutward != null && row.materialId != null) {
      final oldQty = _editingOutward!.items
          .where((i) => i.materialId == row.materialId)
          .fold<double>(0.0, (s, i) => s + i.quantity);
      availStock = SubVendorFinancialEngine.round2(availStock + oldQty);
    }
    final enteredQty = double.tryParse(row.qtyCtrl.text.trim()) ?? 0.0;
    final stockExceeded = availStock != null && enteredQty > availStock + 0.001;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: stockExceeded ? Colors.red : const Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Item #${idx + 1}',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: kAdminNavy, fontSize: 13),
                  ),
                ),
                if (availStock != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: stockExceeded ? Colors.red.shade50 : Colors.green.shade50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Stock: ${availStock.toStringAsFixed(1)} ${row.unit}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: stockExceeded ? Colors.red.shade700 : kAdminGreen,
                      ),
                    ),
                  ),
                if (_rows.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                    onPressed: () {
                      setState(() {
                        final removed = _rows.removeAt(idx);
                        removed.dispose();
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SearchableSelectorField(
              label: 'Pick Material from Master *',
              valueText: row.nameCtrl.text,
              subtitleText: row.itemCodeCtrl.text.isEmpty ? null : 'Code: ${row.itemCodeCtrl.text}',
              placeholder: 'Tap to search materials...',
              icon: Icons.inventory_2_outlined,
              onTap: () async {
                final picked = await showSearchablePickerSheet<MaterialMasterItem>(
                  context,
                  title: 'Select Material',
                  items: _catalog,
                  labelOf: (m) => m.itemName,
                  subtitleOf: (m) =>
                      '${AdminSubVendorService.defaultItemCode(m)} • Stock: ${m.availableStock.toStringAsFixed(1)} ${m.unit} • Rate: ₹${m.defaultRate.toStringAsFixed(2)}',
                  keyOf: (m) => m.id,
                  selectedKey: row.materialId,
                );
                if (picked != null) {
                  setState(() {
                    row.materialId = picked.id;
                    row.nameCtrl.text = picked.itemName;
                    row.itemCodeCtrl.text = AdminSubVendorService.defaultItemCode(picked);
                    final upperUnit = picked.unit.trim().toUpperCase();
                    const unitAliases = {
                      'SETS': 'SET',
                      'SET': 'SET',
                      'MTRS': 'MTR',
                      'METERS': 'MTR',
                      'MTR': 'MTR',
                      'NOS': 'NOS',
                      'NO': 'NOS',
                      'PCS': 'PCS',
                      'KG': 'KG',
                      'BOX': 'BOX',
                    };
                    row.unit = unitAliases[upperUnit] ?? 'NOS';
                    row.rateCtrl.text = picked.defaultRate.toStringAsFixed(2);
                    row.availableStock = picked.availableStock;
                    final cat = picked.category.toUpperCase();
                    row.gstPercentage = (cat.contains('BOS') || cat.contains('OTHER')) ? 18.0 : 5.0;
                  });
                }
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: row.itemCodeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Item Code',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: row.nameCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Material Name *',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: row.qtyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Qty *',
                      isDense: true,
                      errorText: stockExceeded ? 'Exceeds stock' : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: ['NOS', 'SET', 'MTR', 'KG', 'BOX', 'PCS'].contains(row.unit.toUpperCase())
                        ? row.unit.toUpperCase()
                        : (row.unit.toUpperCase() == 'SETS'
                            ? 'SET'
                            : (row.unit.toUpperCase() == 'MTRS' || row.unit.toUpperCase() == 'METERS'
                                ? 'MTR'
                                : 'NOS')),
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Unit', isDense: true, border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'NOS', child: Text('NOS', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'SET', child: Text('SET', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'MTR', child: Text('MTR', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'KG', child: Text('KG', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'BOX', child: Text('BOX', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'PCS', child: Text('PCS', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => row.unit = v ?? 'NOS'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: row.rateCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Rate (₹)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: row.taxCategory,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Tax Type', isDense: true, border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'TAXABLE', child: Text('Taxable', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'EXEMPT', child: Text('Exempt (0%)', overflow: TextOverflow.ellipsis)),
                      DropdownMenuItem(value: 'NIL_RATED', child: Text('Nil Rated (0%)', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => row.taxCategory = v ?? 'TAXABLE'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<double>(
                    value: {0.0, 5.0, 12.0, 18.0, 28.0, row.gstPercentage}.contains(row.gstPercentage)
                        ? row.gstPercentage
                        : 5.0,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'GST %', isDense: true, border: OutlineInputBorder()),
                    items: ({0.0, 5.0, 12.0, 18.0, 28.0, row.gstPercentage}.toList()..sort())
                        .map((slab) => DropdownMenuItem<double>(
                              value: slab,
                              child: Text('${slab % 1 == 0 ? slab.toStringAsFixed(0) : slab.toStringAsFixed(2)}%', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: row.taxCategory != 'TAXABLE'
                        ? null
                        : (v) => setState(() => row.gstPercentage = v ?? 5.0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _taxSupplyType == 'INTRA_STATE'
                  ? 'Taxable: ${_currency.format(calc.baseAmount)} | CGST: ${_currency.format(calc.cgstAmount)} | SGST: ${_currency.format(calc.sgstAmount)} | Total: ${_currency.format(calc.finalAmount)}'
                  : 'Taxable: ${_currency.format(calc.baseAmount)} | IGST: ${_currency.format(calc.igstAmount)} | Total: ${_currency.format(calc.finalAmount)}',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kAdminNavy),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryList() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _outwards.where((o) {
      if (!SubVendorFinancialEngine.isWithinDateRange(
        o.outwardDate,
        fromDate: _fromDate,
        toDate: _toDate,
      )) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = [
        o.outwardNumber,
        o.vendorName,
        o.customerName ?? '',
        o.consumerNo ?? '',
        o.remarks ?? '',
        ...o.items.map((i) => '${i.itemCode ?? ''} ${i.materialName}'),
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    final dateGroups = SubVendorMaterialDateGrouper.groupByDate(
      outwards: filtered,
      descending: _historyDescending,
    );
    final activeTotal = SubVendorFinancialEngine.fromPaise(
      dateGroups.fold<int>(0, (sum, g) => sum + SubVendorFinancialEngine.toPaise(g.activeTotalAmount)),
    );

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
        if (dateGroups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: MaterialDateTimelineBar(
              summaryText: '${filtered.length} Outward(s) • ${dateGroups.length} Date(s)',
              secondaryText: 'Active Total: ${_currency.format(activeTotal)}',
              descending: _historyDescending,
              onToggleOrder: () => setState(() => _historyDescending = !_historyDescending),
              accentColor: kAdminNavy,
              newestLabel: 'Newest',
              oldestLabel: 'Oldest',
            ),
          ),
        Expanded(
          child: dateGroups.isEmpty
              ? const Center(child: Text('No Material Outward records match filters.'))
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: dateGroups.expand((group) {
                    return [
                      MaterialDateGroupHeader(
                        group: group,
                        currency: _currency,
                        accentColor: kAdminNavy,
                      ),
                      ...group.items.map((item) {
                        final o = item.outward!;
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
                                        '${o.outwardNumber} • ${o.vendorName}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: kAdminNavy),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: o.isCancelled ? Colors.red.shade50 : Colors.green.shade50,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        o.status,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: o.isCancelled ? Colors.red : kAdminGreen,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  SubVendorMaterialDateGrouper.summarizeOutwardItems(o),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Site: ${o.customerName ?? 'Unallocated'} • ${o.totalItems} item(s) • Qty ${o.totalQuantity}',
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Taxable: ${_currency.format(o.subtotal)} | GST: ${_currency.format(o.totalGst)} | Final: ${_currency.format(o.totalValue)}',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                ),
                                if (o.cancellationReason != null && o.cancellationReason!.isNotEmpty)
                                  Text('Cancel Reason: ${o.cancellationReason}', style: const TextStyle(fontSize: 11.5, color: Colors.red)),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    if (!o.isCancelled)
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.edit, size: 15),
                                        label: const Text('Edit'),
                                        onPressed: _isSubmitting ? null : () => _startEditOutward(o),
                                      ),
                                    if (!o.isCancelled)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                                        icon: const Icon(Icons.cancel_outlined, size: 15),
                                        label: const Text('Cancel'),
                                        onPressed: _isSubmitting ? null : () => _handleCancelOutward(o),
                                      ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.history, size: 15),
                                      label: const Text('Audit'),
                                      onPressed: () => _openAuditForVendor(o),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ];
                  }).toList(),
                ),
        ),
      ],
    );
  }
}
