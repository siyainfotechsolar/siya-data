import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_profile.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import '../widgets/add_edit_user_dialog.dart';
import '../widgets/pm_customer_detail_dialog.dart';
import '../widgets/pm_customer_form_dialog.dart';
import 'pm_inverter_screen.dart';

class PmSuryaGharScreen extends StatefulWidget {
  final String userRole;
  final Map<String, dynamic>? userProfile;
  final List<PmSuryaGharRegistration>? initialRegistrationsForTesting;

  const PmSuryaGharScreen({
    super.key,
    required this.userRole,
    this.userProfile,
    this.initialRegistrationsForTesting,
  });

  @override
  State<PmSuryaGharScreen> createState() => _PmSuryaGharScreenState();
}

class _PmSuryaGharScreenState extends State<PmSuryaGharScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final DateFormat _df = DateFormat('dd/MM/yyyy');
  final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');

  bool _isLoading = true;
  String? _error;

  PmPortalSettings _portalSettings = const PmPortalSettings();
  List<PmBranch> _branches = [];
  List<PmVillage> _villages = [];
  List<PmStaffOption> _staffList = [];
  List<PmSuryaGharRegistration> _registrations = [];
  List<PmDuplicateCase> _duplicateCases = [];
  List<Map<String, dynamic>> _portalHistory = [];

  PmSearchFilters _filters = const PmSearchFilters();
  final TextEditingController _searchCtrl = TextEditingController();

  // Village Dashboard Filters
  final TextEditingController _villageSearchCtrl = TextEditingController();
  String? _villageStaffId;
  String? _villageBranchId;
  DateTime? _villageDateFrom;
  DateTime? _villageDateTo;

  // Report State
  PmReportType _selectedReport = PmReportType.allCustomers;

  // Sales Person Simple View Filters
  String? _salesStatusFilter;
  String _salesQuery = '';

  RealtimeChannel? _rtChannel;

  bool get _isAdmin {
    final r = widget.userRole.toLowerCase();
    return r == 'admin' || r == 'super_admin' || r == 'owner';
  }

  bool get _isSalesPerson {
    final r = widget.userRole.toLowerCase();
    return r == 'sales' || r == 'sales_person';
  }

  String? get _currentUserId =>
      widget.userProfile?['id']?.toString() ?? SupabaseService.currentUser?.id;

  bool get _canEdit {
    if (_isAdmin) return true;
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

  bool get _canManageOfficialStatus => _canEdit && !_isSalesPerson;

  List<PmSuryaGharRegistration> get _scopedRegistrations {
    if (_isSalesPerson) {
      final uid = _currentUserId;
      if (uid != null && uid.isNotEmpty) {
        return _registrations.where((r) =>
            r.salesPersonId == uid ||
            r.createdBy == uid ||
            r.assignedStaffId == uid).toList();
      }
    }
    return _registrations;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _isAdmin ? 5 : 4, vsync: this);
    if (widget.initialRegistrationsForTesting != null) {
      _registrations = List<PmSuryaGharRegistration>.of(widget.initialRegistrationsForTesting!);
      _isLoading = false;
      return;
    }
    _loadAll();
    _initRealtime();
  }

  void _initRealtime() {
    try {
      _rtChannel = PmSuryaGharService.repo.subscribeToPmUpdates(() {
        if (mounted) _loadAll(silent: true);
      });
    } catch (_) {}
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
      final repo = PmSuryaGharService.repo;
      final results = await Future.wait([
        repo.fetchPortalSettings(),
        repo.fetchBranches(activeOnly: !_isAdmin),
        repo.fetchVillages(activeOnly: !_isAdmin),
        repo.fetchStaffOptions(),
        repo.fetchRegistrations(),
        repo.fetchDuplicateCases(),
        repo.fetchPortalHistory(),
      ]);
      if (mounted) {
        setState(() {
          _portalSettings = results[0] as PmPortalSettings;
          _branches = results[1] as List<PmBranch>;
          _villages = results[2] as List<PmVillage>;
          _staffList = results[3] as List<PmStaffOption>;
          _registrations = results[4] as List<PmSuryaGharRegistration>;
          _duplicateCases = results[5] as List<PmDuplicateCase>;
          _portalHistory = results[6] as List<Map<String, dynamic>>;
          _isLoading = false;
        });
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

  Future<void> _changePortalStatus(String newStatus) async {
    if (!_isAdmin) return;
    final remCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Confirm Portal Availability: $newStatus'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                newStatus == PmPortalAvailability.portalOpen
                    ? 'Marking Portal Open will automatically move all customers with complete & verified documents into "Ready for Registration" and notify Admin and assigned Staff.'
                    : 'Marking $newStatus will keep eligible customers in "Waiting for Portal" and preserve all customer data and documents.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: remCtrl,
                decoration: const InputDecoration(labelText: 'Admin Remarks (Optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm Update')),
        ],
      ),
    );
    if (confirm == true) {
      try {
        final res = await PmSuryaGharService.repo.adminSetPortalStatus(
          newStatus: newStatus,
          remarks: remCtrl.text.trim(),
        );
        await _loadAll();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Portal set to $newStatus (${res['affected_count'] ?? 0} customer(s) updated).',
              ),
              backgroundColor: Colors.green,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
    remCtrl.dispose();
  }

  void _openCustomersWithFilter(PmSearchFilters newFilters) {
    setState(() {
      _filters = newFilters;
      _searchCtrl.text = newFilters.searchQuery;
      _tabController.animateTo(2);
    });
  }

  Future<void> _exportReportExcel(PmReportType type) async {
    final bytes = PmSuryaGharExportService.buildReportExcel(
      reportType: type,
      records: _scopedRegistrations,
      filters: _filters,
    );
    final name = 'PM_Surya_Ghar_${type.name}_${DateTime.now().millisecondsSinceEpoch}.xlsx';
    await PmSuryaGharService.exportBytes(bytes: bytes, fileName: name, dialogTitle: 'Save Excel Report');
  }

  Future<void> _exportReportPdf(PmReportType type) async {
    final bytes = await PmSuryaGharExportService.buildReportPdf(
      reportType: type,
      records: _scopedRegistrations,
      filters: _filters,
    );
    final name = 'PM_Surya_Ghar_${type.name}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await PmSuryaGharService.exportBytes(bytes: bytes, fileName: name, dialogTitle: 'Save PDF Report');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_isSalesPerson) {
      return _buildSimpleSalesPersonView(cs);
    }
    final pendingDupCount = _duplicateCases.where((d) => d.status == 'Pending Review').length;

    return Column(
      children: [
        // Top Header + Tab Bar
        Container(
          color: cs.surface,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF57C00).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.wb_sunny_rounded, color: Color(0xFFF57C00)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'PM Surya Ghar Registration Manager',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Pre-Portal Collection • Bulk Docs • Village Dashboard • Portal Availability • Cash & Loan Tracking',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (!_isSalesPerson) ...[
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: const Text('SIYA ONE — Inverter Data Upload')),
                              body: PmInverterScreen(
                                userRole: widget.userRole,
                                userProfile: widget.userProfile,
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: const Text('Inverter Data'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (_isAdmin) ...[
                    OutlinedButton.icon(
                      onPressed: () {
                        showDialog(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => AddEditUserDialog(
                            initialRole: UserRole.sales,
                            initialDepartment: 'Sales & Marketing',
                            onSaved: _loadAll,
                          ),
                        );
                      },
                      icon: const Icon(Icons.badge_outlined, size: 18),
                      label: const Text('Add Sales Login'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (_canEdit)
                    FilledButton.icon(
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) => PmCustomerFormDialog(
                            branches: _branches,
                            villages: _villages,
                            staffList: _staffList,
                            isSalesPerson: _isSalesPerson,
                            salesPersonId: _isSalesPerson ? _currentUserId : null,
                            salesPersonName: _isSalesPerson ? (widget.userProfile?['full_name'] as String?) : null,
                            onSaved: _loadAll,
                            onVillageAdded: (v) {
                              if (mounted && !_villages.any((e) => e.id == v.id)) {
                                setState(() {
                                  _villages = [..._villages, v]
                                    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
                                });
                              }
                            },
                          ),
                        );
                      },
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      label: Text(_isSalesPerson ? 'Add Lead' : 'New Customer'),
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _loadAll,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TabBar(
                controller: _tabController,
                isScrollable: true,
                tabs: [
                  const Tab(icon: Icon(Icons.dashboard_outlined, size: 18), text: 'Dashboard'),
                  const Tab(icon: Icon(Icons.location_city_outlined, size: 18), text: 'Village-wise'),
                  Tab(
                    icon: const Icon(Icons.people_outline, size: 18),
                    text: 'Customers (${_scopedRegistrations.length})',
                  ),
                  const Tab(icon: Icon(Icons.assessment_outlined, size: 18), text: 'Reports (13)'),
                  if (_isAdmin)
                    Tab(
                      icon: Badge(
                        isLabelVisible: pendingDupCount > 0,
                        label: Text('$pendingDupCount'),
                        child: const Icon(Icons.admin_panel_settings_outlined, size: 18),
                      ),
                      text: 'Masters & Portal',
                    ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, style: const TextStyle(color: Colors.red)),
                          const SizedBox(height: 10),
                          FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                        ],
                      ),
                    )
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildDashboardTab(),
                        _buildVillageDashboardTab(),
                        _buildCustomersTab(),
                        _buildReportsTab(),
                        if (_isAdmin) _buildMastersAndPortalTab(),
                      ],
                    ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: MAIN DASHBOARD
  // ---------------------------------------------------------------------------
  Widget _buildDashboardTab() {
    final summary = PmSuryaGharEngine.computeDashboardSummary(_scopedRegistrations);
    final portalColor = PmPortalAvailability.statusColor(_portalSettings.portalStatus);

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Portal Availability Banner
            Card(
              color: portalColor.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: portalColor.withValues(alpha: 0.4)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.public, color: portalColor, size: 28),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PM Surya Ghar Portal Availability: ${_portalSettings.portalStatus}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: portalColor,
                              ),
                            ),
                            Text(
                              _portalSettings.isPortalOpen
                                  ? 'Portal manually confirmed OPEN by Admin — Ready customers can be registered.'
                                  : 'Manual confirmation required by Admin. No automatic government portal integration claimed.',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (_isAdmin)
                      Wrap(
                        spacing: 8,
                        children: PmPortalAvailability.allStatuses.map((status) {
                          final active = _portalSettings.portalStatus == status;
                          return ChoiceChip(
                            label: Text(status),
                            selected: active,
                            onSelected: (_) {
                              if (!active) _changePortalStatus(status);
                            },
                          );
                        }).toList(),
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),
            const Text('REGISTRATION WORKFLOW SUMMARY', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.8)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _metricCard('Total Customers', summary.totalCustomers, Icons.people_alt_rounded, const Color(0xFF0F2D69),
                    () => _openCustomersWithFilter(const PmSearchFilters())),
                _metricCard('Documents Pending', summary.documentsPending, Icons.pending_actions_rounded, const Color(0xFFD97706),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.documentsPending))),
                _metricCard('Documents Complete', summary.documentsComplete, Icons.verified_outlined, const Color(0xFF0D9488),
                    () => _openCustomersWithFilter(const PmSearchFilters(documentStatus: 'Complete'))),
                _metricCard('Waiting for Portal', summary.waitingForPortal, Icons.hourglass_bottom_rounded, const Color(0xFF7C3AED),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.waitingForPortal))),
                _metricCard('Ready for Registration', summary.readyForRegistration, Icons.rocket_launch_outlined, const Color(0xFF2563EB),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.readyForRegistration))),
                _metricCard('Registration In Progress', summary.registrationInProgress, Icons.autorenew_rounded, const Color(0xFFEA580C),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registrationInProgress))),
                _metricCard('Registered Successfully', summary.registeredSuccessfully, Icons.check_circle_outline_rounded, const Color(0xFF059669),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registeredSuccessfully))),
                _metricCard('Registration Failed', summary.registrationFailed, Icons.error_outline_rounded, const Color(0xFFB91C1C),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.registrationFailed))),
                _metricCard('Correction Required', summary.correctionRequired, Icons.report_problem_outlined, const Color(0xFFE11D48),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.correctionRequired))),
                _metricCard('On Hold', summary.onHold, Icons.pause_circle_outline_rounded, const Color(0xFFB45309),
                    () => _openCustomersWithFilter(const PmSearchFilters(registrationStatus: PmRegistrationStatus.onHold))),
              ],
            ),

            const SizedBox(height: 24),
            const Text('PAYMENT & LOAN SUMMARY', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.8)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _metricCard('Total Cash Customers', summary.totalCashCustomers, Icons.payments_outlined, const Color(0xFF059669),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.cash))),
                _metricCard('Total Loan Customers', summary.totalLoanCustomers, Icons.account_balance_outlined, const Color(0xFF2563EB),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.loan))),
                _metricCard('Payment Type Not Decided', summary.paymentNotDecided, Icons.help_outline, const Color(0xFF64748B),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.notDecided))),
                _metricCard('Cash Payment Pending', summary.cashPaymentPending, Icons.money_off_outlined, const Color(0xFFD97706),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.cash))),
                _metricCard('Loan Application Pending', summary.loanApplicationPending, Icons.description_outlined, const Color(0xFFEA580C),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.loan))),
                _metricCard('Loan Sanction Pending', summary.loanSanctionPending, Icons.approval_outlined, const Color(0xFF7C3AED),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.loan))),
                _metricCard('Loan Disbursement Pending', summary.loanDisbursementPending, Icons.hourglass_top_outlined, const Color(0xFFE11D48),
                    () => _openCustomersWithFilter(const PmSearchFilters(paymentType: PmPaymentType.loan))),
              ],
            ),
            if (!_isSalesPerson) ...[
              const SizedBox(height: 24),
              const Text(
                'SALES PERSON-WISE LEAD COUNTS',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.8),
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (context) {
                  final spRows = PmSuryaGharEngine.computeSalesPersonSummary(_scopedRegistrations);
                  if (spRows.isEmpty) {
                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5)),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(14),
                        child: Text(
                          'No Sales Person leads submitted yet.',
                          style: TextStyle(fontSize: 12.5, color: Colors.grey),
                        ),
                      ),
                    );
                  }
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: spRows.map((sp) {
                      return SizedBox(
                        width: 255,
                        child: Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _openCustomersWithFilter(
                              PmSearchFilters(
                                sourceType: PmLeadSource.salesPerson,
                                salesPersonId: sp.salesPersonId,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.person_pin_rounded, size: 18, color: Color(0xFF0284C7)),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          sp.salesPersonName,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Text(
                                        '${sp.totalLeads}',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0284C7),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      Text('Docs Pend: ${sp.documentsPending}', style: const TextStyle(fontSize: 11.5, color: Color(0xFFD97706))),
                                      Text('Registered: ${sp.registeredSuccessfully}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF059669))),
                                      if (sp.correctionRequired > 0)
                                        Text('Correction: ${sp.correctionRequired}', style: const TextStyle(fontSize: 11.5, color: Color(0xFFE11D48))),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metricCard(String title, int count, IconData icon, Color color, VoidCallback onTap) {
    return SizedBox(
      width: 220,
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: color.withValues(alpha: 0.25)),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, color: color, size: 20),
                    ),
                    const Spacer(),
                    Text(
                      '$count',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: VILLAGE-WISE DASHBOARD & REPORT
  // ---------------------------------------------------------------------------
  Widget _buildVillageDashboardTab() {
    final rows = PmSuryaGharEngine.computeVillageSummary(
      _scopedRegistrations,
      villageQuery: _villageSearchCtrl.text,
      staffId: _villageStaffId,
      branchId: _villageBranchId,
      dateFrom: _villageDateFrom,
      dateTo: _villageDateTo,
    );

    final filterDesc = [
      if (_villageSearchCtrl.text.trim().isNotEmpty) 'Village: ${_villageSearchCtrl.text.trim()}',
      if (_villageBranchId != null) 'Branch filtered',
      if (_villageStaffId != null) 'Staff filtered',
      if (_villageDateFrom != null || _villageDateTo != null) 'Date filtered',
    ].join(' | ');

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _villageSearchCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Search Village',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  initialValue: _villageBranchId,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Branch', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Branches')),
                    ..._branches.map((b) => DropdownMenuItem<String>(value: b.id, child: Text(b.name))),
                  ],
                  onChanged: (v) => setState(() => _villageBranchId = v),
                ),
              ),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  initialValue: _villageStaffId,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Staff', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Staff')),
                    ..._staffList.map((s) => DropdownMenuItem<String>(value: s.id, child: Text(s.fullName))),
                  ],
                  onChanged: (v) => setState(() => _villageStaffId = v),
                ),
              ),
              OutlinedButton.icon(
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
                label: Text(
                  _villageDateFrom != null
                      ? '${_df.format(_villageDateFrom!)} - ${_df.format(_villageDateTo!)}'
                      : 'Date Filter',
                ),
              ),
              if (_villageSearchCtrl.text.isNotEmpty ||
                  _villageBranchId != null ||
                  _villageStaffId != null ||
                  _villageDateFrom != null)
                TextButton(
                  onPressed: () => setState(() {
                    _villageSearchCtrl.clear();
                    _villageBranchId = null;
                    _villageStaffId = null;
                    _villageDateFrom = null;
                    _villageDateTo = null;
                  }),
                  child: const Text('Reset'),
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  final bytes = await PmSuryaGharExportService.buildVillageSummaryPdf(
                    rows: rows,
                    filterDescription: filterDesc.isEmpty ? 'All Villages' : filterDesc,
                  );
                  await PmSuryaGharService.exportBytes(
                    bytes: bytes,
                    fileName: 'PM_Surya_Ghar_Village_Summary.pdf',
                  );
                },
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('PDF'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final bytes = PmSuryaGharExportService.buildVillageSummaryExcel(
                    rows: rows,
                    filterDescription: filterDesc.isEmpty ? 'All Villages' : filterDesc,
                  );
                  await PmSuryaGharService.exportBytes(
                    bytes: bytes,
                    fileName: 'PM_Surya_Ghar_Village_Summary.xlsx',
                  );
                },
                icon: const Icon(Icons.table_view_outlined, size: 16),
                label: const Text('Excel'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('No village records match the selected filters.'))
                : SingleChildScrollView(
                    scrollDirection: Axis.vertical,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                        ),
                        columns: const [
                          DataColumn(label: Text('Village Name')),
                          DataColumn(label: Text('Progress')),
                          DataColumn(label: Text('Total'), numeric: true),
                          DataColumn(label: Text('Docs Pending'), numeric: true),
                          DataColumn(label: Text('Docs Complete'), numeric: true),
                          DataColumn(label: Text('Wait Portal'), numeric: true),
                          DataColumn(label: Text('Ready Reg'), numeric: true),
                          DataColumn(label: Text('Reg Pending'), numeric: true),
                          DataColumn(label: Text('Reg Completed'), numeric: true),
                          DataColumn(label: Text('Failed'), numeric: true),
                          DataColumn(label: Text('Correction'), numeric: true),
                          DataColumn(label: Text('Cash'), numeric: true),
                          DataColumn(label: Text('Loan'), numeric: true),
                          DataColumn(label: Text('Not Decided'), numeric: true),
                          DataColumn(label: Text('Cash Pend'), numeric: true),
                          DataColumn(label: Text('Loan App Pend'), numeric: true),
                          DataColumn(label: Text('Loan Disb Pend'), numeric: true),
                        ],
                        rows: rows.map((v) {
                          return DataRow(
                            onSelectChanged: (_) {
                              _openCustomersWithFilter(
                                PmSearchFilters(
                                  villageId: v.villageId,
                                  villageName: v.villageName,
                                  assignedStaffId: _villageStaffId,
                                  docReceivedDateFrom: _villageDateFrom,
                                  docReceivedDateTo: _villageDateTo,
                                ),
                              );
                            },
                            cells: [
                              DataCell(
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(v.villageName, style: const TextStyle(fontWeight: FontWeight.bold)),
                                    if (v.branchName.isNotEmpty)
                                      Text(v.branchName, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                  ],
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 110,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      LinearProgressIndicator(
                                        value: v.registrationProgressPercent / 100.0,
                                        minHeight: 6,
                                      ),
                                      Text('${v.registrationProgressPercent.toStringAsFixed(0)}%', style: const TextStyle(fontSize: 11)),
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(Text('${v.totalCustomers}', style: const TextStyle(fontWeight: FontWeight.bold))),
                              DataCell(Text('${v.documentsPending}')),
                              DataCell(Text('${v.documentsComplete}')),
                              DataCell(Text('${v.waitingForPortal}')),
                              DataCell(Text('${v.readyForRegistration}')),
                              DataCell(Text('${v.registrationPending}', style: const TextStyle(color: Color(0xFFD97706), fontWeight: FontWeight.w600))),
                              DataCell(Text('${v.registeredSuccessfully}', style: const TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.bold))),
                              DataCell(Text('${v.registrationFailed}', style: TextStyle(color: v.registrationFailed > 0 ? const Color(0xFFB91C1C) : null))),
                              DataCell(Text('${v.correctionRequired}')),
                              DataCell(Text('${v.cashCustomers}')),
                              DataCell(Text('${v.loanCustomers}')),
                              DataCell(Text('${v.notDecidedCustomers}')),
                              DataCell(Text('${v.cashPaymentPending}')),
                              DataCell(Text('${v.loanApplicationPending}')),
                              DataCell(Text('${v.loanDisbursementPending}')),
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

  // ---------------------------------------------------------------------------
  // TAB 3: CUSTOMERS & COMBINED SEARCH/FILTERS
  // ---------------------------------------------------------------------------
  Widget _buildCustomersTab() {
    final filtered = PmSuryaGharEngine.applyFilters(_scopedRegistrations, _filters);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Name / Consumer No / Mobile',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _filters = _filters.copyWith(searchQuery: v)),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.branchId,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Branch', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Branches')),
                    ..._branches.map((b) => DropdownMenuItem<String>(value: b.id, child: Text(b.name))),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null
                        ? _filters.copyWith(clearBranch: true, clearVillage: true)
                        : _filters.copyWith(branchId: v, clearVillage: true);
                  }),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.villageId,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Village', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Villages')),
                    ..._villages
                        .where((v) => _filters.branchId == null || v.branchId == _filters.branchId)
                        .map((v) => DropdownMenuItem<String>(value: v.id, child: Text(v.name))),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null ? _filters.copyWith(clearVillage: true) : _filters.copyWith(villageId: v);
                  }),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.assignedStaffId,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Assigned Staff', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All Staff')),
                    ..._staffList.map((s) => DropdownMenuItem<String>(value: s.id, child: Text(s.fullName))),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null ? _filters.copyWith(clearStaff: true) : _filters.copyWith(assignedStaffId: v);
                  }),
                ),
              ),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.paymentType,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Payment Type', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All')),
                    ...PmPaymentType.allTypes.map((p) => DropdownMenuItem<String>(value: p, child: Text(p))),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null ? _filters.copyWith(clearPaymentType: true) : _filters.copyWith(paymentType: v);
                  }),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.documentStatus,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Document Status', isDense: true),
                  items: const [
                    DropdownMenuItem<String>(value: null, child: Text('All')),
                    DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'Partial', child: Text('Partial')),
                    DropdownMenuItem(value: 'Complete', child: Text('Complete')),
                    DropdownMenuItem(value: 'Rejected', child: Text('Rejected')),
                    DropdownMenuItem(value: 'Re-upload Required', child: Text('Re-upload Required')),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null ? _filters.copyWith(clearDocStatus: true) : _filters.copyWith(documentStatus: v);
                  }),
                ),
              ),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.registrationStatus,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Registration Status', isDense: true),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('All')),
                    ...PmRegistrationStatus.allStatuses.map((s) => DropdownMenuItem<String>(value: s, child: Text(s))),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null ? _filters.copyWith(clearRegStatus: true) : _filters.copyWith(registrationStatus: v);
                  }),
                ),
              ),
              SizedBox(
                width: 155,
                child: DropdownButtonFormField<String>(
                  initialValue: _filters.sourceType,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Lead Source', isDense: true),
                  items: const [
                    DropdownMenuItem<String>(value: null, child: Text('All Sources')),
                    DropdownMenuItem(value: PmLeadSource.office, child: Text('Office')),
                    DropdownMenuItem(value: PmLeadSource.salesPerson, child: Text('Sales Person')),
                    DropdownMenuItem(value: PmLeadSource.subVendor, child: Text('Sub Vendor')),
                  ],
                  onChanged: (v) => setState(() {
                    _filters = v == null ? _filters.copyWith(clearSourceType: true) : _filters.copyWith(sourceType: v);
                  }),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (range != null) {
                    setState(() {
                      _filters = _filters.copyWith(
                        docReceivedDateFrom: range.start,
                        docReceivedDateTo: range.end,
                      );
                    });
                  }
                },
                icon: const Icon(Icons.date_range, size: 16),
                label: Text(_filters.docReceivedDateFrom != null ? 'Doc Date Filtered' : 'Doc Received Date'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (range != null) {
                    setState(() {
                      _filters = _filters.copyWith(
                        registrationDateFrom: range.start,
                        registrationDateTo: range.end,
                      );
                    });
                  }
                },
                icon: const Icon(Icons.event_available, size: 16),
                label: Text(_filters.registrationDateFrom != null ? 'Reg Date Filtered' : 'Registration Date'),
              ),
              if (_filters.hasActiveFilters)
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _filters = const PmSearchFilters();
                      _searchCtrl.clear();
                    });
                  },
                  icon: const Icon(Icons.clear_all),
                  label: const Text('Reset Filters'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Showing ${filtered.length} customer(s)', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('No customers match the current search and filter criteria.'))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final r = filtered[i];
                      final stColor = PmRegistrationStatus.color(r.registrationStatus);
                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6)),
                        ),
                        child: ListTile(
                          onTap: () {
                            showDialog(
                              context: context,
                              builder: (_) => PmCustomerDetailDialog(
                                registration: r,
                                portalSettings: _portalSettings,
                                branches: _branches,
                                villages: _villages,
                                staffList: _staffList,
                                isAdmin: _isAdmin,
                                canEdit: _canEdit,
                                canManageOfficialStatus: _canManageOfficialStatus,
                                isSalesPerson: _isSalesPerson,
                                onUpdated: () => _loadAll(silent: true),
                              ),
                            );
                          },
                          leading: CircleAvatar(
                            backgroundColor: stColor.withValues(alpha: 0.14),
                            child: Text(
                              r.customerName.isNotEmpty ? r.customerName[0].toUpperCase() : '?',
                              style: TextStyle(color: stColor, fontWeight: FontWeight.bold),
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${r.customerName}  •  ${r.consumerNo}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (r.isSubVendorLead || r.isSalesPersonLead)
                                Container(
                                  margin: const EdgeInsets.only(left: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (r.isSubVendorLead ? const Color(0xFF7C3AED) : const Color(0xFF0284C7))
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    r.isSubVendorLead
                                        ? 'Sub Vendor${(r.subVendorName ?? '').isNotEmpty ? ': ${r.subVendorName}' : ''}'
                                        : 'Sales Person${(r.salesPersonName ?? '').isNotEmpty ? ': ${r.salesPersonName}' : ''}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: r.isSubVendorLead ? const Color(0xFF7C3AED) : const Color(0xFF0284C7),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          subtitle: Text(
                            '${r.villageName}, ${r.branchName} • ${r.systemCapacity} • ${r.mobile}'
                            ' • Staff: ${r.assignedStaffName ?? 'Unassigned'}'
                            ' • Docs: ${r.documentCompletionStatus}'
                            ' • Payment: ${r.paymentType}',
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: stColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              r.registrationStatus,
                              style: TextStyle(color: stColor, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 4: ALL 13 REPORTS & PDF / EXCEL EXPORT
  // ---------------------------------------------------------------------------
  Widget _buildReportsTab() {
    final rows = PmSuryaGharEngine.filterForReport(_selectedReport, _scopedRegistrations, _filters);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 340,
                child: DropdownButtonFormField<PmReportType>(
                  initialValue: _selectedReport,
                  decoration: const InputDecoration(labelText: 'Select Report (13 Standard Reports)', isDense: true),
                  items: PmReportType.values
                      .map((r) => DropdownMenuItem(value: r, child: Text(r.title)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedReport = v);
                  },
                ),
              ),
              FilledButton.icon(
                onPressed: () => _exportReportPdf(_selectedReport),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportReportExcel(_selectedReport),
                icon: const Icon(Icons.table_view_outlined, size: 18),
                label: const Text('Export Excel'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Applied Filters: ${PmSuryaGharEngine.describeFilters(_filters)} • Matching Rows: ${rows.length}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('No records match this report and active filters.'))
                : SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('#')),
                          DataColumn(label: Text('Customer Name')),
                          DataColumn(label: Text('Consumer No')),
                          DataColumn(label: Text('Branch')),
                          DataColumn(label: Text('Village')),
                          DataColumn(label: Text('kW')),
                          DataColumn(label: Text('Staff')),
                          DataColumn(label: Text('Docs')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Payment Type')),
                          DataColumn(label: Text('Portal ID')),
                        ],
                        rows: List.generate(rows.length, (i) {
                          final r = rows[i];
                          return DataRow(cells: [
                            DataCell(Text('${i + 1}')),
                            DataCell(Text(r.customerName)),
                            DataCell(Text(r.consumerNo)),
                            DataCell(Text(r.branchName)),
                            DataCell(Text(r.villageName)),
                            DataCell(Text(r.systemCapacity)),
                            DataCell(Text(r.assignedStaffName ?? '—')),
                            DataCell(Text(r.documentCompletionStatus)),
                            DataCell(Text(r.registrationStatus)),
                            DataCell(Text(r.paymentType)),
                            DataCell(Text(r.portalRegistrationId ?? '—')),
                          ]);
                        }),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 5: MASTERS (BRANCHES, VILLAGES, STAFF ACCESS, DUPLICATES, PORTAL HISTORY)
  // ---------------------------------------------------------------------------
  Widget _buildMastersAndPortalTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Branches & Villages Management
          Row(
            children: [
              const Text('Branch & Village Master Data', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _showAddBranchDialog,
                icon: const Icon(Icons.add_business_outlined, size: 16),
                label: const Text('Add Branch'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _branches.isEmpty ? null : _showAddVillageDialog,
                icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                label: const Text('Add Village'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: _branches.map((b) {
              final bVillages = _villages.where((v) => v.branchId == b.id).toList();
              return SizedBox(
                width: 340,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.business_outlined, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${b.name} (${b.discomName})',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Text('${bVillages.length} villages', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: bVillages
                              .map((v) => Chip(label: Text(v.name, style: const TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact))
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const Divider(height: 32),

          // 2. Staff Branch Access Assignment
          const Text('Staff Branch Authorization', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
            'Staff members can only view and manage PM Surya Ghar customers in branches authorized below (enforced by database RLS).',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          ..._staffList.where((s) {
            final r = s.role.toLowerCase();
            return r != 'admin' && r != 'super_admin' && r != 'owner';
          }).map((staff) => ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: Text('${staff.fullName} (${staff.role})'),
                subtitle: Text(staff.email),
                trailing: OutlinedButton(
                  onPressed: () => _showAssignBranchesDialog(staff),
                  child: const Text('Assign Branches'),
                ),
              )),

          const Divider(height: 32),

          // 3. Duplicate Cases Review Queue
          const Text('Duplicate Consumer Number Review Queue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_duplicateCases.isEmpty)
            const Text('No duplicate review cases.', style: TextStyle(color: Colors.grey))
          else
            ..._duplicateCases.map((d) => Card(
                  child: ListTile(
                    title: Text('${d.consumerNo} — ${d.proposedCustomerName} (${d.status})'),
                    subtitle: Text(
                      'Submitted by: ${d.submittedByName ?? 'Staff'} • Reason: ${d.reason ?? '—'}'
                      '${d.resolutionNotes != null ? '\nResolution: ${d.resolutionNotes}' : ''}',
                    ),
                    trailing: d.status == 'Pending Review'
                        ? Wrap(
                            spacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: () async {
                                  await PmSuryaGharService.repo.resolveDuplicateCase(
                                    dupCase: d,
                                    resolutionStatus: 'Linked Existing',
                                    resolutionNotes: 'Reviewed and linked to existing customer by Admin',
                                  );
                                  _loadAll();
                                },
                                child: const Text('Link Existing'),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await PmSuryaGharService.repo.resolveDuplicateCase(
                                    dupCase: d,
                                    resolutionStatus: 'Rejected',
                                    resolutionNotes: 'Duplicate rejected by Admin',
                                  );
                                  _loadAll();
                                },
                                child: const Text('Reject', style: TextStyle(color: Colors.red)),
                              ),
                            ],
                          )
                        : null,
                  ),
                )),

          const Divider(height: 32),

          // 4. Portal Availability Audit History
          const Text('Portal Availability History', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ..._portalHistory.take(15).map((h) => ListTile(
                dense: true,
                leading: const Icon(Icons.public, size: 18),
                title: Text('${h['previous_status']} → ${h['new_status']} (${h['affected_customers_count'] ?? 0} affected)'),
                subtitle: Text(
                  'By: ${h['changed_by_name'] ?? 'Admin'} • ${h['changed_at'] != null ? _dtf.format(DateTime.parse(h['changed_at'].toString()).toLocal()) : ''}'
                  '${h['remarks'] != null ? ' — ${h['remarks']}' : ''}',
                ),
              )),
        ],
      ),
    );
  }

  Future<void> _showAddBranchDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final discomCtrl = TextEditingController(text: 'MSEDCL');
    final distCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Branch'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Branch Name *')),
              const SizedBox(height: 10),
              TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Branch Code')),
              const SizedBox(height: 10),
              TextField(controller: discomCtrl, decoration: const InputDecoration(labelText: 'DISCOM Name')),
              const SizedBox(height: 10),
              TextField(controller: distCtrl, decoration: const InputDecoration(labelText: 'District')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      await PmSuryaGharService.repo.createBranch(
        name: nameCtrl.text.trim(),
        code: codeCtrl.text.trim(),
        discomName: discomCtrl.text.trim(),
        district: distCtrl.text.trim(),
      );
      _loadAll();
    }
    nameCtrl.dispose();
    codeCtrl.dispose();
    discomCtrl.dispose();
    distCtrl.dispose();
  }

  Future<void> _showAddVillageDialog() async {
    String selectedBranchId = _branches.first.id;
    final nameCtrl = TextEditingController();
    final talukaCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Add Village'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedBranchId,
                  decoration: const InputDecoration(labelText: 'Branch *'),
                  items: _branches.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
                  onChanged: (v) {
                    if (v != null) setS(() => selectedBranchId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Village Name *')),
                const SizedBox(height: 10),
                TextField(controller: talukaCtrl, decoration: const InputDecoration(labelText: 'Taluka')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      try {
        await PmSuryaGharService.repo.quickAddVillage(
          branchId: selectedBranchId,
          name: nameCtrl.text.trim(),
          taluka: talukaCtrl.text.trim(),
        );
        await _loadAll();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Village "${nameCtrl.text.trim()}" added!'), backgroundColor: Colors.green),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to add village: ${e.toString().replaceAll('Exception: ', '')}'), backgroundColor: Colors.red),
          );
        }
      }
    }
    nameCtrl.dispose();
    talukaCtrl.dispose();
  }

  Future<void> _showAssignBranchesDialog(PmStaffOption staff) async {
    final existing = await PmSuryaGharService.repo.fetchStaffBranchAccess(staff.id);
    final selected = existing.map((e) => e.branchId).toSet();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Authorized Branches: ${staff.fullName}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: _branches
                  .map((b) => CheckboxListTile(
                        value: selected.contains(b.id),
                        title: Text(b.name),
                        subtitle: Text(b.discomName),
                        onChanged: (val) => setS(() {
                          if (val == true) {
                            selected.add(b.id);
                          } else {
                            selected.remove(b.id);
                          }
                        }),
                      ))
                  .toList(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Access')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await PmSuryaGharService.repo.setStaffBranches(
        userId: staff.id,
        branchIds: selected.toList(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Updated branch access for ${staff.fullName}.'), backgroundColor: Colors.green),
        );
      }
    }
  }

  void _openAddNewLeadDialog() {
    showDialog(
      context: context,
      builder: (_) => PmCustomerFormDialog(
        branches: _branches,
        villages: _villages,
        staffList: _staffList,
        isSalesPerson: _isSalesPerson,
        salesPersonId: _isSalesPerson ? _currentUserId : null,
        salesPersonName: _isSalesPerson ? (widget.userProfile?['full_name'] as String?) : null,
        onSaved: _loadAll,
        onVillageAdded: (v) {
          if (mounted && !_villages.any((e) => e.id == v.id)) {
            setState(() {
              _villages = [..._villages, v]
                ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            });
          }
        },
      ),
    );
  }

  Widget _buildSimpleSalesPersonView(ColorScheme cs) {
    final myLeads = _scopedRegistrations;
    final summary = PmSuryaGharEngine.computeSalesPersonDashboardSummary(myLeads);
    final filtered = myLeads.where((r) {
      final salesStatus = PmSalesLeadStatus.labelFor(r.registrationStatus);
      if (_salesStatusFilter != null && salesStatus != _salesStatusFilter) {
        return false;
      }
      final q = _salesQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final matchName = r.customerName.toLowerCase().contains(q);
        final matchConsumer = r.consumerNo.toLowerCase().contains(q);
        final matchVillage = r.villageName.toLowerCase().contains(q);
        if (!matchName && !matchConsumer && !matchVillage) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          color: cs.surface,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF57C00).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.wb_sunny_rounded, color: Color(0xFFF57C00)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SIYA ONE • PM Surya Ghar Leads',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'Add New Lead & My Leads',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _openAddNewLeadDialog,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Add New Lead'),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _loadAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, style: const TextStyle(color: Colors.red)),
                          const SizedBox(height: 10),
                          FilledButton(onPressed: _loadAll, child: const Text('Retry')),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadAll,
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _salesSummaryCard(
                                'Total Leads',
                                summary.totalLeads,
                                const Color(0xFF1D4ED8),
                                Icons.people_alt_outlined,
                                onTap: () => setState(() => _salesStatusFilter = null),
                              ),
                              _salesSummaryCard(
                                'Not Registered',
                                summary.notRegistered,
                                const Color(0xFF6B7280),
                                Icons.hourglass_empty_rounded,
                                onTap: () => setState(() => _salesStatusFilter = PmSalesLeadStatus.notRegistered),
                              ),
                              _salesSummaryCard(
                                'Registration Pending',
                                summary.registrationPending,
                                const Color(0xFFD97706),
                                Icons.pending_actions_rounded,
                                onTap: () => setState(() => _salesStatusFilter = PmSalesLeadStatus.registrationPending),
                              ),
                              _salesSummaryCard(
                                'Registered Successfully',
                                summary.registeredSuccessfully,
                                const Color(0xFF16A34A),
                                Icons.verified_rounded,
                                onTap: () => setState(() => _salesStatusFilter = PmSalesLeadStatus.registeredSuccessfully),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Text(
                                'My Leads (${myLeads.length})',
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                              ),
                              const Spacer(),
                              SizedBox(
                                width: 280,
                                child: TextField(
                                  decoration: const InputDecoration(
                                    hintText: 'Search Name, Consumer No, Village...',
                                    prefixIcon: Icon(Icons.search, size: 18),
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (v) => setState(() => _salesQuery = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                FilterChip(
                                  label: const Text('All'),
                                  selected: _salesStatusFilter == null,
                                  onSelected: (_) => setState(() => _salesStatusFilter = null),
                                ),
                                const SizedBox(width: 8),
                                ...PmSalesLeadStatus.allStatuses.map(
                                  (status) => Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: FilterChip(
                                      label: Text(status),
                                      selected: _salesStatusFilter == status,
                                      onSelected: (sel) => setState(
                                        () => _salesStatusFilter = sel ? status : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (filtered.isEmpty)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Center(
                                  child: Text(
                                    myLeads.isEmpty
                                        ? 'No leads submitted yet. Click "Add New Lead" to get started.'
                                        : 'No leads match the selected filter.',
                                  ),
                                ),
                              ),
                            )
                          else
                            ...filtered.map((r) {
                              final salesStatus = PmSalesLeadStatus.labelFor(r.registrationStatus);
                              final stColor = PmSalesLeadStatus.colorFor(salesStatus);
                              final subDate = r.createdAt ?? r.documentReceivedDate;
                              return Card(
                                elevation: 0,
                                margin: const EdgeInsets.only(bottom: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  onTap: () {
                                    showDialog(
                                      context: context,
                                      builder: (_) => PmCustomerDetailDialog(
                                        registration: r,
                                        portalSettings: _portalSettings,
                                        branches: _branches,
                                        villages: _villages,
                                        staffList: _staffList,
                                        isAdmin: false,
                                        canEdit: _canEdit,
                                        canManageOfficialStatus: false,
                                        isSalesPerson: true,
                                        onUpdated: () => _loadAll(silent: true),
                                      ),
                                    );
                                  },
                                  leading: CircleAvatar(
                                    backgroundColor: stColor.withValues(alpha: 0.14),
                                    child: Text(
                                      r.customerName.isNotEmpty ? r.customerName[0].toUpperCase() : '?',
                                      style: TextStyle(color: stColor, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  title: Text(
                                    '${r.customerName}  •  ${r.consumerNo}',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Village: ${r.villageName} • Capacity: ${r.systemCapacity} • ${r.paymentType}',
                                          style: const TextStyle(fontSize: 12.5),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Submitted: ${subDate != null ? _df.format(subDate.toLocal()) : '—'} • Docs: ${r.documentCompletionStatus}',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: stColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(color: stColor.withValues(alpha: 0.4)),
                                    ),
                                    child: Text(
                                      salesStatus,
                                      style: TextStyle(
                                        color: stColor,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _salesSummaryCard(
    String label,
    int count,
    Color color,
    IconData icon, {
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 210,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
                  ),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
