import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import '../widgets/material_date_group_header.dart';

/// Admin Mobile screen for entering Sub-Vendor Material Outwards & Direct Site Issues/Returns.
class AdminSubVendorEntryScreen extends StatefulWidget {
  final List<SubVendor>? preloadedVendors;
  final List<VendorSiteAssignment>? preloadedAssignments;
  final List<SubVendorMaterialOutward>? preloadedOutwards;
  final List<VendorMaterialTransaction>? preloadedMaterials;
  final List<MaterialMasterItem>? preloadedMasterItems;

  const AdminSubVendorEntryScreen({
    super.key,
    this.preloadedVendors,
    this.preloadedAssignments,
    this.preloadedOutwards,
    this.preloadedMaterials,
    this.preloadedMasterItems,
  });

  @override
  State<AdminSubVendorEntryScreen> createState() => _AdminSubVendorEntryScreenState();
}

class _DraftOutwardItem {
  String? materialId;
  String materialName;
  String unit;
  double quantity;
  double unitRate;
  double gstPercentage;

  _DraftOutwardItem({
    this.materialId,
    this.materialName = '',
    this.unit = 'NOS',
    this.quantity = 1,
    this.unitRate = 0,
    this.gstPercentage = 5,
  });
}

class _AdminSubVendorEntryScreenState extends State<AdminSubVendorEntryScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF047857);
  static const Color _amber = Color(0xFFD97706);

  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _dateFmt = DateFormat('dd MMM yyyy');

  late TabController _tabController;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _error;

  List<SubVendor> _vendors = [];
  String? _selectedVendorId;
  List<VendorSiteAssignment> _assignments = [];
  List<SubVendorMaterialOutward> _outwards = [];
  List<VendorMaterialTransaction> _siteMaterials = [];
  List<SubVendorAccountLedgerEntry> _ledgerEntries = [];
  List<MaterialMasterItem> _masterItems = [];

  // Tab 1: Material Outward form state
  String? _outwardAssignmentId;
  DateTime _outwardDate = DateTime.now();
  String _gstMode = 'EXCLUSIVE';
  String _taxSupplyType = 'INTRA_STATE';
  bool _gstInvoiceIssued = false;
  final _outwardRemarksCtrl = TextEditingController();
  final List<_DraftOutwardItem> _draftItems = [_DraftOutwardItem()];

  // Tab 2: Direct Site Material Issue / Return form state
  String? _directAssignmentId;
  String _directTxType = 'ISSUE';
  String _directCategory = 'SOLAR_PANEL';
  DateTime _directDate = DateTime.now();
  bool _directItcEligible = true;
  double _directGstRate = 5.0;
  final _directItemCtrl = TextEditingController();
  final _directQtyCtrl = TextEditingController(text: '1');
  final _directRateCtrl = TextEditingController(text: '0');
  final _directRemarksCtrl = TextEditingController();
  bool _historyDescending = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (widget.preloadedVendors != null) {
      _vendors = widget.preloadedVendors!;
      _selectedVendorId = _vendors.isNotEmpty ? _vendors.first.id : null;
      _assignments = (widget.preloadedAssignments ?? [])
          .where((a) => a.vendorId == _selectedVendorId && a.status.toLowerCase() != 'cancelled')
          .toList();
      _outwards = widget.preloadedOutwards ?? [];
      _siteMaterials = widget.preloadedMaterials ?? [];
      _masterItems = widget.preloadedMasterItems ?? [];
      _directAssignmentId = _assignments.isNotEmpty ? _assignments.first.id : null;
      _isLoading = false;
    } else {
      _loadInitialData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _outwardRemarksCtrl.dispose();
    _directItemCtrl.dispose();
    _directQtyCtrl.dispose();
    _directRateCtrl.dispose();
    _directRemarksCtrl.dispose();
    super.dispose();
  }

  SubVendor? get _selectedVendor {
    for (final v in _vendors) {
      if (v.id == _selectedVendorId) return v;
    }
    return null;
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        SubVendorService.fetchAllVendors(),
        SubVendorService.fetchMaterialMasterCatalog(),
      ]);
      final vendors = results[0] as List<SubVendor>;
      final master = results[1] as List<MaterialMasterItem>;
      final selectedId = _selectedVendorId != null && vendors.any((v) => v.id == _selectedVendorId)
          ? _selectedVendorId
          : (vendors.isNotEmpty ? vendors.first.id : null);

      setState(() {
        _vendors = vendors;
        _masterItems = master;
        _selectedVendorId = selectedId;
      });
      await _loadVendorDetails(selectedId);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _loadVendorDetails(String? vendorId) async {
    if (vendorId == null) {
      if (mounted) {
        setState(() {
          _assignments = [];
          _outwards = [];
          _siteMaterials = [];
          _ledgerEntries = [];
          _isLoading = false;
        });
      }
      return;
    }
    try {
      final results = await Future.wait([
        SubVendorService.fetchAssignments(vendorId: vendorId),
        SubVendorService.fetchVendorMaterialOutwards(vendorId),
        SubVendorService.fetchVendorMaterials(vendorId),
        SubVendorService.fetchVendorLedgerEntries(vendorId),
      ]);
      final assignments = (results[0] as List<VendorSiteAssignment>)
          .where((a) => a.vendorId == vendorId && a.status.toLowerCase() != 'cancelled')
          .toList();
      final outwards = results[1] as List<SubVendorMaterialOutward>;
      final siteMaterials = results[2] as List<VendorMaterialTransaction>;
      final ledger = results[3] as List<SubVendorAccountLedgerEntry>;

      if (mounted) {
        setState(() {
          _assignments = assignments;
          _outwards = outwards;
          _siteMaterials = siteMaterials;
          _ledgerEntries = ledger;
          if (_outwardAssignmentId != null && !assignments.any((a) => a.id == _outwardAssignmentId)) {
            _outwardAssignmentId = null;
          }
          _directAssignmentId = assignments.any((a) => a.id == _directAssignmentId)
              ? _directAssignmentId
              : (assignments.isNotEmpty ? assignments.first.id : null);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString();
        });
      }
    }
  }

  VendorFinancialSummary get _summary => VendorFinancialSummary.compute(
        vendorId: _selectedVendorId ?? '',
        vendorCode: _selectedVendor?.vendorCode ?? '',
        vendorName: _selectedVendor?.name ?? '',
        assignments: _assignments
            .where((a) => _selectedVendorId == null || a.vendorId == _selectedVendorId)
            .toList(),
        allMaterials: _siteMaterials
            .where((m) => _selectedVendorId == null || m.vendorId == _selectedVendorId)
            .toList(),
        allPayouts: const [],
        materialOutwards: _outwards
            .where((o) => _selectedVendorId == null || o.vendorId == _selectedVendorId)
            .toList(),
        accountLedgerEntries: _ledgerEntries
            .where((e) => _selectedVendorId == null || e.vendorId == _selectedVendorId)
            .toList(),
      );

  MaterialOutwardTotalsCalculation get _outwardPreview {
    final rows = _draftItems
        .where((d) => d.materialName.trim().isNotEmpty && d.quantity > 0)
        .map((d) {
          final calc = SubVendorFinancialEngine.calculateOutwardRow(
            quantity: d.quantity,
            ratePerUnit: d.unitRate,
            gstPercentage: d.gstPercentage,
            gstMode: _gstMode,
            taxSupplyType: _taxSupplyType,
            taxCategory: d.gstPercentage <= 0 ? 'NIL_RATED' : 'TAXABLE',
          );
          return SubVendorMaterialOutwardItem(
            id: '',
            outwardId: '',
            materialId: d.materialId,
            materialName: d.materialName,
            unit: d.unit,
            quantity: calc.quantity,
            unitRate: calc.ratePerUnit,
            gstMode: calc.gstMode,
            taxSupplyType: calc.taxSupplyType,
            taxCategory: calc.taxCategory,
            baseAmount: calc.baseAmount,
            gstPercentage: calc.gstPercentage,
            gstAmount: calc.gstAmount,
            cgstPercentage: calc.cgstPercentage,
            cgstAmount: calc.cgstAmount,
            sgstPercentage: calc.sgstPercentage,
            sgstAmount: calc.sgstAmount,
            igstPercentage: calc.igstPercentage,
            igstAmount: calc.igstAmount,
            totalPrice: calc.finalAmount,
          );
        })
        .toList();
    return SubVendorFinancialEngine.calculateOutwardTotals(rows);
  }

  Future<void> _submitMaterialOutward() async {
    final vendor = _selectedVendor;
    if (vendor == null) return;
    final validDrafts = _draftItems
        .where((d) => d.materialName.trim().isNotEmpty && d.quantity > 0 && d.unitRate >= 0)
        .toList();
    if (validDrafts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least one material with name and quantity > 0.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    VendorSiteAssignment? linkedSite;
    for (final a in _assignments) {
      if (a.id == _outwardAssignmentId) linkedSite = a;
    }

    setState(() => _isSubmitting = true);
    try {
      final items = validDrafts
          .map((d) => SubVendorMaterialOutwardItem(
                id: '',
                outwardId: '',
                materialId: d.materialId,
                materialName: d.materialName.trim(),
                unit: d.unit,
                quantity: d.quantity,
                unitRate: d.unitRate,
                gstMode: _gstMode,
                taxSupplyType: _taxSupplyType,
                taxCategory: d.gstPercentage <= 0 ? 'NIL_RATED' : 'TAXABLE',
                gstPercentage: d.gstPercentage,
              ))
          .toList();

      final created = await SubVendorService.recordAdminMaterialOutward(
        vendorId: vendor.id,
        vendorName: vendor.name,
        outwardDate: _outwardDate,
        remarks: _outwardRemarksCtrl.text.trim(),
        items: items,
        assignmentId: linkedSite?.id,
        customerId: linkedSite?.customerId,
        customerName: linkedSite?.customerName,
        consumerNo: linkedSite?.consumerNo,
        taxSupplyType: _taxSupplyType,
        gstMode: _gstMode,
        gstInvoiceIssued: _gstInvoiceIssued,
      );

      if (!mounted) return;
      setState(() {
        _draftItems
          ..clear()
          ..add(_DraftOutwardItem());
        _outwardRemarksCtrl.clear();
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Material Outward ${created.outwardNumber} saved (${_currency.format(created.totalValue)})!'),
          backgroundColor: _green,
        ),
      );
      await _loadVendorDetails(vendor.id);
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save outward: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _submitDirectSiteMaterial() async {
    final vendor = _selectedVendor;
    if (vendor == null) return;
    VendorSiteAssignment? site;
    for (final a in _assignments) {
      if (a.id == _directAssignmentId) site = a;
    }
    if (site == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an Assigned Site.'), backgroundColor: Colors.red),
      );
      return;
    }
    final itemName = _directItemCtrl.text.trim();
    final qty = double.tryParse(_directQtyCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(_directRateCtrl.text.trim()) ?? -1;
    if (itemName.isEmpty || qty <= 0 || rate < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter valid item name, quantity > 0, and unit rate >= 0.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final taxable = SubVendorFinancialEngine.round2(qty * rate);
    final gst = SubVendorFinancialEngine.round2(taxable * (_directGstRate / 100.0));
    final total = SubVendorFinancialEngine.round2(taxable + gst);

    setState(() => _isSubmitting = true);
    try {
      await SubVendorService.recordAdminSiteMaterialTransaction(
        VendorMaterialTransaction(
          id: '',
          assignmentId: site.id,
          vendorId: vendor.id,
          customerId: site.customerId,
          transactionType: _directTxType,
          itemCategory: _directCategory,
          itemName: itemName,
          quantity: qty,
          unitRate: rate,
          gstRate: _directGstRate,
          taxableAmount: taxable,
          gstAmount: gst,
          totalAmount: total,
          isItcEligible: _directItcEligible,
          transactionDate: _directDate,
          remarks: _directRemarksCtrl.text.trim().isEmpty ? null : _directRemarksCtrl.text.trim(),
          createdBy: SupabaseService.currentUser?.id,
          customerName: site.customerName,
          consumerNo: site.consumerNo,
        ),
      );
      if (!mounted) return;
      setState(() {
        _directItemCtrl.clear();
        _directQtyCtrl.text = '1';
        _directRateCtrl.text = '0';
        _directRemarksCtrl.clear();
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Site Material $_directTxType saved (${_currency.format(total)})!'),
          backgroundColor: _green,
        ),
      );
      await _loadVendorDetails(vendor.id);
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save site material: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin — Sub-Vendor Material Entry'),
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isSubmitting ? null : _loadInitialData,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFF59E0B),
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.local_shipping_outlined, size: 17), text: 'Material Outward'),
            Tab(icon: Icon(Icons.home_repair_service_outlined, size: 17), text: 'Site Issue/Return'),
            Tab(icon: Icon(Icons.history_outlined, size: 17), text: 'History'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _vendors.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, color: Colors.red, size: 42),
                        const SizedBox(height: 10),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(onPressed: _loadInitialData, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    _buildVendorHeaderBar(),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildMaterialOutwardFormTab(),
                          _buildDirectSiteMaterialTab(),
                          _buildHistoryTab(),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildVendorHeaderBar() {
    final s = _summary;
    return Container(
      color: const Color(0xFFF1F5F9),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedVendorId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Select Sub-Vendor',
              prefixIcon: Icon(Icons.engineering_outlined, size: 18),
              border: OutlineInputBorder(),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
            ),
            items: _vendors
                .map((v) => DropdownMenuItem(
                      value: v.id,
                      child: Text('${v.name} (${v.vendorCode})', overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (val) async {
              setState(() {
                _selectedVendorId = val;
                _isLoading = true;
              });
              if (widget.preloadedVendors != null) {
                setState(() {
                  _assignments = (widget.preloadedAssignments ?? [])
                      .where((a) => a.vendorId == val && a.status.toLowerCase() != 'cancelled')
                      .toList();
                  _isLoading = false;
                });
              } else {
                await _loadVendorDetails(val);
              }
            },
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _statPill('Sites', '${_assignments.length} (${s.totalCapacityKw.toStringAsFixed(1)} kW)', _navy),
                const SizedBox(width: 6),
                _statPill('Input GST', _currency.format(s.totalCombinedInputGst), _green),
                const SizedBox(width: 6),
                _statPill('Net GST Payable', _currency.format(s.estimatedNetGstPayable), _amber),
                const SizedBox(width: 6),
                _statPill('Per-kW Charges', _currency.format(s.totalVendorCharges), _navy),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statPill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text('$label: $value', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _buildMaterialOutwardFormTab() {
    final preview = _outwardPreview;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        DropdownButtonFormField<String?>(
          initialValue: _outwardAssignmentId,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Issue Site (Optional — leave General for Stock)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Warehouse / General Outward')),
            ..._assignments.map((a) => DropdownMenuItem<String?>(
                  value: a.id,
                  child: Text('${a.customerName ?? 'Site'} (${a.consumerNo ?? 'N/A'}) — ${a.siteCapacityKw} kW'),
                )),
          ],
          onChanged: (v) => setState(() => _outwardAssignmentId = v),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _gstMode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'GST Mode', border: OutlineInputBorder(), isDense: true),
                items: const [
                  DropdownMenuItem(value: 'EXCLUSIVE', child: Text('Exclusive')),
                  DropdownMenuItem(value: 'INCLUSIVE', child: Text('Inclusive')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _gstMode = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _taxSupplyType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Tax Supply', border: OutlineInputBorder(), isDense: true),
                items: const [
                  DropdownMenuItem(value: 'INTRA_STATE', child: Text('CGST + SGST')),
                  DropdownMenuItem(value: 'INTER_STATE', child: Text('IGST')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _taxSupplyType = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today, size: 15),
          label: Text('Dispatch Date: ${_dateFmt.format(_outwardDate)}'),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _outwardDate,
              firstDate: DateTime(2024),
              lastDate: DateTime(2030),
            );
            if (picked != null) setState(() => _outwardDate = picked);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                'Material Items (${_draftItems.length})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _navy),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add_circle_outline, size: 16),
              label: const Text('Add Row'),
              onPressed: () => setState(() => _draftItems.add(_DraftOutwardItem())),
            ),
          ],
        ),
        ...List.generate(_draftItems.length, (i) => _buildDraftItemCard(i)),
        const SizedBox(height: 10),
        TextField(
          controller: _outwardRemarksCtrl,
          decoration: const InputDecoration(
            labelText: 'Challan / Dispatch Remarks (Optional)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Formal GST Invoice Issued', style: TextStyle(fontSize: 13)),
          value: _gstInvoiceIssued,
          onChanged: (v) => setState(() => _gstInvoiceIssued = v),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Column(
            children: [
              _summaryRow('Taxable Subtotal:', _currency.format(preview.subtotal)),
              _summaryRow('GST Amount:', _currency.format(preview.totalGst)),
              const Divider(height: 10),
              _summaryRow('Grand Total:', _currency.format(preview.grandTotal), bold: true, color: _navy),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
            icon: _isSubmitting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded, size: 18),
            label: Text(_isSubmitting ? 'Saving...' : 'Save Material Outward'),
            onPressed: _isSubmitting ? null : _submitMaterialOutward,
          ),
        ),
      ],
    );
  }

  Widget _buildDraftItemCard(int idx) {
    final item = _draftItems[idx];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Text('Item #${idx + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _navy)),
                const Spacer(),
                if (_draftItems.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _draftItems.removeAt(idx)),
                  ),
              ],
            ),
            if (_masterItems.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: item.materialId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Pick from Material Master (Optional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Custom Manual Item')),
                  ..._masterItems.map((m) => DropdownMenuItem<String?>(
                        value: m.id,
                        child: Text('${m.itemName} (${_currency.format(m.defaultRate)}/${m.unit})'),
                      )),
                ],
                onChanged: (mId) {
                  setState(() {
                    item.materialId = mId;
                    if (mId != null) {
                      final found = _masterItems.firstWhere((m) => m.id == mId);
                      item.materialName = found.itemName;
                      item.unit = found.unit;
                      item.unitRate = found.defaultRate;
                      item.gstPercentage = found.category.toUpperCase() == 'BOS' ? 18.0 : 5.0;
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
            ],
            TextFormField(
              key: ValueKey('name_${idx}_${item.materialId ?? 'manual'}'),
              initialValue: item.materialName,
              decoration: const InputDecoration(labelText: 'Material / Item Name *', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) => setState(() => item.materialName = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('qty_${idx}_${item.materialId ?? 'manual'}'),
                    initialValue: item.quantity.toString(),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Qty (${item.unit})', border: const OutlineInputBorder(), isDense: true),
                    onChanged: (v) => setState(() => item.quantity = double.tryParse(v.trim()) ?? 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextFormField(
                    key: ValueKey('rate_${idx}_${item.materialId ?? 'manual'}'),
                    initialValue: item.unitRate.toString(),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Rate (₹)', border: OutlineInputBorder(), isDense: true),
                    onChanged: (v) => setState(() => item.unitRate = double.tryParse(v.trim()) ?? 0),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: DropdownButtonFormField<double>(
                    initialValue: [0.0, 5.0, 12.0, 18.0, 28.0].contains(item.gstPercentage) ? item.gstPercentage : 5.0,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'GST %', border: OutlineInputBorder(), isDense: true),
                    items: const [
                      DropdownMenuItem(value: 0.0, child: Text('0%')),
                      DropdownMenuItem(value: 5.0, child: Text('5%')),
                      DropdownMenuItem(value: 12.0, child: Text('12%')),
                      DropdownMenuItem(value: 18.0, child: Text('18%')),
                      DropdownMenuItem(value: 28.0, child: Text('28%')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => item.gstPercentage = v);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDirectSiteMaterialTab() {
    final qty = double.tryParse(_directQtyCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(_directRateCtrl.text.trim()) ?? 0;
    final taxable = SubVendorFinancialEngine.round2(qty * rate);
    final gst = SubVendorFinancialEngine.round2(taxable * (_directGstRate / 100.0));
    final total = SubVendorFinancialEngine.round2(taxable + gst);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        DropdownButtonFormField<String?>(
          initialValue: _directAssignmentId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Assigned Customer Site *', border: OutlineInputBorder(), isDense: true),
          items: _assignments
              .map((a) => DropdownMenuItem<String?>(
                    value: a.id,
                    child: Text('${a.customerName ?? 'Site'} (${a.consumerNo ?? 'N/A'})'),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _directAssignmentId = v),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _directTxType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder(), isDense: true),
                items: const [
                  DropdownMenuItem(value: 'ISSUE', child: Text('ISSUE (To Site)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'RETURN', child: Text('RETURN (From Site)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _directTxType = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _directCategory,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder(), isDense: true),
                items: const [
                  DropdownMenuItem(value: 'SOLAR_PANEL', child: Text('Solar Panel (5%)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'INVERTER', child: Text('Inverter (5%)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'BOS', child: Text('BOS / Cable (18%)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'OTHER', child: Text('Other (0% / Custom)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      _directCategory = v;
                      if (v == 'SOLAR_PANEL' || v == 'INVERTER') {
                        _directGstRate = 5.0;
                      } else if (v == 'BOS') {
                        _directGstRate = 18.0;
                      }
                    });
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _directItemCtrl,
          decoration: const InputDecoration(labelText: 'Material Item Name *', border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _directQtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder(), isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _directRateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Unit Rate (₹)', border: OutlineInputBorder(), isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<double>(
                initialValue: _directGstRate,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'GST %', border: OutlineInputBorder(), isDense: true),
                items: const [
                  DropdownMenuItem(value: 0.0, child: Text('0%')),
                  DropdownMenuItem(value: 5.0, child: Text('5%')),
                  DropdownMenuItem(value: 12.0, child: Text('12%')),
                  DropdownMenuItem(value: 18.0, child: Text('18%')),
                  DropdownMenuItem(value: 28.0, child: Text('28%')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _directGstRate = v);
                },
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('ITC Eligible (Input GST Credit)', style: TextStyle(fontSize: 13)),
          value: _directItcEligible,
          onChanged: (v) => setState(() => _directItcEligible = v),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today, size: 15),
          label: Text('Entry Date: ${_dateFmt.format(_directDate)}'),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _directDate,
              firstDate: DateTime(2024),
              lastDate: DateTime(2030),
            );
            if (picked != null) setState(() => _directDate = picked);
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _directRemarksCtrl,
          decoration: const InputDecoration(labelText: 'Remarks (Optional)', border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Column(
            children: [
              _summaryRow('Taxable Value:', _currency.format(taxable)),
              _summaryRow('GST Amount ($_directGstRate%):', _currency.format(gst)),
              const Divider(height: 10),
              _summaryRow('Total Amount:', _currency.format(total), bold: true, color: _navy),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
            icon: _isSubmitting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded, size: 18),
            label: Text(_isSubmitting ? 'Saving...' : 'Save Site Material Entry'),
            onPressed: _isSubmitting ? null : _submitDirectSiteMaterial,
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTab() {
    final activeDirect = _siteMaterials.where((m) => m.isActive && !m.isReceiptAck).toList();
    final dateGroups = SubVendorMaterialDateGrouper.groupByDate(
      outwards: _outwards,
      siteMaterials: activeDirect,
      descending: _historyDescending,
    );
    if (dateGroups.isEmpty) {
      return const Center(child: Text('No Sub-Vendor material entries recorded yet.'));
    }
    final activeTotal = SubVendorFinancialEngine.fromPaise(
      dateGroups.fold<int>(0, (sum, g) => sum + SubVendorFinancialEngine.toPaise(g.activeTotalAmount)),
    );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        MaterialDateTimelineBar(
          summaryText: 'Outwards (${_outwards.length}) • Direct Site Issues (${activeDirect.length})',
          secondaryText: 'Active Total (${dateGroups.length} days): ${_currency.format(activeTotal)}',
          descending: _historyDescending,
          onToggleOrder: () => setState(() => _historyDescending = !_historyDescending),
          accentColor: _navy,
          newestLabel: 'Newest',
          oldestLabel: 'Oldest',
        ),
        ...dateGroups.expand((group) {
          return [
            MaterialDateGroupHeader(
              group: group,
              currency: _currency,
              accentColor: _navy,
            ),
            ...group.items.map((item) {
              if (item.isOutward) {
                final o = item.outward!;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    title: Text('${o.outwardNumber} • ${o.customerName ?? 'General / Warehouse'}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${SubVendorMaterialDateGrouper.summarizeOutwardItems(o)}\n'
                      '${_dateFmt.format(o.outwardDate)} • GST ${_currency.format(o.totalGst)} • ${o.status}',
                    ),
                    isThreeLine: true,
                    trailing: Text(_currency.format(o.totalValue), style: TextStyle(fontWeight: FontWeight.bold, color: o.isCancelled ? Colors.red : _navy)),
                  ),
                );
              }
              final m = item.siteMaterial!;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  title: Text('${m.itemName} (${m.transactionType})', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${_dateFmt.format(m.transactionDate)} • ${m.customerName ?? 'Assigned Site'} • Qty ${m.quantity} ${m.unit}'),
                  trailing: Text(_currency.format(m.totalAmount), style: TextStyle(fontWeight: FontWeight.bold, color: m.isReturn ? _green : Colors.red.shade700)),
                ),
              );
            }),
          ];
        }),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          Text(value, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.bold : FontWeight.w600, color: color ?? Colors.black87)),
        ],
      ),
    );
  }
}
