import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/sub_vendor_material_outward_pdf_service.dart';
import '../services/sub_vendor_material_outward_service.dart';
import '../services/sub_vendor_portal_service.dart';
import '../widgets/searchable_material_picker_dialog.dart';
import '../widgets/sub_vendor_dialogs.dart';

final _dateFormat = DateFormat('dd-MM-yyyy');
final _currencyFormat = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
const List<String> _unitOptions = ['NOS', 'PCS', 'KG', 'MTR', 'SET', 'BOX'];
const List<double> _gstOptions = [0.0, 5.0, 12.0, 18.0, 28.0];

/// Sub-Vendor Material Outward Tracking Screen — Complete Module containing:
/// 1. Material Outward Entry (Bulk Entry with dynamic rows & stock deduction)
/// 2. Date-wise Outward History (Search, Filter, View, Edit, Cancel & Restores)
/// 3. Outward Reports (Date-wise, Sub Vendor-wise, Material-wise + Excel & Print)
class SubVendorMaterialOutwardScreen extends StatefulWidget {
  final int initialSubTabIndex;
  const SubVendorMaterialOutwardScreen({super.key, this.initialSubTabIndex = 0});

  @override
  State<SubVendorMaterialOutwardScreen> createState() => _SubVendorMaterialOutwardScreenState();
}

