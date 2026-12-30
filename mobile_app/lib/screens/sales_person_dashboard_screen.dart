import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/push_notification_service.dart';
import '../services/record_service.dart';
import '../services/supabase_service.dart';
import '../utils/back_navigation_helper.dart';
import '../utils/tap_guard.dart';
import '../widgets/notification_bell_button.dart';
import 'login_screen.dart';
import 'pm_customer_detail_mobile_screen.dart';
import 'pm_customer_form_mobile_screen.dart';

/// Simple, dedicated SIYA ONE Sales Person Dashboard containing ONLY
/// PM Surya Ghar Lead Registration Management: Add New Lead & My Leads.
class SalesPersonDashboardScreen extends StatefulWidget {
  final Map<String, dynamic>? initialProfileForTesting;
  final List<PmSuryaGharRegistration>? initialLeadsForTesting;
  final List<PmBranch>? initialBranchesForTesting;
  final List<PmVillage>? initialVillagesForTesting;

  const SalesPersonDashboardScreen({
    super.key,
    this.initialProfileForTesting,
    this.initialLeadsForTesting,
    this.initialBranchesForTesting,
    this.initialVillagesForTesting,
  });

  @override
  State<SalesPersonDashboardScreen> createState() => _SalesPersonDashboardScreenState();
}

class _SalesPersonDashboardScreenState extends State<SalesPersonDashboardScreen> {
  static const Color _navy = Color(0xFF0F2D69);
  static const Color _emerald = Color(0xFF059669);
  static const Color _amber = Color(0xFFD97706);
  final DateFormat _df = DateFormat('dd/MM/yyyy');

  Map<String, dynamic>? _profile;
  List<PmSuryaGharRegistration> _leads = [];
  List<PmBranch> _branches = [];
  List<PmVillage> _villages = [];
  List<PmStaffOption> _staffList = [];
  PmPortalSettings _portalSettings = const PmPortalSettings();

  bool _isLoading = true;
  String? _error;
  String? _statusFilter; // null = All, or one of PmSalesLeadStatus.allStatuses
  final TextEditingController _searchCtrl = TextEditingController();
  DateTime? _lastBackPressTime;
  RealtimeChannel? _rtChannel;

  String? get _currentUid =>
      _profile?['id']?.toString() ?? SupabaseService.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfileForTesting;
    _branches = widget.initialBranchesForTesting ?? [];
    _villages = widget.initialVillagesForTesting ?? [];

