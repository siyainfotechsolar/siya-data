import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import 'pm_customer_detail_mobile_screen.dart';
import 'pm_customer_form_mobile_screen.dart';
import 'pm_inverter_upload_screen.dart';

class PmSuryaGharMobileScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final bool isSubVendor;
  final String? subVendorId;
  final String? subVendorName;
  final bool isSalesPerson;
  final String? salesPersonId;
  final String? salesPersonName;
  final List<PmSuryaGharRegistration>? preloadedRegistrations;
  final List<PmBranch>? preloadedBranches;
  final List<PmVillage>? preloadedVillages;
  final PmPortalSettings? preloadedPortalSettings;
  final bool openAddLead;

  const PmSuryaGharMobileScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.isSubVendor = false,
    this.subVendorId,
    this.subVendorName,
    this.isSalesPerson = false,
    this.salesPersonId,
    this.salesPersonName,
    this.preloadedRegistrations,
    this.preloadedBranches,
    this.preloadedVillages,
    this.preloadedPortalSettings,
    this.openAddLead = false,
  });

  @override
  State<PmSuryaGharMobileScreen> createState() => _PmSuryaGharMobileScreenState();
}

class _PmSuryaGharMobileScreenState extends State<PmSuryaGharMobileScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final DateFormat _df = DateFormat('dd/MM/yyyy');

  bool _isLoading = true;
  String? _error;

  PmPortalSettings _portalSettings = const PmPortalSettings();
  List<PmBranch> _branches = [];
  List<PmVillage> _villages = [];
  List<PmStaffOption> _staffList = [];
  List<PmSuryaGharRegistration> _registrations = [];

  PmSearchFilters _filters = const PmSearchFilters();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _villageSearchCtrl = TextEditingController();
  String? _villageStaffId;
  DateTime? _villageDateFrom;
  DateTime? _villageDateTo;
  PmReportType _selectedReport = PmReportType.allCustomers;

  RealtimeChannel? _rtChannel;
  bool _didAutoOpenAddLead = false;

  bool get _isAdmin {
    final r = widget.userRole.toLowerCase();
    return r == 'admin' || r == 'super_admin' || r == 'owner';
  }

  bool get _isSubVendor {
    final r = widget.userRole.toLowerCase();
    return widget.isSubVendor || r == 'sub_vendor' || r == 'vendor';
  }

  bool get _isSalesPerson {
    final r = widget.userRole.toLowerCase();
    return widget.isSalesPerson || r == 'sales' || r == 'sales_person';
  }

  String? get _effectiveSalesPersonId =>
      widget.salesPersonId ??
      widget.userProfile?['id']?.toString() ??
      SupabaseService.currentUser?.id;

  String? get _effectiveSalesPersonName =>
      widget.salesPersonName ?? widget.userProfile?['full_name']?.toString();

  bool get _canEdit {
    if (_isAdmin) return true;
    if (_isSubVendor) return false;
    final perms = widget.userProfile?['permissions'];
    if (perms is Map) {
      final list = perms['pm_surya_ghar'];
      if (list is List) {
        return list.contains('edit') || list.contains('create') || list.contains('update');
      }
      return false;
    }
    return widget.userRole.toLowerCase() != 'viewer';
  }

  bool get _canManageOfficialStatus => _canEdit && !_isSubVendor && !_isSalesPerson;

  bool get _canAddLead => _canEdit || _isSubVendor || _isSalesPerson;

  List<PmSuryaGharRegistration> get _scopedRegistrations {
    if (_isSubVendor && widget.subVendorId != null && widget.subVendorId!.isNotEmpty) {
      return _registrations.where((r) => r.subVendorId == widget.subVendorId).toList();
    }
    if (_isSalesPerson) {
      final spId = _effectiveSalesPersonId;
      if (spId != null && spId.isNotEmpty) {
        return _registrations
            .where((r) =>
                r.salesPersonId == spId ||
                r.createdBy == spId ||
                r.assignedStaffId == spId)
            .toList();
      }
    }
    return _registrations;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    if (widget.preloadedRegistrations != null) {
      _registrations = List<PmSuryaGharRegistration>.of(widget.preloadedRegistrations!);
      _branches = List<PmBranch>.of(widget.preloadedBranches ?? const []);
      _villages = List<PmVillage>.of(widget.preloadedVillages ?? const []);
      _portalSettings = widget.preloadedPortalSettings ?? const PmPortalSettings();
      _isLoading = false;
      _maybeAutoOpenAddLead();
    } else {
      _loadAll();
      try {
        _rtChannel = MobilePmSuryaGharService.repo.subscribeToPmUpdates(() {
          if (mounted) _loadAll(silent: true);
        });
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _rtChannel?.unsubscribe();
    _tabController.dispose();
    _searchCtrl.dispose();
    _villageSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final repo = MobilePmSuryaGharService.repo;
      final res = await Future.wait([
        repo.fetchPortalSettings(),
        repo.fetchBranches(activeOnly: !_isAdmin),
        repo.fetchVillages(activeOnly: !_isAdmin),
        repo.fetchStaffOptions(),
        repo.fetchRegistrations(),
      ]);
      if (mounted) {
        setState(() {
          _portalSettings = res[0] as PmPortalSettings;
          _branches = res[1] as List<PmBranch>;
          _villages = res[2] as List<PmVillage>;
          _staffList = res[3] as List<PmStaffOption>;
          _registrations = res[4] as List<PmSuryaGharRegistration>;
          _isLoading = false;
        });
        _maybeAutoOpenAddLead();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  void _maybeAutoOpenAddLead() {
    if (!widget.openAddLead || _didAutoOpenAddLead || !_canAddLead) return;
    _didAutoOpenAddLead = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openAddLeadForm();
    });
  }

  Future<void> _openAddLeadForm() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PmCustomerFormMobileScreen(
          branches: _branches,
          villages: _villages,
          staffList: _staffList,
          isSubVendor: _isSubVendor,
          subVendorId: widget.subVendorId,
          subVendorName: widget.subVendorName,
          isSalesPerson: _isSalesPerson,
          salesPersonId: _effectiveSalesPersonId,
          salesPersonName: _effectiveSalesPersonName,
        ),
      ),
    );
    if (created == true) _loadAll();
  }

  Future<void> _changePortalStatus(String newStatus) async {
    if (!_isAdmin) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Set Portal: $newStatus?'),
        content: Text(
          newStatus == PmPortalAvailability.portalOpen
              ? 'Eligible customers with complete & verified documents will appear in Ready for Registration and notifications will be sent.'
              : 'Eligible customers will remain in Waiting for Portal with all data and documents preserved.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (confirm == true) {
      await MobilePmSuryaGharService.repo.adminSetPortalStatus(newStatus: newStatus);
      await _loadAll();
    }
  }

  void _jumpToCustomers(PmSearchFilters f) {
    setState(() {
      _filters = f;
      _searchCtrl.text = f.searchQuery;
      _tabController.animateTo(2);
    });
  }

  void _openFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Filter Customers', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _filters = const PmSearchFilters();
                          _searchCtrl.clear();
                        });
                        Navigator.pop(ctx);
                      },
                      child: const Text('Reset All'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _filters.branchId,
                  decoration: const InputDecoration(labelText: 'Branch', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Branches')),
                    ..._branches.map((b) => DropdownMenuItem<String>(value: b.id, child: Text(b.name))),
                  ],
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _filters = v == null ? _filters.copyWith(clearBranch: true, clearVillage: true) : _filters.copyWith(branchId: v, clearVillage: true));
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _filters.villageId,
                  decoration: const InputDecoration(labelText: 'Village', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Villages')),
                    ..._villages
                        .where((v) => _filters.branchId == null || v.branchId == _filters.branchId)
                        .map((v) => DropdownMenuItem<String>(value: v.id, child: Text(v.name))),
                  ],
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _filters = v == null ? _filters.copyWith(clearVillage: true) : _filters.copyWith(villageId: v));
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _filters.paymentType,
                  decoration: const InputDecoration(labelText: 'Payment Type', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All')),
                    ...PmPaymentType.allTypes.map((p) => DropdownMenuItem<String>(value: p, child: Text(p))),
                  ],
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _filters = v == null ? _filters.copyWith(clearPaymentType: true) : _filters.copyWith(paymentType: v));
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _filters.registrationStatus,
                  decoration: const InputDecoration(labelText: 'Registration Status', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All')),
                    ...PmRegistrationStatus.allStatuses.map((s) => DropdownMenuItem<String>(value: s, child: Text(s))),
                  ],
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _filters = v == null ? _filters.copyWith(clearRegStatus: true) : _filters.copyWith(registrationStatus: v));
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _filters.assignedStaffId,
                  decoration: const InputDecoration(labelText: 'Assigned Staff', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Staff')),
                    ..._staffList.map((s) => DropdownMenuItem<String>(value: s.id, child: Text(s.fullName))),
                  ],
                  onChanged: (v) {
                    setS(() {});
                    setState(() => _filters = v == null ? _filters.copyWith(clearStaff: true) : _filters.copyWith(assignedStaffId: v));
                  },
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Apply Filters'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PM Surya Ghar Manager', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        actions: [
          if (!_isSalesPerson)
            IconButton(
              tooltip: 'Inverter Data Upload',
              icon: const Icon(Icons.bolt_rounded),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PmInverterUploadScreen(
                      userRole: widget.userRole,
                      userProfile: widget.userProfile,
                    ),
                  ),
                );
              },
            ),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadAll),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
            tabs: [
            const Tab(text: 'Dashboard'),
            const Tab(text: 'Villages'),
            Tab(text: 'Customers (${_scopedRegistrations.length})'),
            const Tab(text: 'Reports'),
          ],
        ),
      ),
      floatingActionButton: _canAddLead
          ? FloatingActionButton.extended(
              onPressed: _openAddLeadForm,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(_isSalesPerson ? 'Add New Lead' : (_isSubVendor ? 'Add Lead' : 'Add Customer')),
            )
          : null,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center),
                        const SizedBox(height: 10),
                        FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildDashboardTab(),
                    _buildVillagesTab(),
                    _buildCustomersTab(),
                    _buildReportsTab(),
                  ],
                ),
    );
  }

  Widget _buildDashboardTab() {
    final summary = PmSuryaGharEngine.computeDashboardSummary(_scopedRegistrations);
    final pColor = PmPortalAvailability.statusColor(_portalSettings.portalStatus);

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          Card(
            color: pColor.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.public, color: pColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Portal: ${_portalSettings.portalStatus}',
                          style: TextStyle(fontWeight: FontWeight.bold, color: pColor, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _portalSettings.isPortalOpen
                        ? 'Portal confirmed OPEN by Admin — Ready customers can be registered.'
                        : 'Portal closed/paused — Eligible customers stay in Waiting for Portal.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (_isAdmin) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      children: PmPortalAvailability.allStatuses
                          .map((s) => ChoiceChip(
                                label: Text(s, style: const TextStyle(fontSize: 11)),
                                selected: _portalSettings.portalStatus == s,
                                onSelected: (_) {
                                  if (_portalSettings.portalStatus != s) _changePortalStatus(s);
                                },
                              ))
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            (_isSubVendor || _isSalesPerson) ? 'MY PM SURYA GHAR LEADS' : 'REGISTRATION SUMMARY',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8),
          ),
          const SizedBox(height: 8),
          if (_isSubVendor || _isSalesPerson)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.75,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              children: [
                _statTile('Total Leads', summary.totalCustomers, const Color(0xFF0F2D69),
                    () => _jumpToCustomers(const PmSearchFilters())),
                _statTile('Documents Pending', summary.documentsPending, const Color(0xFFD97706),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.documentsPending))),
                _statTile('Registration Pending', summary.registrationPending, const Color(0xFF7C3AED),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.waitingForPortal))),
                _statTile('Registration In Progress', summary.registrationInProgress, const Color(0xFFEA580C),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registrationInProgress))),
                _statTile('Registered', summary.registeredSuccessfully, const Color(0xFF059669),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registeredSuccessfully))),
                _statTile('Registration Failed', summary.registrationFailed, const Color(0xFFB91C1C),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registrationFailed))),
                _statTile('Correction Required', summary.correctionRequired, const Color(0xFFE11D48),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.correctionRequired))),
                _statTile('On Hold', summary.onHold, const Color(0xFFB45309),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.onHold))),
              ],
            )
          else
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.75,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              children: [
                _statTile('Total Customers', summary.totalCustomers, const Color(0xFF0F2D69),
                    () => _jumpToCustomers(const PmSearchFilters())),
                _statTile('Docs Pending', summary.documentsPending, const Color(0xFFD97706),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.documentsPending))),
                _statTile('Docs Complete', summary.documentsComplete, const Color(0xFF0D9488),
                    () => _jumpToCustomers(const PmSearchFilters(documentStatus: 'Complete'))),
                _statTile('Waiting for Portal', summary.waitingForPortal, const Color(0xFF7C3AED),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.waitingForPortal))),
                _statTile('Ready for Reg', summary.readyForRegistration, const Color(0xFF2563EB),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.readyForRegistration))),
                _statTile('In Progress', summary.registrationInProgress, const Color(0xFFEA580C),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registrationInProgress))),
                _statTile('Registered', summary.registeredSuccessfully, const Color(0xFF059669),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registeredSuccessfully))),
                _statTile('Reg Failed', summary.registrationFailed, const Color(0xFFB91C1C),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registrationFailed))),
                _statTile('Correction Req.', summary.correctionRequired, const Color(0xFFE11D48),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.correctionRequired))),
                _statTile('On Hold', summary.onHold, const Color(0xFFB45309),
                    () => _jumpToCustomers(const PmSearchFilters(registrationStatus: PmRegistrationStatus.onHold))),
              ],
            ),
          const SizedBox(height: 16),
          const Text('PAYMENT & LOAN SUMMARY', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.75,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            children: [
              _statTile('Cash Customers', summary.totalCashCustomers, const Color(0xFF059669),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.cash))),
              _statTile('Loan Customers', summary.totalLoanCustomers, const Color(0xFF2563EB),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.loan))),
              _statTile('Not Decided', summary.paymentNotDecided, const Color(0xFF64748B),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.notDecided))),
              _statTile('Cash Pending', summary.cashPaymentPending, const Color(0xFFD97706),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.cash))),
              _statTile('Loan App Pend.', summary.loanApplicationPending, const Color(0xFFEA580C),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.loan))),
              _statTile('Loan Sanction Pend.', summary.loanSanctionPending, const Color(0xFF7C3AED),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.loan))),
              _statTile('Loan Disb. Pend.', summary.loanDisbursementPending, const Color(0xFFE11D48),
                  () => _jumpToCustomers(const PmSearchFilters(paymentType: PmPaymentType.loan))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statTile(String label, int val, Color color, VoidCallback onTap) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.28)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$val', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
              const SizedBox(height: 2),
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVillagesTab() {
    final rows = PmSuryaGharEngine.computeVillageSummary(
      _scopedRegistrations,
      villageQuery: _villageSearchCtrl.text,
      staffId: _villageStaffId,
      dateFrom: _villageDateFrom,
      dateTo: _villageDateTo,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              TextField(
                controller: _villageSearchCtrl,
                decoration: const InputDecoration(
                  labelText: 'Search Village',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final range = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (range != null) {
                          setState(() {
                            _villageDateFrom = range.start;
                            _villageDateTo = range.end;
                          });
                        }
                      },
                      icon: const Icon(Icons.date_range, size: 16),
                      label: Text(_villageDateFrom != null ? '${_df.format(_villageDateFrom!)}+' : 'Date'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final bytes = await PmSuryaGharExportService.buildVillageSummaryPdf(rows: rows);
                      await MobilePmSuryaGharService.exportAndShareBytes(
                        bytes: bytes,
                        fileName: 'PM_Surya_Ghar_Village_Summary.pdf',
                      );
                    },
                    icon: const Icon(Icons.picture_as_pdf, size: 16),
                    label: const Text('PDF'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final bytes = PmSuryaGharExportService.buildVillageSummaryExcel(rows: rows);
                      await MobilePmSuryaGharService.exportAndShareBytes(
                        bytes: bytes,
                        fileName: 'PM_Surya_Ghar_Village_Summary.xlsx',
                      );
                    },
                    icon: const Icon(Icons.table_view, size: 16),
                    label: const Text('Excel'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No village summary records found.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final v = rows[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        onTap: () => _jumpToCustomers(
                          PmSearchFilters(
                            villageId: v.villageId,
                            villageName: v.villageName,
                            assignedStaffId: _villageStaffId,
                            docReceivedDateFrom: _villageDateFrom,
                            docReceivedDateTo: _villageDateTo,
                          ),
                        ),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${v.villageName} (${v.totalCustomers})',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                  ),
                                  Text(
                                    '${v.registrationProgressPercent.toStringAsFixed(0)}% Registered',
                                    style: const TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(value: v.registrationProgressPercent / 100.0),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                children: [
                                  Text('Reg Pending: ${v.registrationPending}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFD97706))),
                                  Text('Reg Completed: ${v.registeredSuccessfully}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF059669))),
                                  if (v.registrationFailed > 0)
                                    Text('Failed: ${v.registrationFailed}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFB91C1C))),
                                  Text('Cash: ${v.cashCustomers}', style: const TextStyle(fontSize: 12)),
                                  Text('Loan: ${v.loanCustomers}', style: const TextStyle(fontSize: 12)),
                                  Text('Docs Pend: ${v.documentsPending}', style: const TextStyle(fontSize: 12)),
                                  Text('Correction: ${v.correctionRequired}', style: const TextStyle(fontSize: 12)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCustomersTab() {
    final filtered = PmSuryaGharEngine.applyFilters(_scopedRegistrations, _filters);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Search Name / Consumer No / Mobile',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _filters = _filters.copyWith(searchQuery: v)),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _openFilterSheet,
                icon: Badge(
                  isLabelVisible: _filters.hasActiveFilters,
                  child: const Icon(Icons.filter_list_rounded),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No matching customers.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final r = filtered[i];
                    final c = PmRegistrationStatus.color(r.registrationStatus);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PmCustomerDetailMobileScreen(
                                registration: r,
                                portalSettings: _portalSettings,
                                branches: _branches,
                                villages: _villages,
                                staffList: _staffList,
                                canEdit: _canAddLead,
                                canManageOfficialStatus: _canManageOfficialStatus,
                                isSubVendor: _isSubVendor,
                                isSalesPerson: _isSalesPerson,
                              ),
                            ),
                          );
                          _loadAll(silent: true);
                        },
                        title: Row(
                          children: [
                            Expanded(
                              child: Text('${r.customerName} (${r.consumerNo})', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            if (!_isSubVendor && (r.isSubVendorLead || r.isSalesPersonLead))
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (r.isSubVendorLead ? const Color(0xFF7C3AED) : const Color(0xFF0284C7))
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  r.isSubVendorLead ? 'Sub Vendor' : 'Sales Person',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: r.isSubVendorLead ? const Color(0xFF7C3AED) : const Color(0xFF0284C7),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          '${r.villageName} • ${r.systemCapacity} • ${r.paymentType} • Docs: ${r.documentCompletionStatus}'
                          '${(r.remarks != null && r.remarks!.isNotEmpty) ? '\nRemarks: ${r.remarks}' : ''}',
                        ),
                        trailing: Chip(
                          label: Text(r.registrationStatus, style: TextStyle(color: c, fontSize: 10, fontWeight: FontWeight.bold)),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildReportsTab() {
    final rows = PmSuryaGharEngine.filterForReport(_selectedReport, _scopedRegistrations, _filters);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
      children: [
        DropdownButtonFormField<PmReportType>(
          initialValue: _selectedReport,
          decoration: const InputDecoration(labelText: 'Select Report (13 Standard Reports)'),
          items: PmReportType.values.map((r) => DropdownMenuItem(value: r, child: Text(r.title))).toList(),
          onChanged: (v) {
            if (v != null) setState(() => _selectedReport = v);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  final bytes = await PmSuryaGharExportService.buildReportPdf(
                    reportType: _selectedReport,
                    records: _scopedRegistrations,
                    filters: _filters,
                  );
                  await MobilePmSuryaGharService.exportAndShareBytes(
                    bytes: bytes,
                    fileName: 'PM_Surya_Ghar_${_selectedReport.name}.pdf',
                  );
                },
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Export PDF'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final bytes = PmSuryaGharExportService.buildReportExcel(
                    reportType: _selectedReport,
                    records: _scopedRegistrations,
                    filters: _filters,
                  );
                  await MobilePmSuryaGharService.exportAndShareBytes(
                    bytes: bytes,
                    fileName: 'PM_Surya_Ghar_${_selectedReport.name}.xlsx',
                  );
                },
                icon: const Icon(Icons.table_view),
                label: const Text('Export Excel'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Matching Records: ${rows.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...rows.take(50).map((r) => Card(
              child: ListTile(
                dense: true,
                title: Text('${r.customerName} (${r.consumerNo})'),
                subtitle: Text('${r.villageName} • ${r.registrationStatus} • ${r.paymentType}'),
              ),
            )),
      ],
    );
  }
}