class _SubVendorMaterialOutwardScreenState extends State<SubVendorMaterialOutwardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Master Data
  List<SubVendor> _vendors = [];
  List<MaterialMasterItem> _materials = [];
  List<SubVendorMaterialOutward> _allOutwards = [];
  List<VendorSiteAssignment> _assignments = [];
  List<SubVendorGstSlab> _gstSlabs = const [
    SubVendorGstSlab(id: 's0', rate: 0, label: '0% GST'),
    SubVendorGstSlab(id: 's5', rate: 5, label: '5% GST', isDefault: true),
    SubVendorGstSlab(id: 's12', rate: 12, label: '12% GST'),
    SubVendorGstSlab(id: 's18', rate: 18, label: '18% GST'),
    SubVendorGstSlab(id: 's28', rate: 28, label: '28% GST'),
    SubVendorGstSlab(id: 's-ex', rate: 0, label: 'Exempt', taxCategory: 'EXEMPT'),
    SubVendorGstSlab(id: 's-nil', rate: 0, label: 'Nil-Rated', taxCategory: 'NIL_RATED'),
  ];

  bool _isLoading = true;
  String? _errorMessage;

  // Entry Form State
  DateTime _entryDate = DateTime.now();
  SubVendor? _selectedVendor;
  VendorSiteAssignment? _selectedAssignment; // null = Warehouse/Unallocated
  String _entrySupplyType = 'INTRA_STATE'; // 'INTRA_STATE' | 'INTER_STATE'
  String _entryGstMode = 'EXCLUSIVE'; // 'EXCLUSIVE' | 'INCLUSIVE'
  bool _entryGstInvoiceIssued = false;
  final TextEditingController _remarksCtrl = TextEditingController();
  final List<_OutwardRowState> _entryRows = [];
  bool _isSavingEntry = false;

  // History Filter State
  DateTime? _filterFromDate;
  DateTime? _filterToDate;
  String _filterVendorId = 'All';
  String _filterMaterialName = '';
  final TextEditingController _searchNumberCtrl = TextEditingController();
  String _filterStatus = 'All'; // 'All', 'Active', 'Cancelled'

  // Reports State
  int _selectedReportType = 0; // 0: Date-wise, 1: Sub Vendor-wise, 2: Material-wise, 3: Period Summary
  String _periodGrouping = 'MONTHLY'; // 'DAILY', 'MONTHLY', 'FINANCIAL_YEAR'
  DateTime? _reportFromDate;
  DateTime? _reportToDate;
  String _reportVendorId = 'All';

  // Branding colors
  static const Color navyColor = Color(0xFF0D2B6F);
  static const Color greenColor = Color(0xFF059669);
  static const Color amberColor = Color(0xFFD97706);
  static const Color redColor = Color(0xFFDC2626);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this, initialIndex: widget.initialSubTabIndex);
    _loadInitialData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _remarksCtrl.dispose();
    _searchNumberCtrl.dispose();
    for (final r in _entryRows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final vendors = await SubVendorMaterialOutwardService.fetchActiveSubVendors();
      final materials = await SubVendorMaterialOutwardService.fetchMaterialMaster();
      final outwards = await SubVendorMaterialOutwardService.fetchOutwards();
      final assignments = await SubVendorMaterialOutwardService.fetchActiveSiteAssignments();
      final slabs = await SubVendorPortalService.fetchGstSlabs();

      if (mounted) {
        setState(() {
          _vendors = vendors;
          _materials = materials;
          _allOutwards = outwards;
          _assignments = assignments;
          if (slabs.isNotEmpty) _gstSlabs = slabs;
          _isLoading = false;

          // Initialize with 1 empty row if entry form is empty
          if (_entryRows.isEmpty && materials.isNotEmpty) {
            _addMaterialRow();
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  static String _normalizeUnit(String rawUnit) {
    final u = rawUnit.trim().toUpperCase();
    if (u == 'SETS') return 'SET';
    if (u == 'M' || u == 'METERS' || u == 'METRE') return 'MTR';
    if (_unitOptions.contains(u)) return u;
    return 'NOS';
  }

  void _addMaterialRow([MaterialMasterItem? initialMat, double initialQty = 1.0]) {
    final mat = initialMat ?? (_materials.isNotEmpty ? _materials.first : null);
    setState(() {
      _entryRows.add(_OutwardRowState(
        selectedMaterial: mat,
        selectedUnit: _normalizeUnit(mat?.unit ?? 'NOS'),
        quantityCtrl: TextEditingController(text: initialQty > 0 ? initialQty.toString() : '1'),
        rateCtrl: TextEditingController(
          text: mat != null && mat.defaultRate > 0 ? mat.defaultRate.toStringAsFixed(2) : '0',
        ),
        gstPercentage: 0.0,
        gstMode: _entryGstMode,
        taxSupplyType: _entrySupplyType,
      ));
    });
  }

  void _syncEntryRowsGstMeta() {
    for (final r in _entryRows) {
      r.gstMode = _entryGstMode;
      r.taxSupplyType = _entrySupplyType;
    }
  }

  void _removeMaterialRow(int index) {
    if (_entryRows.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least one material row is required.'), backgroundColor: Colors.orange),
      );
      return;
    }
    setState(() {
      final removed = _entryRows.removeAt(index);
      removed.dispose();
    });
  }

  double get _currentTotalQty =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.quantity);
  double get _currentSubtotal =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.baseAmount);
  double get _currentTotalCgst =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.cgstAmount);
  double get _currentTotalSgst =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.sgstAmount);
  double get _currentTotalIgst =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.igstAmount);
  double get _currentTotalGst =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.gstAmount);
  double get _currentGrandTotal =>
      SubVendorFinancialEngine.sumPaise(_entryRows, (r) => r.finalPrice);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Column(
        children: [
          _buildHeaderBar(),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: navyColor))
                : _errorMessage != null
                    ? _buildErrorBanner()
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildOutwardEntryTab(),
                          _buildOutwardHistoryTab(),
                          _buildOutwardReportsTab(),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // HEADER BAR WITH NAVIGATION PILLS
  // ============================================================================
  Widget _buildHeaderBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1.2)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: navyColor.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.outbox_rounded, color: navyColor, size: 24),
          ),
          const SizedBox(width: 14),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sub Vendor Material Outward Tracking',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: navyColor),
              ),
              Text(
                'Issue materials date-wise with Rate, GST billing, ledger sync, history & reports',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ],
          ),
          const Spacer(),
          // Segmented Tab Switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicator: BoxDecoration(
                color: navyColor,
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(color: navyColor.withOpacity(0.2), blurRadius: 4, offset: const Offset(0, 2)),
                ],
              ),
              labelColor: Colors.white,
              unselectedLabelColor: const Color(0xFF475569),
              labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              tabs: const [
                Tab(icon: Icon(Icons.add_shopping_cart, size: 16), text: 'Outward Entry'),
                Tab(icon: Icon(Icons.history_rounded, size: 16), text: 'Date-wise History'),
                Tab(icon: Icon(Icons.analytics_outlined, size: 16), text: 'Outward Reports'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Center(
      child: Card(
        margin: const EdgeInsets.all(24),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: redColor, size: 48),
              const SizedBox(height: 12),
              Text('Failed to load data: $_errorMessage', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadInitialData,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(backgroundColor: navyColor, foregroundColor: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================================
  // TAB 1: MATERIAL OUTWARD ENTRY
  // ============================================================================
  Widget _buildOutwardEntryTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section 1: Header Details Card
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE2E8F0))),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.inventory_2, color: navyColor, size: 20),
                      SizedBox(width: 8),
                      Text('1. Outward Dispatch Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: navyColor)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isMobile = constraints.maxWidth < 700;
                      return isMobile
                          ? Column(
                              children: [
                                _buildDatePickerField(),
                                const SizedBox(height: 14),
                                _buildVendorSelectorField(),
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(flex: 3, child: _buildDatePickerField()),
                                const SizedBox(width: 16),
                                Expanded(flex: 5, child: _buildVendorSelectorField()),
                              ],
                            );
                    },
                  ),
                  const SizedBox(height: 14),
                  // Site Selector (optional — Warehouse/Unallocated if not selected)
                  _buildSiteSelectorField(),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<String>(
                          value: _entrySupplyType,
                          decoration: InputDecoration(
                            labelText: 'Tax Supply Type',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'INTRA_STATE', child: Text('Intra-State (CGST + SGST)')),
                            DropdownMenuItem(value: 'INTER_STATE', child: Text('Inter-State (IGST)')),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _entrySupplyType = v;
                                _syncEntryRowsGstMeta();
                              });
                            }
                          },
                        ),
                      ),
                      SizedBox(
                        width: 210,
                        child: DropdownButtonFormField<String>(
                          value: _entryGstMode,
                          decoration: InputDecoration(
                            labelText: 'GST Pricing Mode',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'EXCLUSIVE', child: Text('GST Exclusive (+ GST)')),
                            DropdownMenuItem(value: 'INCLUSIVE', child: Text('GST Inclusive (Incl.)')),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _entryGstMode = v;
                                _syncEntryRowsGstMeta();
                              });
                            }
                          },
                        ),
                      ),
                      FilterChip(
                        label: const Text('GST Tax Invoice Issued'),
                        selected: _entryGstInvoiceIssued,
                        onSelected: (v) => setState(() => _entryGstInvoiceIssued = v),
                      ),
                      OutlinedButton.icon(
                        onPressed: _showManageGstSlabsDialog,
                        icon: const Icon(Icons.tune, size: 16),
                        label: const Text('GST Slabs'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Note: Recording GST breakup preserves a historical calculation snapshot and does not automatically issue a GST tax invoice.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B), fontStyle: FontStyle.italic),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _remarksCtrl,
                    decoration: InputDecoration(
                      labelText: 'Remarks / Dispatch Notes (Optional)',
                      hintText: 'e.g. Issued for Site Shindkheda (Consumer: Raju Chaudhari)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      prefixIcon: const Icon(Icons.note_alt_outlined, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Section 2: Multiple Material Rows Card
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE2E8F0))),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.format_list_bulleted_rounded, color: greenColor, size: 20),
                          SizedBox(width: 8),
                          Text('2. Material List (Add Multiple Rows)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: navyColor)),
                        ],
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _addMaterialRow(),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Material Row'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: greenColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Material Rows List
                  ..._entryRows.asMap().entries.map((entry) {
                    return _buildMaterialRowCard(
                      idx: entry.key,
                      row: entry.value,
                      onChanged: () => setState(() {}),
                      onRemove: () => _removeMaterialRow(entry.key),
                    );
                  }),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Section 3: Live Summary & Bulk Save Action Bar
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 4)),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 900;
                final kpiWrap = Wrap(
                  spacing: 24,
                  runSpacing: 14,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildSummaryKpi('Total Materials', '${_entryRows.length} Items', Icons.layers_outlined, navyColor),
                    _buildSummaryKpi('Total Quantity', _currentTotalQty.toStringAsFixed(2), Icons.numbers, amberColor),
                    _buildSummaryKpi('Taxable Value', _currencyFormat.format(_currentSubtotal), Icons.receipt_long_outlined, const Color(0xFF334155)),
                    if (_entrySupplyType == 'INTER_STATE')
                      _buildSummaryKpi('IGST', _currencyFormat.format(_currentTotalIgst), Icons.percent_rounded, const Color(0xFF0284C7))
                    else ...[
                      _buildSummaryKpi('CGST', _currencyFormat.format(_currentTotalCgst), Icons.percent_rounded, const Color(0xFF0284C7)),
                      _buildSummaryKpi('SGST', _currencyFormat.format(_currentTotalSgst), Icons.percent_rounded, const Color(0xFF0284C7)),
                    ],
                    _buildSummaryKpi('Total GST', _currencyFormat.format(_currentTotalGst), Icons.calculate_outlined, const Color(0xFF0284C7)),
                    _buildSummaryKpi('Grand Total', _currencyFormat.format(_currentGrandTotal), Icons.currency_rupee_rounded, greenColor),
                  ],
                );

                final saveBtn = ElevatedButton.icon(
                  onPressed: _isSavingEntry ? null : _handleSaveOutwardEntry,
                  icon: _isSavingEntry
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_outline, size: 18),
                  label: Text(_isSavingEntry ? 'Saving Outward...' : 'Save Material Outward'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: navyColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                );

                if (isCompact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      kpiWrap,
                      const Divider(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Target Sub-Vendor', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                Text(
                                  _selectedVendor?.name ?? 'Please select a Sub-Vendor',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: _selectedVendor != null ? greenColor : redColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          saveBtn,
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: kpiWrap),
                    const SizedBox(width: 16),
                    saveBtn,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Responsive Material Row Card (used in both Entry Tab and Edit Dialog).
  Widget _buildMaterialRowCard({
    required int idx,
    required _OutwardRowState row,
    required VoidCallback onChanged,
    required VoidCallback onRemove,
  }) {
    final materialPicker = InkWell(
      onTap: () => _openMaterialSearchDialog(row, onChanged),
      borderRadius: BorderRadius.circular(6),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Material Name *',
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(),
          suffixIcon: Icon(Icons.search, size: 18),
        ),
        child: Text(
          row.selectedMaterial?.itemName ?? 'Search or add material...',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: row.selectedMaterial != null ? FontWeight.w600 : FontWeight.normal,
            color: row.selectedMaterial != null ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );

    final qtyField = TextField(
      controller: row.quantityCtrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(
        labelText: 'Qty *',
        hintText: '0',
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(),
      ),
      onChanged: (_) => onChanged(),
    );

    final unitField = DropdownButtonFormField<String>(
      value: _unitOptions.contains(row.selectedUnit) ? row.selectedUnit : 'NOS',
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Unit',
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(),
      ),
      items: _unitOptions.map((u) => DropdownMenuItem(value: u, child: Text(u, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)))).toList(),
      onChanged: (val) {
        if (val != null) {
          row.selectedUnit = val;
          onChanged();
        }
      },
    );

    final rateField = TextField(
      controller: row.rateCtrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(
        labelText: 'Rate (₹)',
        hintText: '0.00',
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(),
      ),
      onChanged: (_) => onChanged(),
    );

    final slabItems = _gstSlabs.isNotEmpty
        ? _gstSlabs
        : _gstOptions.map((g) => SubVendorGstSlab(id: 'g-$g', rate: g, label: '${g.toInt()}%')).toList();
    String selectedSlabKey = '${row.gstPercentage.toStringAsFixed(2)}::${row.taxCategory}';
    if (!slabItems.any((s) => '${s.rate.toStringAsFixed(2)}::${s.taxCategory}' == selectedSlabKey)) {
      selectedSlabKey = '${slabItems.first.rate.toStringAsFixed(2)}::${slabItems.first.taxCategory}';
    }

    final gstField = DropdownButtonFormField<String>(
      value: selectedSlabKey,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'GST Slab',
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(),
      ),
      items: slabItems.map((s) {
        final key = '${s.rate.toStringAsFixed(2)}::${s.taxCategory}';
        return DropdownMenuItem(
          value: key,
          child: Text(s.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
        );
      }).toList(),
      onChanged: (val) {
        if (val != null) {
          final parts = val.split('::');
          row.gstPercentage = double.tryParse(parts[0]) ?? 0.0;
          row.taxCategory = parts.length > 1 ? parts[1] : 'TAXABLE';
          onChanged();
        }
      },
    );

    final priceSummary = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'GST: ${_currencyFormat.format(row.gstAmount)}',
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
          ),
          Text(
            _currencyFormat.format(row.finalPrice),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: greenColor),
          ),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 900;
          if (isDesktop) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: navyColor.withOpacity(0.1),
                  child: Text('${idx + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: navyColor)),
                ),
                const SizedBox(width: 10),
                Expanded(flex: 4, child: materialPicker),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: qtyField),
                const SizedBox(width: 10),
                SizedBox(width: 92, child: unitField),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: rateField),
                const SizedBox(width: 10),
                SizedBox(width: 88, child: gstField),
                const SizedBox(width: 10),
                SizedBox(width: 130, child: priceSummary),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: redColor, size: 20),
                  tooltip: 'Remove Row',
                  onPressed: onRemove,
                ),
              ],
            );
          }

          // Mobile / Tablet stacked layout
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: navyColor.withOpacity(0.1),
                    child: Text('${idx + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: navyColor)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: materialPicker),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: redColor, size: 20),
                    tooltip: 'Remove Row',
                    onPressed: onRemove,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(flex: 2, child: qtyField),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: unitField),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: rateField),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(flex: 2, child: gstField),
                  const SizedBox(width: 10),
                  Expanded(flex: 3, child: priceSummary),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// Opens the Central Searchable Material Master Dialog with "+ Add New Material".
  Future<void> _openMaterialSearchDialog(_OutwardRowState row, VoidCallback onChanged) async {
    final picked = await showCentralMaterialPickerDialog(
      context,
      initialMaterials: _materials,
      currentSelection: row.selectedMaterial,
      defaultUnit: row.selectedUnit,
      defaultRate: row.rate,
    );
    if (picked != null && mounted) {
      setState(() {
        row.selectedMaterial = picked;
        row.selectedUnit = _normalizeUnit(picked.unit);
        if (picked.defaultRate > 0) {
          row.rateCtrl.text = picked.defaultRate.toStringAsFixed(2);
        }
      });
      onChanged();
    }
  }

  Widget _buildDatePickerField() {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: _entryDate,
          firstDate: DateTime(2024),
          lastDate: DateTime(2030),
        );
        if (picked != null) setState(() => _entryDate = picked);
      },
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Outward Date',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          prefixIcon: const Icon(Icons.calendar_today, size: 18),
        ),
        child: Text(_dateFormat.format(_entryDate), style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _buildVendorSelectorField() {
    return DropdownButtonFormField<SubVendor>(
      value: _selectedVendor,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Select Sub Vendor *',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        prefixIcon: const Icon(Icons.person_pin_outlined, size: 18),
      ),
      items: _vendors.map((v) {
        return DropdownMenuItem(
          value: v,
          child: Text(
            '${v.name} (${v.vendorCode})',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        );
      }).toList(),
      onChanged: (val) {
        setState(() {
          _selectedVendor = val;
          _selectedAssignment = null; // reset site when vendor changes
        });
      },
    );
  }

  /// Site Selector: optional Customer Site link for this outward dispatch.
  Widget _buildSiteSelectorField() {
    final vendorAssignments = _selectedVendor == null
        ? <VendorSiteAssignment>[]
        : _assignments.where((a) => a.vendorId == _selectedVendor!.id).toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: DropdownButtonFormField<VendorSiteAssignment?>(
            value: _selectedAssignment,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Customer Site (Optional)',
              hintText: 'Warehouse / Unallocated',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              prefixIcon: const Icon(Icons.location_on_outlined, size: 18, color: Color(0xFF0284C7)),
              suffixIcon: _selectedAssignment != null
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      tooltip: 'Clear Site Link',
                      onPressed: () => setState(() => _selectedAssignment = null),
                    )
                  : null,
            ),
            items: [
              const DropdownMenuItem<VendorSiteAssignment?>(
                value: null,
                child: Text('🏭 Warehouse (Unallocated)', style: TextStyle(color: Color(0xFF64748B))),
              ),
              ...vendorAssignments.map((a) => DropdownMenuItem<VendorSiteAssignment?>(
                value: a,
                child: Text(
                  '📍 ${a.customerName ?? 'Site'} ${a.consumerNo != null ? "(${a.consumerNo})" : ""}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              )),
            ],
            onChanged: _selectedVendor == null ? null : (val) => setState(() => _selectedAssignment = val),
          ),
        ),
        const SizedBox(width: 8),
        // "+ Assign Site" button
        OutlinedButton.icon(
          icon: const Icon(Icons.add_location_alt_outlined, size: 16),
          label: const Text('Assign Site'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            foregroundColor: navyColor,
          ),
          onPressed: () async {
            final result = await showDialog<bool>(
              context: context,
              builder: (_) => AssignSiteDialog(
                vendors: _vendors,
                preselectedVendorId: _selectedVendor?.id,
              ),
            );
            if (result == true && mounted) {
              // Reload assignments and auto-select the vendor's latest site
              final refreshed = await SubVendorMaterialOutwardService.fetchActiveSiteAssignments();
              setState(() {
                _assignments = refreshed;
                if (_selectedVendor != null) {
                  final vendorSites = refreshed.where((a) => a.vendorId == _selectedVendor!.id).toList();
                  if (vendorSites.isNotEmpty) {
                    _selectedAssignment = vendorSites.last;
                  }
                }
              });
            }
          },
        ),
      ],
    );
  }

  Widget _buildSummaryKpi(String label, String value, IconData icon, Color color) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
            Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ],
    );
  }

  Future<void> _handleSaveOutwardEntry() async {
    if (_selectedVendor == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a Sub-Vendor.'), backgroundColor: redColor),
      );
      return;
    }

    if (_entryRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one material row.'), backgroundColor: redColor),
      );
      return;
    }

    final List<SubVendorMaterialOutwardItem> items = [];
    for (int i = 0; i < _entryRows.length; i++) {
      final r = _entryRows[i];
      if (r.selectedMaterial == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Row ${i + 1}: Please select a material.'), backgroundColor: redColor),
        );
        return;
      }
      final q = r.quantity;
      if (q <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Row ${i + 1}: Quantity must be greater than zero.'), backgroundColor: redColor),
        );
        return;
      }
      if (r.rate < 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Row ${i + 1}: Rate cannot be negative.'), backgroundColor: redColor),
        );
        return;
      }

      items.add(SubVendorMaterialOutwardItem(
        id: '',
        outwardId: '',
        materialId: r.selectedMaterial!.id,
        materialName: r.selectedMaterial!.itemName,
        unit: r.selectedUnit,
        quantity: q,
        unitRate: r.rate,
        gstMode: _entryGstMode,
        taxSupplyType: _entrySupplyType,
        taxCategory: r.taxCategory,
        baseAmount: r.baseAmount,
        gstPercentage: r.gstPercentage,
        gstAmount: r.gstAmount,
        cgstPercentage: r.calc.cgstPercentage,
        cgstAmount: r.cgstAmount,
        sgstPercentage: r.calc.sgstPercentage,
        sgstAmount: r.sgstAmount,
        igstPercentage: r.calc.igstPercentage,
        igstAmount: r.igstAmount,
        totalPrice: r.finalPrice,
      ));
    }

    setState(() => _isSavingEntry = true);

    try {
      final created = await SubVendorMaterialOutwardService.recordOutward(
        vendorId: _selectedVendor!.id,
        vendorName: _selectedVendor!.name,
        outwardDate: _entryDate,
        remarks: _remarksCtrl.text.trim().isNotEmpty ? _remarksCtrl.text.trim() : null,
        items: items,
        assignmentId: _selectedAssignment?.id,
        customerId: _selectedAssignment?.customerId,
        customerName: _selectedAssignment?.customerName,
        consumerNo: _selectedAssignment?.consumerNo,
        taxSupplyType: _entrySupplyType,
        gstMode: _entryGstMode,
        gstInvoiceIssued: _entryGstInvoiceIssued,
      );

      // Refresh outwards list
      await _loadInitialData();

      // Reset form
      _remarksCtrl.clear();
      _entryRows.clear();
      _selectedAssignment = null;
      _addMaterialRow();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Material Outward ${created.outwardNumber} saved (${_currencyFormat.format(created.totalValue)})'
                    '${created.customerName != null ? " → Site: ${created.customerName}" : ""}!',
                  ),
                ),
              ],
            ),
            backgroundColor: greenColor,
            behavior: SnackBarBehavior.floating,
          ),
        );

        // Switch to history tab
        _tabController.animateTo(1);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '').replaceAll('StateError: ', '')),
            backgroundColor: redColor,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingEntry = false);
    }
  }

  // ============================================================================
  // TAB 2: DATE-WISE OUTWARD HISTORY
  // ============================================================================
  Widget _buildOutwardHistoryTab() {
    final filtered = SubVendorMaterialOutwardService.filterOutwards(
      _allOutwards,
      fromDate: _filterFromDate,
      toDate: _filterToDate,
      vendorId: _filterVendorId,
      materialName: _filterMaterialName,
      outwardNumber: _searchNumberCtrl.text,
      includeCancelled: _filterStatus != 'Active',
    ).where((e) {
      if (_filterStatus == 'Active') return e.isActive;
      if (_filterStatus == 'Cancelled') return e.isCancelled;
      return true;
    }).toList();

    return Column(
      children: [
        // Filter Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: Colors.white,
          child: Column(
            children: [
              Row(
                children: [
                  // From Date
                  InkWell(
                    onTap: () async {
                      final p = await showDatePicker(
                        context: context,
                        initialDate: _filterFromDate ?? DateTime.now().subtract(const Duration(days: 30)),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2030),
                      );
                      if (p != null) setState(() => _filterFromDate = p);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFCBD5E1)), borderRadius: BorderRadius.circular(6)),
                      child: Row(
                        children: [
                          const Icon(Icons.date_range, size: 16, color: navyColor),
                          const SizedBox(width: 6),
                          Text(_filterFromDate != null ? _dateFormat.format(_filterFromDate!) : 'From Date', style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // To Date
                  InkWell(
                    onTap: () async {
                      final p = await showDatePicker(
                        context: context,
                        initialDate: _filterToDate ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2030),
                      );
                      if (p != null) setState(() => _filterToDate = p);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFCBD5E1)), borderRadius: BorderRadius.circular(6)),
                      child: Row(
                        children: [
                          const Icon(Icons.date_range, size: 16, color: navyColor),
                          const SizedBox(width: 6),
                          Text(_filterToDate != null ? _dateFormat.format(_filterToDate!) : 'To Date', style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Vendor Filter
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _filterVendorId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Filter Vendor',
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: 'All', child: Text('All Sub-Vendors', style: TextStyle(fontSize: 12))),
                        ..._vendors.map((v) => DropdownMenuItem(value: v.id, child: Text(v.name, style: const TextStyle(fontSize: 12)))),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _filterVendorId = val);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Outward Number Search
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _searchNumberCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Outward Number',
                        hintText: 'OUT-...',
                        prefixIcon: Icon(Icons.search, size: 16),
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Status Filter
                  DropdownButton<String>(
                    value: _filterStatus,
                    items: const [
                      DropdownMenuItem(value: 'All', child: Text('All Status', style: TextStyle(fontSize: 12))),
                      DropdownMenuItem(value: 'Active', child: Text('Active Only', style: TextStyle(fontSize: 12))),
                      DropdownMenuItem(value: 'Cancelled', child: Text('Cancelled Only', style: TextStyle(fontSize: 12))),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _filterStatus = val);
                    },
                  ),
                  const SizedBox(width: 8),
                  // Clear Filters
                  IconButton(
                    icon: const Icon(Icons.refresh, color: navyColor, size: 20),
                    tooltip: 'Reset Filters',
                    onPressed: () {
                      setState(() {
                        _filterFromDate = null;
                        _filterToDate = null;
                        _filterVendorId = 'All';
                        _filterMaterialName = '';
                        _searchNumberCtrl.clear();
                        _filterStatus = 'All';
                      });
                    },
                  ),
                ],
              ),
            ],
          ),
        ),

        // History Table / List
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.inventory_2_outlined, size: 48, color: Colors.grey),
                      SizedBox(height: 12),
                      Text('No outward entries found matching criteria.', style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: filtered.length,
                  itemBuilder: (context, i) {
                    final outward = filtered[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: outward.isCancelled ? Colors.red.shade200 : const Color(0xFFE2E8F0)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            // Icon Status
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: outward.isActive ? greenColor.withOpacity(0.1) : redColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                outward.isActive ? Icons.outbox : Icons.cancel_outlined,
                                color: outward.isActive ? greenColor : redColor,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 16),
                            // Details
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        outward.outwardNumber,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: outward.isActive ? navyColor : Colors.grey.shade600,
                                          decoration: outward.isCancelled ? TextDecoration.lineThrough : null,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: outward.isActive ? Colors.green.shade50 : Colors.red.shade50,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          outward.status.toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: outward.isActive ? Colors.green.shade800 : Colors.red.shade800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Sub-Vendor: ${outward.vendorName} | Date: ${_dateFormat.format(outward.outwardDate)}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                  ),
                                  // Site Chip
                                  if (outward.isSiteAllocated)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFEFF6FF),
                                              borderRadius: BorderRadius.circular(4),
                                              border: Border.all(color: const Color(0xFF93C5FD)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.location_on, size: 11, color: Color(0xFF0284C7)),
                                                const SizedBox(width: 3),
                                                Text(
                                                  'Site: ${outward.customerName ?? "Linked"}${outward.consumerNo != null ? " (${outward.consumerNo})" : ""}',
                                                  style: const TextStyle(fontSize: 10, color: Color(0xFF0284C7), fontWeight: FontWeight.w600),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: const Text('🏭 Warehouse (Unallocated)', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                      ),
                                    ),
                                  if (outward.remarks != null && outward.remarks!.isNotEmpty)
                                    Text('Notes: ${outward.remarks}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                  if (outward.isCancelled && outward.cancellationReason != null)
                                    Text(
                                      'Cancellation Reason: ${outward.cancellationReason}',
                                      style: const TextStyle(fontSize: 11, color: redColor, fontWeight: FontWeight.bold),
                                    ),
                                ],
                              ),
                            ),
                            // Items and Quantity Summary
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${outward.totalItems} Materials Included', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                  Text('Total Qty: ${outward.totalQuantity.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12, color: amberColor, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                            // Action Buttons
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Link/Change Site
                                if (outward.isActive)
                                  IconButton(
                                    icon: Icon(
                                      outward.isSiteAllocated ? Icons.edit_location_alt_outlined : Icons.add_location_alt_outlined,
                                      color: const Color(0xFF0284C7),
                                      size: 20,
                                    ),
                                    tooltip: outward.isSiteAllocated ? 'Change / Unlink Site' : 'Link Customer Site',
                                    onPressed: () => _showLinkSiteDialog(outward),
                                  ),
                                // View Details
                                IconButton(
                                  icon: const Icon(Icons.visibility_outlined, color: navyColor, size: 20),
                                  tooltip: 'View Material Details',
                                  onPressed: () => _showOutwardDetailsDialog(outward),
                                ),
                                // Print Slip
                                IconButton(
                                  icon: const Icon(Icons.print_outlined, color: greenColor, size: 20),
                                  tooltip: 'Print Outward Slip',
                                  onPressed: () async {
                                    final bytes = await SubVendorMaterialOutwardPdfService.generateOutwardSlipPdfBytes(outward);
                                    await Printing.layoutPdf(onLayout: (_) => bytes, name: 'Outward_${outward.outwardNumber}.pdf');
                                  },
                                ),
                                // Edit
                                if (outward.isActive)
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, color: amberColor, size: 20),
                                    tooltip: 'Edit Outward Entry',
                                    onPressed: () => _showEditOutwardDialog(outward),
                                  ),
                                // Cancel
                                if (outward.isActive)
                                  IconButton(
                                    icon: const Icon(Icons.cancel_outlined, color: redColor, size: 20),
                                    tooltip: 'Cancel Outward Entry',
                                    onPressed: () => _showCancelOutwardDialog(outward),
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

  // ============================================================================
  // TAB 3: OUTWARD REPORTS & EXPORTS
  // ============================================================================
  Widget _buildOutwardReportsTab() {
    final activeOutwards = SubVendorMaterialOutwardService.filterOutwards(
      _allOutwards,
      fromDate: _reportFromDate,
      toDate: _reportToDate,
      vendorId: _reportVendorId,
      includeCancelled: false, // Rule 7: Cancelled entries must not count in active totals
    );

    return Column(
      children: [
        // Report Selector & Filter Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          color: Colors.white,
          child: Row(
            children: [
              // Segmented Report Types
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('A. Date-wise Report', style: TextStyle(fontSize: 12))),
                  ButtonSegment(value: 1, label: Text('B. Sub Vendor-wise', style: TextStyle(fontSize: 12))),
                  ButtonSegment(value: 2, label: Text('C. Material-wise', style: TextStyle(fontSize: 12))),
                  ButtonSegment(value: 3, label: Text('D. Daily / Monthly / FY', style: TextStyle(fontSize: 12))),
                ],
                selected: {_selectedReportType},
                onSelectionChanged: (set) {
                  setState(() => _selectedReportType = set.first);
                },
              ),
              const Spacer(),
              // Export to Excel Button
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view_outlined, color: greenColor, size: 18),
                label: const Text('Export Excel (CSV)', style: TextStyle(color: greenColor, fontWeight: FontWeight.bold)),
                style: OutlinedButton.styleFrom(side: const BorderSide(color: greenColor)),
                onPressed: () => _handleExportReportCsv(activeOutwards),
              ),
              const SizedBox(width: 10),
              // Print / PDF Button
              ElevatedButton.icon(
                icon: const Icon(Icons.print, size: 18),
                label: const Text('Print / PDF Report'),
                style: ElevatedButton.styleFrom(backgroundColor: navyColor, foregroundColor: Colors.white),
                onPressed: () => _handlePrintReportPdf(activeOutwards),
              ),
            ],
          ),
        ),

        // Report Content View
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _selectedReportType == 0
                ? _buildDateWiseReportView(activeOutwards)
                : _selectedReportType == 1
                    ? _buildSubVendorWiseReportView(activeOutwards)
                    : _selectedReportType == 2
                        ? _buildMaterialWiseReportView(activeOutwards)
                        : _buildPeriodSummaryReportView(activeOutwards),
          ),
        ),
      ],
    );
  }

  // Report A View: Date-wise List (with Full Monetary Subtotal, GST, Grand Total)
  Widget _buildDateWiseReportView(List<SubVendorMaterialOutward> outwards) {
    final rows = SubVendorMaterialOutwardService.generateDateWiseReportRows(outwards);
    final totalQty = SubVendorFinancialEngine.sumPaise(rows, (r) => r['quantity'] as double);
    final totalSub = SubVendorFinancialEngine.sumPaise(rows, (r) => r['base_amount'] as double);
    final totalGst = SubVendorFinancialEngine.sumPaise(rows, (r) => r['gst_amount'] as double);
    final totalVal = SubVendorFinancialEngine.sumPaise(rows, (r) => r['total_price'] as double);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Date-wise Material Outward Report', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: navyColor)),
                Text(
                  'Items: ${rows.length} | Qty: ${totalQty.toStringAsFixed(2)} | Subtotal: ${_currencyFormat.format(totalSub)} | GST: ${_currencyFormat.format(totalGst)} | Grand Total: ${_currencyFormat.format(totalVal)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: greenColor, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('No active outward records for the selected period.'))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(const Color(0xFFF1F5F9)),
                        columns: const [
                          DataColumn(label: Text('Outward No', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Sub Vendor', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Material Name', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Unit', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Qty', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                          DataColumn(label: Text('Rate (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                          DataColumn(label: Text('Base Amt (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                          DataColumn(label: Text('GST %', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                          DataColumn(label: Text('GST Amt (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                          DataColumn(label: Text('Final Total (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                        ],
                        rows: rows.map((r) {
                          return DataRow(
                            cells: [
                              DataCell(Text(r['outward_number'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                              DataCell(Text(_dateFormat.format(r['outward_date'] as DateTime), style: const TextStyle(fontSize: 12))),
                              DataCell(Text(r['vendor_name'].toString(), style: const TextStyle(fontSize: 12))),
                              DataCell(Text(r['material_name'].toString(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                              DataCell(Text(r['unit'].toString(), style: const TextStyle(fontSize: 12))),
                              DataCell(Text((r['quantity'] as double).toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.bold))),
                              DataCell(Text(_currencyFormat.format(r['unit_rate'] as double), style: const TextStyle(fontSize: 12))),
                              DataCell(Text(_currencyFormat.format(r['base_amount'] as double), style: const TextStyle(fontSize: 12))),
                              DataCell(Text('${(r['gst_percentage'] as double).toStringAsFixed(0)}%', style: const TextStyle(fontSize: 12))),
                              DataCell(Text(_currencyFormat.format(r['gst_amount'] as double), style: const TextStyle(fontSize: 12))),
                              DataCell(Text(_currencyFormat.format(r['total_price'] as double), style: const TextStyle(fontWeight: FontWeight.bold, color: greenColor))),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // Report B View: Sub Vendor-wise Summary (with exact Subtotal, GST & Total Value)
  Widget _buildSubVendorWiseReportView(List<SubVendorMaterialOutward> outwards) {
    final summaries = SubVendorMaterialOutwardService.generateSubVendorWiseSummary(outwards);

    return ListView.builder(
      itemCount: summaries.length,
      itemBuilder: (context, i) {
        final v = summaries[i];
        final matSummary = v['materials_summary'] as Map<String, double>;
        final matValSummary = (v['materials_value_summary'] as Map<String, double>?) ?? const {};

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(v['vendor_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: navyColor)),
                    Text(
                      'Entries: ${v['total_outwards']} | Qty: ${(v['total_quantity'] as double).toStringAsFixed(2)} | Subtotal: ${_currencyFormat.format((v['total_subtotal'] as num?)?.toDouble() ?? 0)} | GST: ${_currencyFormat.format((v['total_gst'] as num?)?.toDouble() ?? 0)} | Grand Total: ${_currencyFormat.format((v['total_value'] as num?)?.toDouble() ?? 0)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: greenColor, fontSize: 12.5),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Material-wise Issued Summary:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: matSummary.entries.map((m) {
                    final val = matValSummary[m.key] ?? 0.0;
                    return Chip(
                      backgroundColor: const Color(0xFFF1F5F9),
                      label: Text('${m.key}: ${m.value.toStringAsFixed(2)} (${_currencyFormat.format(val)})', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Report C View: Material-wise Summary (with Taxable, GST & Grand Total ₹)
  Widget _buildMaterialWiseReportView(List<SubVendorMaterialOutward> outwards) {
    final summaries = SubVendorMaterialOutwardService.generateMaterialWiseSummary(outwards);

    return ListView.builder(
      itemCount: summaries.length,
      itemBuilder: (context, i) {
        final m = summaries[i];
        final vBreakdown = m['vendor_breakdown'] as Map<String, double>;
        final vValBreakdown = (m['vendor_value_breakdown'] as Map<String, double>?) ?? const {};

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(m['material_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: navyColor)),
                    Text(
                      'Qty: ${(m['total_quantity'] as double).toStringAsFixed(2)} ${m['unit']} | Taxable: ${_currencyFormat.format((m['total_taxable'] as num?)?.toDouble() ?? 0)} | GST: ${_currencyFormat.format((m['total_gst'] as num?)?.toDouble() ?? 0)} | Total: ${_currencyFormat.format((m['total_value'] as num?)?.toDouble() ?? 0)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: amberColor, fontSize: 12.5),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Sub-Vendor Breakdown:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: vBreakdown.entries.map((v) {
                    final val = vValBreakdown[v.key] ?? 0.0;
                    return Chip(
                      avatar: const Icon(Icons.person, size: 14, color: navyColor),
                      backgroundColor: navyColor.withOpacity(0.06),
                      label: Text('${v.key}: ${v.value.toStringAsFixed(2)} ${m['unit']} (${_currencyFormat.format(val)})', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Report D View: Daily / Monthly / Financial Year Reconciliation
  Widget _buildPeriodSummaryReportView(List<SubVendorMaterialOutward> outwards) {
    final periods = SubVendorMaterialOutwardService.generatePeriodSummary(
      outwards,
      grouping: _periodGrouping,
    );
    final totalSub = SubVendorFinancialEngine.sumPaise(periods, (p) => p.subtotal);
    final totalGst = SubVendorFinancialEngine.sumPaise(periods, (p) => p.totalGst);
    final totalGrand = SubVendorFinancialEngine.sumPaise(periods, (p) => p.grandTotal);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Color(0xFFE2E8F0))),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Text('Period Reconciliation:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: navyColor)),
                    const SizedBox(width: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'DAILY', label: Text('Daily', style: TextStyle(fontSize: 11))),
                        ButtonSegment(value: 'MONTHLY', label: Text('Monthly', style: TextStyle(fontSize: 11))),
                        ButtonSegment(value: 'FINANCIAL_YEAR', label: Text('Financial Year', style: TextStyle(fontSize: 11))),
                      ],
                      selected: {_periodGrouping},
                      onSelectionChanged: (s) => setState(() => _periodGrouping = s.first),
                    ),
                  ],
                ),
                Text(
                  'Subtotal: ${_currencyFormat.format(totalSub)} | GST: ${_currencyFormat.format(totalGst)} | Combined Outwards: ${_currencyFormat.format(totalGrand)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: greenColor, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: periods.isEmpty
                ? const Center(child: Text('No active outward entries in selected range.'))
                : SingleChildScrollView(
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(const Color(0xFFF1F5F9)),
                      columns: const [
                        DataColumn(label: Text('Period', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Outwards', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                        DataColumn(label: Text('Total Qty', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                        DataColumn(label: Text('Subtotal (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                        DataColumn(label: Text('Total GST (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                        DataColumn(label: Text('Grand Total (₹)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                      ],
                      rows: periods.map((p) {
                        return DataRow(cells: [
                          DataCell(Text(p.periodLabel, style: const TextStyle(fontWeight: FontWeight.bold))),
                          DataCell(Text('${p.entryCount}')),
                          DataCell(Text(p.totalQuantity.toStringAsFixed(2))),
                          DataCell(Text(_currencyFormat.format(p.subtotal))),
                          DataCell(Text(_currencyFormat.format(p.totalGst))),
                          DataCell(Text(_currencyFormat.format(p.grandTotal), style: const TextStyle(fontWeight: FontWeight.bold, color: greenColor))),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // Handle Export CSV
  Future<void> _handleExportReportCsv(List<SubVendorMaterialOutward> outwards) async {
    try {
      if (_selectedReportType == 0) {
        await SubVendorMaterialOutwardPdfService.exportDateWiseReportCsv(outwards);
      } else if (_selectedReportType == 1) {
        final summaries = SubVendorMaterialOutwardService.generateSubVendorWiseSummary(outwards);
        await SubVendorMaterialOutwardPdfService.exportSubVendorWiseReportCsv(summaries);
      } else if (_selectedReportType == 2) {
        final summaries = SubVendorMaterialOutwardService.generateMaterialWiseSummary(outwards);
        await SubVendorMaterialOutwardPdfService.exportMaterialWiseReportCsv(summaries);
      } else {
        final periods = SubVendorMaterialOutwardService.generatePeriodSummary(outwards, grouping: _periodGrouping);
        await SubVendorMaterialOutwardPdfService.exportPeriodReportCsv(periods, grouping: _periodGrouping);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Report exported to CSV successfully!'), backgroundColor: greenColor),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $e'), backgroundColor: redColor));
      }
    }
  }

  // Handle Print PDF
  Future<void> _handlePrintReportPdf(List<SubVendorMaterialOutward> outwards) async {
    try {
      Uint8List bytes;
      String docName;
      if (_selectedReportType == 0) {
        bytes = await SubVendorMaterialOutwardPdfService.generateDateWiseReportPdfBytes(outwards);
        docName = 'Date_Wise_Material_Outward_Report.pdf';
      } else if (_selectedReportType == 1) {
        final summaries = SubVendorMaterialOutwardService.generateSubVendorWiseSummary(outwards);
        bytes = await SubVendorMaterialOutwardPdfService.generateSubVendorWiseReportPdfBytes(summaries);
        docName = 'Sub_Vendor_Wise_Material_Report.pdf';
      } else if (_selectedReportType == 2) {
        final summaries = SubVendorMaterialOutwardService.generateMaterialWiseSummary(outwards);
        bytes = await SubVendorMaterialOutwardPdfService.generateMaterialWiseReportPdfBytes(summaries);
        docName = 'Material_Wise_Distribution_Report.pdf';
      } else {
        final periods = SubVendorMaterialOutwardService.generatePeriodSummary(outwards, grouping: _periodGrouping);
        bytes = await SubVendorMaterialOutwardPdfService.generatePeriodReportPdfBytes(periods, grouping: _periodGrouping);
        docName = 'Period_Material_Outward_Report_$_periodGrouping.pdf';
      }

      await Printing.layoutPdf(onLayout: (_) => bytes, name: docName);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Print failed: $e'), backgroundColor: redColor));
      }
    }
  }

  // ============================================================================
  // DIALOGS: VIEW DETAILS, EDIT, CANCEL
  // ============================================================================

  void _showOutwardDetailsDialog(SubVendorMaterialOutward outward) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.outbox, color: navyColor),
              const SizedBox(width: 8),
              Text('Outward Details: ${outward.outwardNumber}'),
            ],
          ),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _dialogInfoRow('Sub-Vendor:', outward.vendorName),
                  _dialogInfoRow('Dispatch Date:', _dateFormat.format(outward.outwardDate)),
                  _dialogInfoRow('Status:', outward.status, color: outward.isActive ? greenColor : redColor),
                  _dialogInfoRow('Supply & GST Mode:', '${outward.isInterState ? 'Inter-State (IGST)' : 'Intra-State (CGST+SGST)'} • ${outward.isInclusiveGst ? 'GST Inclusive' : 'GST Exclusive'}'),
                  _dialogInfoRow('Tax Invoice Issued:', outward.gstInvoiceIssued ? 'Yes' : 'No (Calculation Snapshot Only)'),
                  if (outward.createdAt != null) _dialogInfoRow('Created At:', DateFormat('dd-MM-yyyy hh:mm a').format(outward.createdAt!.toLocal())),
                  if (outward.updatedAt != null) _dialogInfoRow('Updated At:', DateFormat('dd-MM-yyyy hh:mm a').format(outward.updatedAt!.toLocal())),
                  if (outward.editReason != null && outward.editReason!.isNotEmpty)
                    _dialogInfoRow('Last Edit Reason:', outward.editReason!, color: amberColor),
                  if (outward.isCancelled && outward.cancellationReason != null)
                    _dialogInfoRow('Cancel Reason:', outward.cancellationReason!, color: redColor),
                  if (outward.isSiteAllocated) ...[
                    _dialogInfoRow('Customer Site:', outward.customerName ?? 'Linked', color: const Color(0xFF0284C7)),
                    if (outward.consumerNo != null) _dialogInfoRow('Consumer No:', outward.consumerNo!),
                  ] else
                    _dialogInfoRow('Destination:', '🏭 Warehouse (Unallocated)'),
                  if (outward.remarks != null) _dialogInfoRow('Remarks:', outward.remarks!),
                  const SizedBox(height: 16),
                  const Text('Issued Materials & GST Breakup:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: navyColor)),
                  const SizedBox(height: 8),
                  Table(
                    border: TableBorder.all(color: const Color(0xFFE2E8F0)),
                    columnWidths: const {
                      0: FixedColumnWidth(28),
                      1: FlexColumnWidth(2.6),
                      2: FixedColumnWidth(48),
                      3: FixedColumnWidth(52),
                      4: FixedColumnWidth(76),
                      5: FixedColumnWidth(68),
                      6: FixedColumnWidth(68),
                      7: FixedColumnWidth(84),
                    },
                    children: [
                      const TableRow(
                        decoration: BoxDecoration(color: Color(0xFFF1F5F9)),
                        children: [
                          Padding(padding: EdgeInsets.all(5), child: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('Material Name', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('Qty', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('Unit', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('Basic (₹)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('GST', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('Breakup', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          Padding(padding: EdgeInsets.all(5), child: Text('Final (₹)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                        ],
                      ),
                      ...outward.items.asMap().entries.map((entry) {
                        final idx = entry.key + 1;
                        final item = entry.value;
                        final taxText = item.taxCategory != 'TAXABLE'
                            ? item.taxCategory
                            : (outward.isInterState
                                ? 'IGST ${_currencyFormat.format(item.igstAmount)}'
                                : 'C:${item.cgstAmount.toStringAsFixed(0)} S:${item.sgstAmount.toStringAsFixed(0)}');
                        return TableRow(
                          children: [
                            Padding(padding: const EdgeInsets.all(5), child: Text('$idx', style: const TextStyle(fontSize: 11))),
                            Padding(padding: const EdgeInsets.all(5), child: Text('${item.materialName}\n@ ${_currencyFormat.format(item.unitRate)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
                            Padding(padding: const EdgeInsets.all(5), child: Text(item.quantity.toStringAsFixed(2), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                            Padding(padding: const EdgeInsets.all(5), child: Text(item.unit, style: const TextStyle(fontSize: 11))),
                            Padding(padding: const EdgeInsets.all(5), child: Text(_currencyFormat.format(item.baseAmount), style: const TextStyle(fontSize: 11))),
                            Padding(padding: const EdgeInsets.all(5), child: Text('${item.gstPercentage.toStringAsFixed(0)}%\n${_currencyFormat.format(item.gstAmount)}', style: const TextStyle(fontSize: 10))),
                            Padding(padding: const EdgeInsets.all(5), child: Text(taxText, style: const TextStyle(fontSize: 10))),
                            Padding(padding: const EdgeInsets.all(5), child: Text(_currencyFormat.format(item.totalPrice), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: greenColor))),
                          ],
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE2E8F0))),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        Text('Taxable: ${_currencyFormat.format(outward.subtotal)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        if (outward.isInterState)
                          Text('IGST: ${_currencyFormat.format(outward.totalIgst)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))
                        else ...[
                          Text('CGST: ${_currencyFormat.format(outward.totalCgst)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          Text('SGST: ${_currencyFormat.format(outward.totalSgst)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                        Text('Total GST: ${_currencyFormat.format(outward.totalGst)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0284C7))),
                        Text('Grand Total: ${_currencyFormat.format(outward.totalValue)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: greenColor)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Audit History:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: navyColor)),
                  const SizedBox(height: 6),
                  FutureBuilder<List<SubVendorMaterialOutwardAudit>>(
                    future: SubVendorMaterialOutwardService.fetchAudits(outward.id),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
                      }
                      final logs = snap.data ?? [];
                      if (logs.isEmpty) {
                        return const Text('No audit history logs available.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B)));
                      }
                      return Column(
                        children: logs.map((a) => Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: a.action == 'CANCEL' ? redColor.withOpacity(0.1) : amberColor.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(a.action, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: a.action == 'CANCEL' ? redColor : amberColor)),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(a.description, style: const TextStyle(fontSize: 12)),
                                    Text(DateFormat('dd-MM-yyyy hh:mm a').format(a.createdAt.toLocal()), style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ElevatedButton.icon(
              onPressed: () async {
                final bytes = await SubVendorMaterialOutwardPdfService.generateOutwardSlipPdfBytes(outward);
                await Printing.layoutPdf(onLayout: (_) => bytes, name: 'Outward_${outward.outwardNumber}.pdf');
              },
              icon: const Icon(Icons.print, size: 16),
              label: const Text('Print Slip'),
              style: ElevatedButton.styleFrom(backgroundColor: navyColor, foregroundColor: Colors.white),
            ),
          ],
        );
      },
    );
  }

  /// Link, change, or unlink a Customer Site for an existing outward dispatch.
  Future<void> _showLinkSiteDialog(SubVendorMaterialOutward outward) async {
    String? linkedLabel;
    final saved = await showLinkMaterialSiteDialog(
      context: context,
      title: 'Link Site — ${outward.outwardNumber}',
      subtitle: 'Outward: ${outward.outwardNumber}  |  ${outward.vendorName}',
      vendorId: outward.vendorId,
      vendors: _vendors,
      initialAssignments: _assignments,
      currentAssignmentId: outward.assignmentId,
      allowWarehouseUnallocated: true,
      onConfirm: (picked) async {
        await SubVendorMaterialOutwardService.linkSiteToOutward(
          outwardId: outward.id,
          assignment: picked,
        );
        linkedLabel = picked != null
            ? 'Linked to Site: ${picked.customerName ?? picked.id}'
            : 'Unlinked — moved back to Warehouse';
      },
    );
    if (saved && mounted) {
      await _loadInitialData();
      if (mounted && linkedLabel != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(linkedLabel!), backgroundColor: greenColor),
        );
      }
    }
  }

  void _showCancelOutwardDialog(SubVendorMaterialOutward outward) {
    final reasonCtrl = TextEditingController(text: 'Cancelled by Admin');
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: redColor),
              SizedBox(width: 8),
              Text('Cancel Outward Entry?'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cancelling entry "${outward.outwardNumber}" will exclude it from active outward totals and reverse its ledger debit effect.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cancellation Reason',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('No, Keep Active')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await SubVendorMaterialOutwardService.cancelOutward(outward.id, reason: reasonCtrl.text.trim());
                  await _loadInitialData();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Outward ${outward.outwardNumber} cancelled!'), backgroundColor: greenColor),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cancel failed: $e'), backgroundColor: redColor));
                  }
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: redColor, foregroundColor: Colors.white),
              child: const Text('Yes, Cancel Outward'),
            ),
          ],
        );
      },
    );
  }

  void _showEditOutwardDialog(SubVendorMaterialOutward outward) {
    DateTime editDate = outward.outwardDate;
    SubVendor? editVendor = _vendors.firstWhere((v) => v.id == outward.vendorId, orElse: () => _vendors.first);
    String editSupplyType = outward.taxSupplyType;
    String editGstMode = outward.gstMode;
    bool editGstInvoiceIssued = outward.gstInvoiceIssued;
    final editRemarksCtrl = TextEditingController(text: outward.remarks ?? '');
    final editReasonCtrl = TextEditingController();
    final List<_OutwardRowState> editRows = outward.items.map((i) {
      final matchedMat = _materials.firstWhere(
        (m) => m.id == i.materialId || m.itemName.toLowerCase() == i.materialName.toLowerCase(),
        orElse: () => MaterialMasterItem(id: i.materialId ?? '', itemName: i.materialName, unit: i.unit, defaultRate: i.unitRate),
      );
      return _OutwardRowState(
        selectedMaterial: matchedMat,
        selectedUnit: _normalizeUnit(i.unit),
        quantityCtrl: TextEditingController(text: i.quantity.toString()),
        rateCtrl: TextEditingController(text: i.unitRate.toStringAsFixed(2)),
        gstPercentage: i.gstPercentage,
        gstMode: i.gstMode,
        taxSupplyType: i.taxSupplyType,
        taxCategory: i.taxCategory,
      );
    }).toList();

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final editQty = SubVendorFinancialEngine.sumPaise(editRows, (r) => r.quantity);
            final editSub = SubVendorFinancialEngine.sumPaise(editRows, (r) => r.baseAmount);
            final editGst = SubVendorFinancialEngine.sumPaise(editRows, (r) => r.gstAmount);
            final editGrand = SubVendorFinancialEngine.sumPaise(editRows, (r) => r.finalPrice);

            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.edit, color: amberColor),
                  const SizedBox(width: 8),
                  Text('Edit Outward: ${outward.outwardNumber}'),
                ],
              ),
              content: SizedBox(
                width: 980,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Note: Editing this entry updates the outward record and recalculates the Sub-Vendor ledger.',
                        style: TextStyle(fontSize: 12, color: amberColor, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<SubVendor>(
                              value: editVendor,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Sub Vendor', border: OutlineInputBorder()),
                              items: _vendors.map((v) => DropdownMenuItem(value: v, child: Text(v.name))).toList(),
                              onChanged: (val) => setDialogState(() => editVendor = val),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: () async {
                                final p = await showDatePicker(
                                  context: ctx,
                                  initialDate: editDate,
                                  firstDate: DateTime(2024),
                                  lastDate: DateTime(2030),
                                );
                                if (p != null) setDialogState(() => editDate = p);
                              },
                              child: InputDecorator(
                                decoration: const InputDecoration(labelText: 'Date', border: OutlineInputBorder()),
                                child: Text(_dateFormat.format(editDate)),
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
                              value: editSupplyType,
                              decoration: const InputDecoration(labelText: 'Tax Supply Type', border: OutlineInputBorder()),
                              items: const [
                                DropdownMenuItem(value: 'INTRA_STATE', child: Text('Intra-State (CGST+SGST)')),
                                DropdownMenuItem(value: 'INTER_STATE', child: Text('Inter-State (IGST)')),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setDialogState(() {
                                    editSupplyType = v;
                                    for (final r in editRows) {
                                      r.taxSupplyType = v;
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: editGstMode,
                              decoration: const InputDecoration(labelText: 'GST Mode', border: OutlineInputBorder()),
                              items: const [
                                DropdownMenuItem(value: 'EXCLUSIVE', child: Text('GST Exclusive')),
                                DropdownMenuItem(value: 'INCLUSIVE', child: Text('GST Inclusive')),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setDialogState(() {
                                    editGstMode = v;
                                    for (final r in editRows) {
                                      r.gstMode = v;
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: editRemarksCtrl,
                        decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: editReasonCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Reason for Edit * (Saved in Audit History)',
                          hintText: 'e.g. Corrected panel rate or GST percentage',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Material Rows:', style: TextStyle(fontWeight: FontWeight.bold)),
                          TextButton.icon(
                            onPressed: () {
                              setDialogState(() {
                                final mat = _materials.isNotEmpty ? _materials.first : null;
                                editRows.add(_OutwardRowState(
                                  selectedMaterial: mat,
                                  selectedUnit: _normalizeUnit(mat?.unit ?? 'NOS'),
                                  quantityCtrl: TextEditingController(text: '1'),
                                  rateCtrl: TextEditingController(text: mat != null && mat.defaultRate > 0 ? mat.defaultRate.toStringAsFixed(2) : '0'),
                                  gstPercentage: 0.0,
                                  gstMode: editGstMode,
                                  taxSupplyType: editSupplyType,
                                ));
                              });
                            },
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Add Material'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...editRows.asMap().entries.map((entry) {
                        return _buildMaterialRowCard(
                          idx: entry.key,
                          row: entry.value,
                          onChanged: () => setDialogState(() {}),
                          onRemove: () {
                            if (editRows.length <= 1) return;
                            setDialogState(() {
                              final removed = editRows.removeAt(entry.key);
                              removed.dispose();
                            });
                          },
                        );
                      }),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE2E8F0))),
                        child: Wrap(
                          spacing: 20,
                          runSpacing: 8,
                          children: [
                            Text('Total Qty: ${editQty.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            Text('Subtotal: ${_currencyFormat.format(editSub)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                            Text('Total GST: ${_currencyFormat.format(editGst)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: Color(0xFF0284C7))),
                            Text('Grand Total: ${_currencyFormat.format(editGrand)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: greenColor)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                ElevatedButton(
                  onPressed: () async {
                    if (editVendor == null) return;
                    final List<SubVendorMaterialOutwardItem> updatedItems = [];
                    for (final r in editRows) {
                      if (r.selectedMaterial == null) continue;
                      if (r.quantity <= 0) continue;
                      updatedItems.add(SubVendorMaterialOutwardItem(
                        id: '',
                        outwardId: outward.id,
                        materialId: r.selectedMaterial!.id,
                        materialName: r.selectedMaterial!.itemName,
                        unit: r.selectedUnit,
                        quantity: r.quantity,
                        unitRate: r.rate,
                        gstMode: r.gstMode,
                        taxSupplyType: r.taxSupplyType,
                        taxCategory: r.taxCategory,
                        baseAmount: r.baseAmount,
                        gstPercentage: r.gstPercentage,
                        gstAmount: r.gstAmount,
                        totalPrice: r.finalPrice,
                      ));
                    }

                    if (updatedItems.isEmpty) return;
                    if (editReasonCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Edit reason is required to preserve audit history.'), backgroundColor: redColor),
                      );
                      return;
                    }

                    Navigator.pop(ctx);
                    try {
                      await SubVendorMaterialOutwardService.updateOutward(
                        outwardId: outward.id,
                        vendorId: editVendor!.id,
                        vendorName: editVendor!.name,
                        outwardDate: editDate,
                        remarks: editRemarksCtrl.text.trim().isNotEmpty ? editRemarksCtrl.text.trim() : null,
                        items: updatedItems,
                        assignmentId: outward.assignmentId,
                        customerId: outward.customerId,
                        customerName: outward.customerName,
                        consumerNo: outward.consumerNo,
                        taxSupplyType: editSupplyType,
                        gstMode: editGstMode,
                        gstInvoiceIssued: editGstInvoiceIssued,
                        editReason: editReasonCtrl.text.trim(),
                      );
                      await _loadInitialData();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Outward ${outward.outwardNumber} updated successfully!'), backgroundColor: greenColor),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e'), backgroundColor: redColor));
                      }
                    }
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: navyColor, foregroundColor: Colors.white),
                  child: const Text('Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _dialogInfoRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 140, child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF64748B)))),
          Expanded(child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color ?? const Color(0xFF1E293B)))),
        ],
      ),
    );
  }

  Future<void> _showManageGstSlabsDialog() async {
    final rateCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    String category = 'TAXABLE';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Configurable GST Rates & Slabs'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ..._gstSlabs.map((s) => ListTile(
                        dense: true,
                        title: Text(s.label, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${s.taxCategory} • ${s.rate.toStringAsFixed(2)}%'),
                        trailing: Switch(
                          value: s.isActive,
                          onChanged: (v) async {
                            try {
                              await SubVendorPortalService.toggleGstSlab(s.id, v);
                              final fresh = await SubVendorPortalService.fetchGstSlabs(activeOnly: false);
                              if (mounted) {
                                setState(() => _gstSlabs = fresh.where((e) => e.isActive).toList());
                                setDlgState(() {});
                              }
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Slab update error: $e')));
                              }
                            }
                          },
                        ),
                      )),
                  const Divider(),
                  const Text('Add / Update Custom GST Rate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: rateCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Rate %', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: labelCtrl,
                          decoration: const InputDecoration(labelText: 'Display Label', hintText: 'e.g. 12% GST', border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: category,
                    decoration: const InputDecoration(labelText: 'Tax Category', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'TAXABLE', child: Text('TAXABLE')),
                      DropdownMenuItem(value: 'EXEMPT', child: Text('EXEMPT')),
                      DropdownMenuItem(value: 'NIL_RATED', child: Text('NIL_RATED')),
                    ],
                    onChanged: (v) => setDlgState(() => category = v ?? 'TAXABLE'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ElevatedButton(
              onPressed: () async {
                final rate = double.tryParse(rateCtrl.text.trim()) ?? 0.0;
                final lbl = labelCtrl.text.trim().isNotEmpty ? labelCtrl.text.trim() : '${rate.toStringAsFixed(0)}% GST';
                try {
                  await SubVendorPortalService.saveGstSlab(rate: rate, label: lbl, taxCategory: category);
                  final fresh = await SubVendorPortalService.fetchGstSlabs();
                  if (mounted) {
                    setState(() => _gstSlabs = fresh);
                    Navigator.pop(ctx);
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to save slab: $e'), backgroundColor: redColor));
                  }
                }
              },
              child: const Text('Save Slab'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper state class for each dynamic row in Material Outward Entry.
class _OutwardRowState {
  MaterialMasterItem? selectedMaterial;
  String selectedUnit;
  final TextEditingController quantityCtrl;
  final TextEditingController rateCtrl;
  double gstPercentage;
  String gstMode;
  String taxSupplyType;
  String taxCategory;

  _OutwardRowState({
    required this.selectedMaterial,
    this.selectedUnit = 'NOS',
    required this.quantityCtrl,
    required this.rateCtrl,
    this.gstPercentage = 0.0,
    this.gstMode = 'EXCLUSIVE',
    this.taxSupplyType = 'INTRA_STATE',
    this.taxCategory = 'TAXABLE',
  });

  double get quantity => double.tryParse(quantityCtrl.text.trim()) ?? 0.0;
  double get rate => double.tryParse(rateCtrl.text.trim()) ?? 0.0;
  MaterialOutwardRowCalculation get calc => SubVendorFinancialEngine.calculateOutwardRow(
        quantity: quantity,
        ratePerUnit: rate,
        gstPercentage: gstPercentage,
        gstMode: gstMode,
        taxSupplyType: taxSupplyType,
        taxCategory: taxCategory,
      );
  double get baseAmount => calc.baseAmount;
  double get cgstAmount => calc.cgstAmount;
  double get sgstAmount => calc.sgstAmount;
  double get igstAmount => calc.igstAmount;
  double get gstAmount => calc.gstAmount;
  double get finalPrice => calc.finalAmount;

  void dispose() {
    quantityCtrl.dispose();
    rateCtrl.dispose();
  }
}