    if (widget.initialLeadsForTesting != null) {
      _leads = _scopeToOwnLeads(widget.initialLeadsForTesting!);
      _isLoading = false;
    } else {
      _loadAll();
      _subscribeRealtime();
    }
  }

  @override
  void dispose() {
    _rtChannel?.unsubscribe();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _subscribeRealtime() {
    try {
      _rtChannel = MobilePmSuryaGharService.repo.subscribeToPmUpdates(() {
        if (mounted) _loadAll(silent: true);
      });
    } catch (_) {}
  }

  List<PmSuryaGharRegistration> _scopeToOwnLeads(List<PmSuryaGharRegistration> list) {
    final uid = _currentUid;
    if (uid == null || uid.isEmpty) return const [];
    return list.where((r) =>
        r.isActive &&
        (r.salesPersonId == uid ||
            r.createdBy == uid ||
            r.assignedStaffId == uid)).toList();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      _profile ??= await MobileRecordService.getCurrentStaffProfile();
      final repo = MobilePmSuryaGharService.repo;
      final res = await Future.wait([
        repo.fetchPortalSettings(),
        repo.fetchBranches(activeOnly: true),
        repo.fetchVillages(activeOnly: true),
        repo.fetchStaffOptions(),
        repo.fetchRegistrations(),
      ]);
      if (!mounted) return;
      setState(() {
        _portalSettings = res[0] as PmPortalSettings;
        _branches = res[1] as List<PmBranch>;
        _villages = res[2] as List<PmVillage>;
        _staffList = res[3] as List<PmStaffOption>;
        _leads = _scopeToOwnLeads(res[4] as List<PmSuryaGharRegistration>);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  List<PmSuryaGharRegistration> get _filteredLeads {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _leads.where((r) {
      final salesStatus = PmSalesLeadStatus.labelFor(r.registrationStatus);
      if (_statusFilter != null && salesStatus != _statusFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final match = r.customerName.toLowerCase().contains(q) ||
            r.consumerNo.toLowerCase().contains(q) ||
            r.villageName.toLowerCase().contains(q) ||
            r.mobile.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openAddNewLead() async {
    if (_branches.isEmpty && widget.initialLeadsForTesting == null) {
      await _loadAll();
    }
    if (!mounted) return;
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PmCustomerFormMobileScreen(
          branches: _branches,
          villages: _villages,
          staffList: _staffList,
          isSalesPerson: true,
          salesPersonId: _currentUid,
          salesPersonName: _profile?['full_name']?.toString(),
        ),
      ),
    );
    if (created == true && widget.initialLeadsForTesting == null) {
      _loadAll();
    }
  }

  Future<void> _openLeadDetail(PmSuryaGharRegistration lead) async {
    await SafeNav.push(
      context,
      MaterialPageRoute(
        builder: (_) => PmCustomerDetailMobileScreen(
          registration: lead,
          portalSettings: _portalSettings,
          branches: _branches,
          villages: _villages,
          staffList: _staffList,
          canEdit: true,
          canManageOfficialStatus: false,
          isSalesPerson: true,
        ),
      ),
      cooldownKey: 'sp_lead_${lead.id}',
    );
    if (widget.initialLeadsForTesting == null) {
      _loadAll();
    }
  }

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out of SIYA ONE?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await PushNotificationService.deactivateOnLogout();
    } catch (_) {}
    await SupabaseService.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MobileLoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final summary = PmSuryaGharEngine.computeSalesPersonDashboardSummary(_leads);
    final displayed = _filteredLeads;
    final salesName = (_profile?['full_name'] as String?)?.trim();
    final greetingName = (salesName != null && salesName.isNotEmpty) ? salesName : 'Sales Partner';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        BackNavigationHelper.handleDoubleBackPress(
          context: context,
          lastBackPressTime: _lastBackPressTime,
          onTimeUpdated: (t) => _lastBackPressTime = t,
        );
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
          titleSpacing: 14,
          title: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: Colors.white,
                child: ClipOval(
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.solar_power_rounded,
                      color: _navy,
                      size: 18,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SIYA ONE',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    Text(
                      'PM Surya Ghar • Sales Person',
                      style: TextStyle(fontSize: 11, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            NotificationBellButton(
              userRole: (_profile?['role'] ?? 'sales').toString(),
              permissions: const {
                'pm_surya_ghar': ['view', 'create', 'edit'],
              },
              preloadedUnreadCount: widget.initialProfileForTesting != null ? 0 : null,
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _isLoading ? null : () => _loadAll(),
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Sign Out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () => _loadAll(),
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              // Greeting & Primary Add New Lead CTA
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0F2D69), Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome, $greetingName',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'PM Surya Ghar Lead Registration',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _openAddNewLead,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: _navy,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
                        label: const Text(
                          'Add New Lead',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4 Dashboard Summary Cards ONLY
              GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 2.15,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _summaryCard(
                    title: 'Total Leads',
                    count: summary.totalLeads,
                    color: _navy,
                    selected: _statusFilter == null,
                    onTap: () => setState(() => _statusFilter = null),
                  ),
                  _summaryCard(
                    title: 'Not Registered',
                    count: summary.notRegistered,
                    color: _amber,
                    selected: _statusFilter == PmSalesLeadStatus.notRegistered,
                    onTap: () => setState(() => _statusFilter = PmSalesLeadStatus.notRegistered),
                  ),
                  _summaryCard(
                    title: 'Registration Pending',
                    count: summary.registrationPending,
                    color: const Color(0xFF2563EB),
                    selected: _statusFilter == PmSalesLeadStatus.registrationPending,
                    onTap: () => setState(() => _statusFilter = PmSalesLeadStatus.registrationPending),
                  ),
                  _summaryCard(
                    title: 'Registered Successfully',
                    count: summary.registeredSuccessfully,
                    color: _emerald,
                    selected: _statusFilter == PmSalesLeadStatus.registeredSuccessfully,
                    onTap: () => setState(() => _statusFilter = PmSalesLeadStatus.registeredSuccessfully),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // My Leads Section Header
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'My Leads',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _navy),
                    ),
                  ),
                  Text(
                    '${displayed.length} of ${summary.totalLeads}',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Search & 6 Registration Status Filter Chips
              TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search by Customer Name, Consumer No or Village...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('All'),
                        selected: _statusFilter == null,
                        onSelected: (_) => setState(() => _statusFilter = null),
                      ),
                    ),
                    ...PmSalesLeadStatus.allStatuses.map((statusLabel) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(statusLabel),
                            selected: _statusFilter == statusLabel,
                            onSelected: (_) => setState(
                              () => _statusFilter = (_statusFilter == statusLabel) ? null : statusLabel,
                            ),
                          ),
                        )),
                  ],
                ),
              ),
              const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),

              if (_isLoading)
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                )
              else if (_error != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverToBoxAdapter(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Text(_error!, style: const TextStyle(color: Colors.red)),
                            const SizedBox(height: 10),
                            FilledButton(onPressed: () => _loadAll(), child: const Text('Retry')),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else if (displayed.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverToBoxAdapter(
                    child: Card(
                      color: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(Icons.wb_sunny_outlined, size: 42, color: Colors.amber.shade700),
                            const SizedBox(height: 10),
                            const Text(
                              'No leads found',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tap "Add New Lead" above to submit a PM Surya Ghar customer.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverList.builder(
                    itemCount: displayed.length,
                    itemBuilder: (context, index) {
                      final lead = displayed[index];
                      final regLabel = PmSalesLeadStatus.labelFor(lead.registrationStatus);
                      final regColor = PmSalesLeadStatus.colorFor(regLabel);
                      final docColor = PmDocVerificationStatus.color(lead.documentCompletionStatus);
                      final submittedDate = _df.format(lead.leadDate ?? lead.createdAt ?? DateTime.now());
                      final needsCorrection = regLabel == PmSalesLeadStatus.correctionRequired;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        elevation: 0,
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: needsCorrection ? regColor.withValues(alpha: 0.6) : Colors.grey.shade200,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _openLeadDetail(lead),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        lead.customerName,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: _navy,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: regColor.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: regColor.withValues(alpha: 0.35)),
                                      ),
                                      child: Text(
                                        regLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: regColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 4,
                                  children: [
                                    _infoItem(Icons.tag_rounded, 'Consumer No: ${lead.consumerNo}'),
                                    _infoItem(
                                      Icons.location_on_outlined,
                                      'Village: ${lead.villageName.isNotEmpty ? lead.villageName : '-'}',
                                    ),
                                    _infoItem(Icons.calendar_today_outlined, 'Date: $submittedDate'),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: docColor.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Document Status: ${lead.documentCompletionStatus}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: docColor,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      needsCorrection ? 'Upload Docs >' : 'Details >',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: needsCorrection ? regColor : _navy,
                                      ),
                                    ),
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
          ),
        ),
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required int count,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? color.withValues(alpha: 0.12) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : Colors.grey.shade200,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$count',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black87),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoItem(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13.5, color: Colors.grey.shade600),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade800)),
      ],
    );
  }
}
