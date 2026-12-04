import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';

/// Form 2: Material Received / Return Entry
/// Keeps Receipt Acknowledgements cleanly distinct from Physical Material Returns,
/// validates outstanding dispatched quantity, and supports Edit + Soft-Cancel + Audit.
class AdminMaterialReceiptReturnScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final List<VendorMaterialTransaction>? preloadedTransactions;
  final bool skipRoleGateForTest;

  const AdminMaterialReceiptReturnScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedAssignments,
    this.preloadedOutwards,
    this.preloadedTransactions,
    this.skipRoleGateForTest = false,
  });

  @override
  State<AdminMaterialReceiptReturnScreen> createState() =>
      _AdminMaterialReceiptReturnScreenState();
}

class _AdminMaterialReceiptReturnScreenState
    extends State<AdminMaterialReceiptReturnScreen>
    with SingleTickerProviderStateMixin {
  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _dateFmt = DateFormat('dd MMM yyyy');
  late TabController _tabController;

  bool _loading = true;
  bool _isSubmitting = false;
  String? _loadError;

  List<SubVendor> _vendors = [];
  List<VendorSiteAssignment> _assignments = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<VendorMaterialTransaction> _transactions = [];

  // Entry state
  VendorMaterialTransaction? _editingTx;
  SubVendor? _selectedVendor;
  VendorSiteAssignment? _selectedSite;
  SubVendorMaterialOutward? _selectedOutward;
  String _entryKind = 'RECEIPT_ACK'; // 'RECEIPT_ACK' vs 'PHYSICAL_RETURN'
  String _itemCategory = 'SOLAR_PANEL';
  String _unit = 'NOS';
  String _materialCondition = 'Good';
  DateTime _txDate = DateTime.now();

  final _itemNameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _rateCtrl = TextEditingController(text: '0');
  final _gstRateCtrl = TextEditingController(text: '5');
  final _challanCtrl = TextEditingController();
  final _serialCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final _editReasonCtrl = TextEditingController();

  // History filters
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
    _itemNameCtrl.dispose();
    _qtyCtrl.dispose();
    _rateCtrl.dispose();
    _gstRateCtrl.dispose();
    _challanCtrl.dispose();
    _serialCtrl.dispose();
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
        _outwards = widget.preloadedOutwards ?? [];
        _transactions = widget.preloadedTransactions ?? [];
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
        AdminSubVendorService.fetchOutwards(),
        AdminSubVendorService.fetchMaterialTransactions(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<SubVendor>;
        _assignments = results[1] as List<VendorSiteAssignment>;
        _outwards = results[2] as List<SubVendorMaterialOutward>;
        _transactions = results[3] as List<VendorMaterialTransaction>;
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

  List<SubVendorMaterialOutward> get _vendorOutwards => _selectedVendor == null
      ? []
      : _outwards
          .where((o) =>
              o.vendorId == _selectedVendor!.id &&
              !o.isCancelled &&
              (_selectedSite == null || o.assignmentId == null || o.assignmentId == _selectedSite!.id))
          .toList();

  double get _outstandingQty {
    if (_selectedVendor == null || _itemNameCtrl.text.trim().isEmpty) return 0.0;
    return AdminSubVendorService.computeOutstandingDispatchQty(
      entryKind: _entryKind,
      vendorId: _selectedVendor!.id,
      itemName: _itemNameCtrl.text.trim(),
      outwardId: _selectedOutward?.id,
      excludeTxId: _editingTx?.id,
      outwards: _outwards,
      existingTxs: _transactions,
    );
  }

  void _resetForm() {
    setState(() {
      _editingTx = null;
      _selectedOutward = null;
      _entryKind = 'RECEIPT_ACK';
      _materialCondition = 'Good';
      _txDate = DateTime.now();
      _itemNameCtrl.clear();
      _qtyCtrl.text = '1';
      _rateCtrl.text = '0';
      _gstRateCtrl.text = '5';
      _challanCtrl.clear();
      _serialCtrl.clear();
      _remarksCtrl.clear();
      _editReasonCtrl.clear();
    });
  }

  void _startEdit(VendorMaterialTransaction tx) {
    final vendor = _vendors.where((v) => v.id == tx.vendorId).firstOrNull;
    final site = _assignments.where((a) => a.id == tx.assignmentId).firstOrNull;
    final outward = tx.outwardId == null
        ? null
        : _outwards.where((o) => o.id == tx.outwardId).firstOrNull;

    setState(() {
      _editingTx = tx;
      _selectedVendor = vendor ?? _selectedVendor;
      _selectedSite = site;
      _selectedOutward = outward;
      _entryKind = (tx.isReceiptAck || tx.transactionType.toUpperCase() == 'RECEIPT')
          ? 'RECEIPT_ACK'
          : 'PHYSICAL_RETURN';
      _itemCategory = tx.itemCategory;
      _unit = tx.unit;
      _materialCondition = tx.materialCondition;
      _txDate = tx.transactionDate;
      _itemNameCtrl.text = tx.itemName;
      _qtyCtrl.text = tx.quantity.toString();
      _rateCtrl.text = tx.unitRate.toStringAsFixed(2);
      _gstRateCtrl.text = tx.gstRate.toStringAsFixed(1);
      _challanCtrl.text = tx.challanNumber ?? '';
      _serialCtrl.text = tx.serialNumbers ?? '';
      _remarksCtrl.text = (tx.remarks ?? '')
          .replaceAll(RegExp(r'\[(?:RECEIPT_ACK|PHYSICAL_RETURN)[^\]]*\]'), '')
          .trim();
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
    if (_selectedSite == null) {
      _showMsg('Please select an Assigned Site.', isError: true);
      return;
    }
    final itemName = _itemNameCtrl.text.trim();
    if (itemName.isEmpty) {
      _showMsg('Please select or enter the Material item.', isError: true);
      return;
    }
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    if (qty <= 0) {
      _showMsg('Quantity must be greater than zero.', isError: true);
      return;
    }
    if (_editingTx != null && _editReasonCtrl.text.trim().isEmpty) {
      _showMsg('Edit reason is required for audit history.', isError: true);
      return;
    }

    final maxAvail = _outstandingQty;
    if ((maxAvail > 0 || _selectedOutward != null || _outwards.isNotEmpty) && qty > maxAvail + 0.001) {
      _showMsg(
        'Quantity (${qty.toStringAsFixed(2)}) exceeds outstanding dispatched quantity (${maxAvail.toStringAsFixed(2)} $_unit).',
        isError: true,
      );
      return;
    }

    final isReturn = _entryKind == 'PHYSICAL_RETURN';
    final confirmed = await showReasonConfirmDialog(
      context,
      title: isReturn ? 'Confirm Physical Return' : 'Confirm Receipt Acknowledgement',
      message: isReturn
          ? 'Record Physical Material Return of $qty $_unit "$itemName" from ${_selectedSite!.customerName ?? 'Site'}? This credits Sub-Vendor material balance.'
          : 'Acknowledge receipt of $qty $_unit "$itemName" at ${_selectedSite!.customerName ?? 'Site'} (tracking only, no double billing)?',
      confirmLabel: 'Confirm & Save',
      confirmColor: isReturn ? kAdminGreen : kAdminNavy,
      requireReason: false,
    );
    if (confirmed == null) return;

    setState(() => _isSubmitting = true);
    try {
      final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
      final gst = double.tryParse(_gstRateCtrl.text.trim()) ?? 5.0;
      if (_editingTx == null) {
        await AdminSubVendorService.createMaterialReceiptOrReturn(
          vendor: _selectedVendor!,
          assignment: _selectedSite!,
          outward: _selectedOutward,
          entryKind: _entryKind,
          itemName: itemName,
          itemCategory: _itemCategory,
          unit: _unit,
          quantity: qty,
          unitRate: rate,
          gstRate: gst,
          transactionDate: _txDate,
          materialCondition: _materialCondition,
          challanNumber: _challanCtrl.text.trim(),
          serialNumbers: _serialCtrl.text.trim(),
          remarks: _remarksCtrl.text.trim(),
          allOutwards: _outwards,
          existingTxs: _transactions,
        );
        if (!mounted) return;
        _showMsg(isReturn ? 'Physical material return recorded!' : 'Material receipt acknowledged!');
      } else {
        await AdminSubVendorService.updateMaterialReceiptOrReturn(
          existing: _editingTx!,
          assignment: _selectedSite!,
          outward: _selectedOutward,
          entryKind: _entryKind,
          itemName: itemName,
          itemCategory: _itemCategory,
          unit: _unit,
          quantity: qty,
          unitRate: rate,
          gstRate: gst,
          transactionDate: _txDate,
          materialCondition: _materialCondition,
          challanNumber: _challanCtrl.text.trim(),
          serialNumbers: _serialCtrl.text.trim(),
          remarks: _remarksCtrl.text.trim(),
          editReason: _editReasonCtrl.text.trim(),
          allOutwards: _outwards,
          existingTxs: _transactions,
        );
        if (!mounted) return;
        _showMsg('Entry updated cleanly with audit history.');
      }
      _resetForm();
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleSoftCancel(VendorMaterialTransaction tx) async {
    final reason = await showReasonConfirmDialog(
      context,
      title: 'Cancel Entry (${tx.itemName})',
      message: 'Soft-cancel preserves financial audit history and reverses return credit if applicable.',
      confirmLabel: 'Confirm Cancel',
    );
    if (reason == null) return;
    setState(() => _isSubmitting = true);
    try {
      await AdminSubVendorService.softCancelMaterialReceiptOrReturn(existing: tx, reason: reason);
      if (!mounted) return;
      _showMsg('Entry soft-cancelled cleanly.');
      await _loadData();
    } catch (e) {
      if (mounted) _showMsg('Cancel failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openAudit(VendorMaterialTransaction tx) async {
    final audits = await SubVendorService.fetchTransactionAudits(tx.vendorId);
    if (!mounted) return;
    await showAdminEntityAuditSheet(
      context,
      title: 'Audit History • ${tx.itemName}',
      audits: audits.where((a) => a.entityId == tx.id).toList(),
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
        title: const Text('2. Material Received / Return', style: TextStyle(fontSize: 16.5)),
        actions: [
          if (_editingTx != null)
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
            Tab(text: _editingTx == null ? 'Record Receipt / Return' : 'Edit Entry'),
            Tab(text: 'History (${_transactions.length})'),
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
    final outwardItems = _selectedOutward?.items ?? const <SubVendorMaterialOutwardItem>[];
    final maxAllowed = _outstandingQty;
    final qtyVal = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final rateVal = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
    final gstVal = double.tryParse(_gstRateCtrl.text.trim()) ?? 5.0;
    final taxable = _entryKind == 'RECEIPT_ACK' ? 0.0 : SubVendorFinancialEngine.round2(qtyVal * rateVal);
    final gstAmt = _entryKind == 'RECEIPT_ACK' ? 0.0 : SubVendorFinancialEngine.round2(taxable * gstVal / 100.0);
    final total = SubVendorFinancialEngine.round2(taxable + gstAmt);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'RECEIPT_ACK',
              icon: Icon(Icons.fact_check_outlined, size: 18),
              label: Text('Receipt Ack.'),
            ),
            ButtonSegment(
              value: 'PHYSICAL_RETURN',
              icon: Icon(Icons.assignment_return_outlined, size: 18),
              label: Text('Physical Return'),
            ),
          ],
          selected: {_entryKind},
          onSelectionChanged: (s) => setState(() => _entryKind = s.first),
        ),
        const SizedBox(height: 6),
        Text(
          _entryKind == 'RECEIPT_ACK'
              ? 'Receipt Acknowledgement: confirms site delivery of dispatched materials without double-charging Sub-Vendor.'
              : 'Physical Material Return: physically returns material from vendor/site and credits Sub-Vendor account per GST rules.',
          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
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
                _selectedOutward = null;
              });
            }
          },
        ),
        const SizedBox(height: 10),

        SearchableSelectorField(
          label: 'Select Assigned Site *',
          valueText: _selectedSite?.customerName,
          subtitleText: _selectedSite != null ? 'CA: ${_selectedSite!.consumerNo ?? '-'} • ${_selectedSite!.siteCapacityKw} kW' : null,
          placeholder: 'Tap to search vendor assigned site...',
          icon: Icons.home_work_outlined,
          onTap: _selectedVendor == null
              ? null
              : () async {
                  final picked = await showSearchablePickerSheet<VendorSiteAssignment>(
                    context,
                    title: 'Select Assigned Site',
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

        SearchableSelectorField(
          label: 'Original Material Outward (Recommended)',
          valueText: _selectedOutward?.outwardNumber,
          subtitleText: _selectedOutward != null
              ? '${_dateFmt.format(_selectedOutward!.outwardDate)} • ${_selectedOutward!.totalItems} items • ${_currency.format(_selectedOutward!.totalValue)}'
              : null,
          placeholder: 'Tap to link original Material Outward (OUT-...)...',
          icon: Icons.local_shipping_outlined,
          onClear: _selectedOutward == null ? null : () => setState(() => _selectedOutward = null),
          onTap: _selectedVendor == null
              ? null
              : () async {
                  final picked = await showSearchablePickerSheet<SubVendorMaterialOutward>(
                    context,
                    title: 'Select Original Material Outward',
                    items: _vendorOutwards,
                    labelOf: (o) => '${o.outwardNumber} (${o.customerName ?? 'General'})',
                    subtitleOf: (o) => '${_dateFmt.format(o.outwardDate)} • Qty ${o.totalQuantity} • ${_currency.format(o.totalValue)}',
                    keyOf: (o) => o.id,
                    selectedKey: _selectedOutward?.id,
                  );
                  if (picked != null) {
                    setState(() {
                      _selectedOutward = picked;
                      if (_challanCtrl.text.trim().isEmpty) {
                        _challanCtrl.text = picked.outwardNumber;
                      }
                      if (picked.items.length == 1) {
                        final item = picked.items.first;
                        _itemNameCtrl.text = item.materialName;
                        _unit = item.unit;
                        _rateCtrl.text = item.unitRate.toStringAsFixed(2);
                        _gstRateCtrl.text = item.gstPercentage.toStringAsFixed(1);
                      }
                    });
                  }
                },
        ),
        if (outwardItems.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: outwardItems.map((it) {
              final rem = AdminSubVendorService.computeOutstandingDispatchQty(
                entryKind: _entryKind,
                vendorId: _selectedVendor!.id,
                itemName: it.materialName,
                outwardId: _selectedOutward?.id,
                excludeTxId: _editingTx?.id,
                outwards: _outwards,
                existingTxs: _transactions,
              );
              return ActionChip(
                label: Text('${it.materialName} (Rem: ${rem.toStringAsFixed(1)} ${it.unit})', style: const TextStyle(fontSize: 11.5)),
                onPressed: () => setState(() {
                  _itemNameCtrl.text = it.materialName;
                  _unit = it.unit;
                  _rateCtrl.text = it.unitRate.toStringAsFixed(2);
                  _gstRateCtrl.text = it.gstPercentage.toStringAsFixed(1);
                  _qtyCtrl.text = rem > 0 ? rem.toString() : it.quantity.toString();
                }),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 10),

        TextField(
          controller: _itemNameCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Material Item *',
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            helperText: maxAllowed > 0
                ? 'Outstanding Dispatched Qty: ${maxAllowed.toStringAsFixed(2)} $_unit'
                : (_selectedOutward != null ? 'Outstanding Qty: 0.00 (Already returned/acknowledged)' : null),
          ),
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Qty *',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: ['NOS', 'SETS', 'MTRS', 'KG', 'BOX', 'PCS'].contains(_unit.toUpperCase()) ? _unit.toUpperCase() : 'NOS',
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Unit', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                items: const [
                  DropdownMenuItem(value: 'NOS', child: Text('NOS')),
                  DropdownMenuItem(value: 'SETS', child: Text('SETS')),
                  DropdownMenuItem(value: 'MTRS', child: Text('MTRS')),
                  DropdownMenuItem(value: 'KG', child: Text('KG')),
                  DropdownMenuItem(value: 'BOX', child: Text('BOX')),
                  DropdownMenuItem(value: 'PCS', child: Text('PCS')),
                ],
                onChanged: (v) => setState(() => _unit = v ?? 'NOS'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AdminDateField(
                label: 'Date *',
                date: _txDate,
                onPicked: (d) => setState(() => _txDate = d),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _materialCondition,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Material Condition', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                items: const [
                  DropdownMenuItem(value: 'Good', child: Text('Good / Intact', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'Partially Damaged', child: Text('Partially Damaged', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'Damaged / Scrap', child: Text('Damaged / Scrap', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'Short Received', child: Text('Short Received', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _materialCondition = v ?? 'Good'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _itemCategory,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Category', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                items: const [
                  DropdownMenuItem(value: 'SOLAR_PANEL', child: Text('Solar Panel', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'INVERTER', child: Text('Inverter', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'BOS', child: Text('BOS / Cable / Structure', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'OTHER', child: Text('Other', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() {
                  _itemCategory = v ?? 'BOS';
                  if (_selectedOutward == null) {
                    _gstRateCtrl.text = (_itemCategory == 'SOLAR_PANEL' || _itemCategory == 'INVERTER') ? '5' : '18';
                  }
                }),
              ),
            ),
          ],
        ),

        if (_entryKind == 'PHYSICAL_RETURN') ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: 'Return Rate (₹)', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _gstRateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: 'GST %', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _challanCtrl,
                decoration: InputDecoration(labelText: 'Challan / Ref No.', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _serialCtrl,
                decoration: InputDecoration(labelText: 'Serial Numbers (Optional)', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _remarksCtrl,
          decoration: InputDecoration(labelText: 'Remarks', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
        ),
        if (_editingTx != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _editReasonCtrl,
            decoration: InputDecoration(labelText: 'Edit Reason (Required) *', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
          ),
        ],
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              adminSummaryRow('Entry Type:', _entryKind == 'RECEIPT_ACK' ? 'Receipt Acknowledgement' : 'Physical Material Return'),
              if (_entryKind == 'PHYSICAL_RETURN')
                adminSummaryRow('Credit Value (Incl. GST):', _currency.format(total), bold: true, color: kAdminGreen),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _entryKind == 'PHYSICAL_RETURN' ? kAdminGreen : kAdminNavy,
              foregroundColor: Colors.white,
            ),
            icon: _isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded),
            label: Text(_isSubmitting
                ? 'Saving...'
                : (_entryKind == 'RECEIPT_ACK' ? 'Save Receipt Acknowledgement' : 'Save Physical Return')),
            onPressed: _isSubmitting ? null : _submit,
          ),
        ),
      ],
    );
  }

  Widget _buildHistory() {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _transactions.where((t) {
      if (!SubVendorFinancialEngine.isWithinDateRange(
        t.transactionDate,
        fromDate: _fromDate,
        toDate: _toDate,
      )) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${t.itemName} ${t.customerName ?? ''} ${t.challanNumber ?? ''} ${t.entryKind} ${t.remarks ?? ''}'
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
              ? const Center(child: Text('No Receipt / Return entries found.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final t = filtered[idx];
                    final badgeColor = t.isCancelled
                        ? Colors.red
                        : (t.isReturn ? kAdminGreen : (t.isReceiptAck ? Colors.teal : kAdminAmber));
                    final kindLabel = t.isReturn ? 'PHYSICAL RETURN' : (t.isReceiptAck ? 'RECEIPT ACK' : 'SITE ISSUE');
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: badgeColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                                  child: Text(kindLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: badgeColor)),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(t.itemName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                                ),
                                if (t.isCancelled)
                                  const Text('CANCELLED', style: TextStyle(fontSize: 11, color: Colors.red, fontWeight: FontWeight.bold)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_dateFmt.format(t.transactionDate)} • Qty: ${t.quantity} ${t.unit} • Site: ${t.customerName ?? 'Assigned Site'} • Cond: ${t.materialCondition}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                            ),
                            if (t.totalAmount > 0)
                              Text('Value: ${_currency.format(t.totalAmount)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (!t.isCancelled)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.edit, size: 15),
                                    label: const Text('Edit'),
                                    onPressed: _isSubmitting ? null : () => _startEdit(t),
                                  ),
                                if (!t.isCancelled)
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                                    icon: const Icon(Icons.cancel_outlined, size: 15),
                                    label: const Text('Cancel'),
                                    onPressed: _isSubmitting ? null : () => _handleSoftCancel(t),
                                  ),
                                TextButton.icon(
                                  icon: const Icon(Icons.history, size: 15),
                                  label: const Text('Audit'),
                                  onPressed: () => _openAudit(t),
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
