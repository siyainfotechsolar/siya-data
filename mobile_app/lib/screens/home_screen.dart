import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import '../services/sub_vendor_service.dart';
import '../utils/back_navigation_helper.dart';
import '../utils/tap_guard.dart';
import 'login_screen.dart';

import 'consumer_records_screen.dart';
import 'search_records_screen.dart';
import 'profile_screen.dart';
import 'priority_screen.dart';
import '../services/record_service.dart';
import '../services/realtime_service.dart';
import 'leads_screen.dart';
import 'settings_screen.dart';
import '../services/share_intent_service.dart';
import 'create_task_screen.dart';
import 'sync_center_screen.dart';
import 'payment_dashboard_screen.dart';
import 'my_tasks_screen.dart';
import '../widgets/sync_status_indicator.dart';
import '../services/connectivity_service.dart';
import '../services/app_intelligence_service.dart';
import '../services/push_notification_service.dart';
import '../widgets/notification_bell_button.dart';
import 'action_center_screen.dart';
import 'admin_advance_deposit_entry_screen.dart';
import 'admin_customer_payment_entry_screen.dart';
import 'admin_material_outward_screen.dart';
import 'admin_material_receipt_return_screen.dart';
import 'admin_data_collector_report_screen.dart';
import 'admin_sales_login_screen.dart';
import 'admin_site_assignment_entry_screen.dart';
import 'admin_sub_vendor_hub_screen.dart';
import 'admin_vendor_payout_entry_screen.dart';
import 'sub_vendor_dashboard_screen.dart';
import 'tasks_list_screen.dart';
import 'payment_reports_screen.dart';
import 'pm_customer_detail_mobile_screen.dart';
import 'pm_customer_form_mobile_screen.dart';
import 'pm_surya_ghar_mobile_screen.dart';
import 'pm_inverter_upload_screen.dart';
import 'data_collector_dashboard_screen.dart';
import 'sales_person_dashboard_screen.dart';

class MobileHomeScreen extends StatefulWidget {
  final Map<String, dynamic>? initialProfileForTesting;
  final List<PmSuryaGharRegistration>? initialSalesLeadsForTesting;

  const MobileHomeScreen({
    super.key,
    this.initialProfileForTesting,
    this.initialSalesLeadsForTesting,
  });

  @override
  State<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends State<MobileHomeScreen> {
  int _currentIndex = 0;
  String _selectedSiteType = 'Subsidy';
  Map<String, dynamic>? _summaryCounts;
  OperationalInsights? _operationalInsights;
  bool _isLoadingSummary = false;
  String? _summaryError;
  StreamSubscription<MobileRecordChangeEvent>? _metricsSub;
  Map<String, dynamic>? _userProfile;
  List<PmSuryaGharRegistration> _salesLeads = [];
  List<PmBranch> _pmBranches = [];
  List<PmVillage> _pmVillages = [];
  List<PmStaffOption> _pmStaffList = [];
  PmPortalSettings _pmPortalSettings = const PmPortalSettings();
  bool _loadingSalesLeads = false;
  final SearchRecordsBackController _searchBackController =
      SearchRecordsBackController();

  bool get _isSalesPerson {
    final role = (_userProfile?['role'] as String? ?? '').toLowerCase();
    return role == 'sales' || role == 'sales_person';
  }

  String? get _currentProfileId =>
      _userProfile?['id']?.toString() ?? SupabaseService.currentUser?.id;

  @override
  void initState() {
    super.initState();
    if (widget.initialProfileForTesting != null) {
      _userProfile = widget.initialProfileForTesting;
    }
    if (widget.initialSalesLeadsForTesting != null) {
      _salesLeads = List<PmSuryaGharRegistration>.of(widget.initialSalesLeadsForTesting!);
    }
    _loadUserProfile();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isSalesPerson) return;
      final pending = ShareIntentService.consumePendingDocument();
      if (pending != null && mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => CreateTaskScreen(document: pending)),
        );
      }
    });
  }

  void _initMetricsRealtime() {
    try {
      MobileRealtimeService.initialize();
      _metricsSub = MobileRealtimeService.recordEvents.listen((_) {
        if (mounted) _loadSummary();
      });
    } catch (_) {
      // Uninitialized Supabase in offline/test bootstrap
    }
  }

  @override
  void dispose() {
    _metricsSub?.cancel();
    super.dispose();
  }

  Future<void> _loadSummary() async {
    if (mounted) {
      setState(() {
        _isLoadingSummary = true;
        _summaryError = null;
      });
    }
    try {
      final summaryFuture = MobileRecordService.fetchDashboardSummary(siteType: _selectedSiteType);
      final insightsFuture = AppIntelligenceService.computeInsights();
      final results = await Future.wait([summaryFuture, insightsFuture]);
      if (mounted) {
        setState(() {
          _summaryCounts = results[0] as Map<String, dynamic>?;
          _operationalInsights = results[1] as OperationalInsights?;
          _isLoadingSummary = false;
          _summaryError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingSummary = false;
          _summaryError = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Future<void> _loadUserProfile() async {
    final seeded = widget.initialProfileForTesting;
    if (seeded != null) {
      if (mounted) setState(() => _userProfile = seeded);
      return;
    }
    final profile = await MobileRecordService.getCurrentStaffProfile();
    if (profile != null) {
      final st = (profile['status'] as String? ?? 'Active').toLowerCase();
      final active = profile['is_active'] as bool? ?? true;
      if (!active || st == 'inactive' || st == 'blocked' || st == 'suspended') {
        await _handleSignOut();
        return;
      }
    }
    var role = (profile?['role'] ?? SupabaseService.currentUser?.userMetadata?['role'])
        ?.toString()
        .toLowerCase();
    if (role == null || role.isEmpty) {
      final sv = await SubVendorService.fetchCurrentVendorProfile();
      if (sv != null) role = 'sub_vendor';
    }
    if ((role == 'sub_vendor' || role == 'vendor') && mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const SubVendorMobileDashboardScreen()),
      );
      return;
    }
    if (UserRole.isInverterCollector(role ?? '') && mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DataCollectorDashboardScreen(
            userRole: role!,
            userProfile: profile,
          ),
        ),
      );
      return;
    }
    if (mounted) setState(() => _userProfile = profile);
    if (_isSalesPerson) {
      _loadSalesPersonLeads();
    } else if (profile != null) {
      _loadSummary();
      _initMetricsRealtime();
    }
  }

  Future<void> _loadSalesPersonLeads() async {
    if (widget.initialSalesLeadsForTesting != null) return;
    if (mounted) setState(() => _loadingSalesLeads = true);
    try {
      final repo = MobilePmSuryaGharService.repo;
      final res = await Future.wait([
        repo.fetchPortalSettings(),
        repo.fetchBranches(activeOnly: true),
        repo.fetchVillages(activeOnly: true),
        repo.fetchStaffOptions(),
        repo.fetchRegistrations(),
      ]);
      final uid = _currentProfileId;
      final all = res[4] as List<PmSuryaGharRegistration>;
      final own = (uid != null && uid.isNotEmpty)
          ? all.where((r) =>
              r.salesPersonId == uid ||
              r.createdBy == uid ||
              r.assignedStaffId == uid).toList()
          : all;
      if (mounted) {
        setState(() {
          _pmPortalSettings = res[0] as PmPortalSettings;
          _pmBranches = res[1] as List<PmBranch>;
          _pmVillages = res[2] as List<PmVillage>;
          _pmStaffList = res[3] as List<PmStaffOption>;
          _salesLeads = own;
          _loadingSalesLeads = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSalesLeads = false);
    }
  }

  Future<void> _openSalesPersonAddLead() async {
    if (_pmBranches.isNotEmpty) {
      final created = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => PmCustomerFormMobileScreen(
            branches: _pmBranches,
            villages: _pmVillages,
            staffList: _pmStaffList,
            isSalesPerson: true,
            salesPersonId: _currentProfileId,
            salesPersonName: _userProfile?['full_name']?.toString(),
          ),
        ),
      );
      if (created == true) _loadSalesPersonLeads();
      return;
    }
    await SafeNav.push(
      context,
      MaterialPageRoute(
        builder: (_) => PmSuryaGharMobileScreen(
          userRole: (_userProfile?['role'] as String?) ?? 'sales',
          userProfile: _userProfile,
          isSalesPerson: true,
          salesPersonId: _currentProfileId,
          salesPersonName: _userProfile?['full_name']?.toString(),
          openAddLead: true,
        ),
      ),
      cooldownKey: 'sp_add_lead',
    );
    _loadSalesPersonLeads();
  }

  Widget _buildSalesPersonLeadSection(ThemeData theme, ColorScheme cs) {
    final uid = _currentProfileId;
    final myLeads = (uid != null && uid.isNotEmpty)
        ? _salesLeads.where((r) =>
            r.salesPersonId == uid ||
            r.createdBy == uid ||
            r.assignedStaffId == uid).toList()
        : _salesLeads;
    final summary = PmSuryaGharEngine.computeDashboardSummary(myLeads);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFF59E0B), width: 1.2),
        ),
        color: const Color(0xFFFFFBEB),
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
                      color: const Color(0xFFD97706),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.wb_sunny_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SIYA ONE • PM Surya Ghar Leads',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: Color(0xFF92400E)),
                        ),
                        Text(
                          'Submit Lead • Upload Docs • Live Office Status',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFB45309)),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _openSalesPersonAddLead,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFB45309),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 15),
                    label: const Text('Add New Lead'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _salesMiniChip('Total: ${summary.totalCustomers}', const Color(0xFF0F2D69)),
                  _salesMiniChip('Docs Pend: ${summary.documentsPending}', const Color(0xFFD97706)),
                  _salesMiniChip('Registered: ${summary.registeredSuccessfully}', const Color(0xFF059669)),
                  if (summary.correctionRequired > 0)
                    _salesMiniChip('Correction: ${summary.correctionRequired}', const Color(0xFFE11D48)),
                ],
              ),
              if (_loadingSalesLeads)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: LinearProgressIndicator(minHeight: 2),
                )
              else if (myLeads.isNotEmpty) ...[
                const Divider(height: 18),
                ...myLeads.take(5).map((r) {
                  final stColor = PmRegistrationStatus.color(r.registrationStatus);
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: () async {
                      await SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PmCustomerDetailMobileScreen(
                            registration: r,
                            portalSettings: _pmPortalSettings,
                            branches: _pmBranches,
                            villages: _pmVillages,
                            staffList: _pmStaffList,
                            canEdit: true,
                            canManageOfficialStatus: false,
                            isSalesPerson: true,
                          ),
                        ),
                        cooldownKey: 'sp_lead_${r.id}',
                      );
                      _loadSalesPersonLeads();
                    },
                    title: Text(
                      '${r.customerName} (${r.consumerNo})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: Text(
                      '${r.villageName} • ${r.systemCapacity} • ${r.paymentType} • Docs: ${r.documentCompletionStatus}'
                      '${(r.remarks != null && r.remarks!.isNotEmpty) ? '\nOffice/Lead Remarks: ${r.remarks}' : ''}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: stColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        r.registrationStatus,
                        style: TextStyle(color: stColor, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  );
                }),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      await SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PmSuryaGharMobileScreen(
                            userRole: (_userProfile?['role'] as String?) ?? 'sales',
                            userProfile: _userProfile,
                            isSalesPerson: true,
                            salesPersonId: _currentProfileId,
                            salesPersonName: _userProfile?['full_name']?.toString(),
                          ),
                        ),
                        cooldownKey: 'sp_all_leads',
                      );
                      _loadSalesPersonLeads();
                    },
                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                    label: Text('Open PM Surya Ghar Portal (${myLeads.length})'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _salesMiniChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Future<void> _handleSignOut() async {
    await PushNotificationService.deactivateOnLogout();
    await SupabaseService.signOut();
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MobileLoginScreen()),
      );
    }
  }

  DateTime? _lastBackPressTime;

  Future<void> _showExitDialog() async {
    final shouldExit = await BackNavigationHelper.showExitAppDialog(
      context,
      title: 'Exit App?',
      message: 'Do you want to exit SIYA ONE?',
      cancelLabel: 'Cancel',
      exitLabel: 'Exit',
    );
    if (shouldExit) SystemNavigator.pop();
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () {
              Navigator.of(ctx).pop();
              _handleSignOut();
            },
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  bool _canAccessModule(String module) {
    // Fail closed while profile is unloaded or missing
    if (_userProfile == null) return false;
    final role = (_userProfile?['role'] as String? ?? '').trim().toLowerCase();
    if (role == 'admin' || role == 'super_admin' || role == 'owner') return true;
    final permissions = _userProfile?['permissions'];
    if (permissions != null && permissions is Map) {
      final modActions = permissions[module.toLowerCase()];
      return modActions is List && modActions.isNotEmpty;
    }
    final defaultPerms = UserRole.defaultPermissions(role);
    final roleActions = defaultPerms[module.toLowerCase()];
    return roleActions != null && roleActions.isNotEmpty;
  }

  String _getAppBarTitle() {
    const titles = ['SIYA ONE', 'Action Center', 'Customers', 'Search', 'Profile'];
    return titles[_currentIndex.clamp(0, titles.length - 1)];
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    if (_isSalesPerson) {
      return SalesPersonDashboardScreen(
        initialProfileForTesting: _userProfile,
        initialLeadsForTesting: widget.initialSalesLeadsForTesting,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_currentIndex == 3 && _searchBackController.handleBack()) {
          SafeNav.dismissKeyboard(context);
          return;
        }
        if (_currentIndex != 0) {
          SafeNav.dismissKeyboard(context);
          setState(() => _currentIndex = 0);
          return;
        }
        BackNavigationHelper.handleDoubleBackPress(
          context: context,
          lastBackPressTime: _lastBackPressTime,
          onTimeUpdated: (t) => _lastBackPressTime = t,
        );
      },
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 1,
          title: Text(_getAppBarTitle(), style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
          leading: IconButton(
            icon: const Icon(Icons.exit_to_app_rounded),
            tooltip: 'Exit App',
            onPressed: _showExitDialog,
          ),
          actions: [
            NotificationBellButton(
              userRole: (_userProfile?['role'] ?? 'staff').toString(),
              permissions: _userProfile?['permissions'] is Map
                  ? Map<String, dynamic>.from(_userProfile!['permissions'] as Map)
                  : null,
              preloadedUnreadCount: widget.initialProfileForTesting != null ? 0 : null,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: SyncStatusIndicator(compact: true),
            ),
            const SizedBox(width: 4),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: 'More options',
              onSelected: (value) {
                switch (value) {
                  case 'sync':
                    SafeNav.push(context, MaterialPageRoute(builder: (_) => const SyncCenterScreen()), cooldownKey: 'menu_sync');
                    break;
                  case 'settings':
                    SafeNav.push(context, MaterialPageRoute(builder: (_) => const MobileSettingsScreen()), cooldownKey: 'menu_settings');
                    break;
                  case 'signout':
                    _showLogoutDialog();
                    break;
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'sync', child: ListTile(leading: Icon(Icons.sync_rounded), title: Text('Sync Center'), dense: true, contentPadding: EdgeInsets.zero)),
                const PopupMenuItem(value: 'settings', child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('Settings'), dense: true, contentPadding: EdgeInsets.zero)),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'signout', child: ListTile(leading: Icon(Icons.logout, color: Colors.red), title: Text('Sign Out', style: TextStyle(color: Colors.red)), dense: true, contentPadding: EdgeInsets.zero)),
              ],
            ),
          ],
        ),
        body: _buildBody(),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentIndex,
          elevation: 0,
          onDestinationSelected: (idx) {
            setState(() => _currentIndex = idx);
            if (idx == 0) _loadSummary();
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.bolt_outlined), selectedIcon: Icon(Icons.bolt), label: 'Actions'),
            NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Customers'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_currentIndex) {
      case 0: return _buildHomeTab();
      case 1: return _canAccessModule('customer') ? const ActionCenterScreen() : _buildRestrictedView('Action Center');
      case 2: return _canAccessModule('customer') ? const ConsumerRecordsScreen() : _buildRestrictedView('Customers');
      case 3:
        return _canAccessModule('customer')
            ? SearchRecordsScreen(backController: _searchBackController)
            : _buildRestrictedView('Search');
      case 4: return const StaffProfileScreen();
      default: return _buildHomeTab();
    }
  }

  Widget _buildRestrictedView(String section) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline_rounded, size: 48, color: Colors.grey.shade500),
            const SizedBox(height: 12),
            Text(
              '$section Access Restricted',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Your current role does not have permission to view this section. Contact Administrator if needed.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeTab() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final name = (_userProfile?['full_name'] as String?)?.split(' ').first ?? 'there';

    return RefreshIndicator(
      onRefresh: _loadSummary,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 90),
        children: [
          // ── Hero greeting header ──────────────────────────────────────
          Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  cs.primary,
                  cs.primary.withValues(alpha: 0.82),
                  cs.primaryContainer.withValues(alpha: 0.9),
                ],
                stops: const [0.0, 0.6, 1.0],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Offline banner inside header when offline
                ValueListenableBuilder<SyncMode>(
                  valueListenable: ConnectivityService.modeNotifier,
                  builder: (context, mode, _) {
                    if (mode == SyncMode.online) return const SizedBox.shrink();
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            mode == SyncMode.offline ? Icons.cloud_off_rounded : Icons.warning_amber_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            mode == SyncMode.offline ? 'Offline mode' : 'Sync issue',
                            style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_greeting()}, $name 👋',
                            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$_selectedSiteType Dashboard · Operations',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        _selectedSiteType.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Segmented Toggle: [ Non-Subsidy ] [ Subsidy ] ─────────
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            if (_selectedSiteType != 'Non-Subsidy') {
                              setState(() => _selectedSiteType = 'Non-Subsidy');
                              _loadSummary();
                            }
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: _selectedSiteType == 'Non-Subsidy' ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: _selectedSiteType == 'Non-Subsidy'
                                  ? [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 4)]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.solar_power_rounded,
                                  size: 15,
                                  color: _selectedSiteType == 'Non-Subsidy' ? cs.primary : Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Non-Subsidy',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _selectedSiteType == 'Non-Subsidy' ? cs.primary : Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            if (_selectedSiteType != 'Subsidy') {
                              setState(() => _selectedSiteType = 'Subsidy');
                              _loadSummary();
                            }
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: _selectedSiteType == 'Subsidy' ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: _selectedSiteType == 'Subsidy'
                                  ? [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 4)]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.account_balance_rounded,
                                  size: 15,
                                  color: _selectedSiteType == 'Subsidy' ? cs.primary : Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Subsidy',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _selectedSiteType == 'Subsidy' ? cs.primary : Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Metric chips row
                if (_isLoadingSummary)
                  const SizedBox(
                    height: 4,
                    child: LinearProgressIndicator(
                      backgroundColor: Colors.transparent,
                      color: Colors.white,
                    ),
                  )
                else if (_summaryError != null)
                  InkWell(
                    onTap: _loadSummary,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.cloud_off_rounded, size: 16, color: Colors.white),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Could not refresh dashboard summary. Tap to Retry.',
                              style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Icon(Icons.refresh_rounded, size: 16, color: Colors.white),
                        ],
                      ),
                    ),
                  )
                else if (_summaryCounts != null)
                  Row(
                    children: [
                      _buildHeroMetric(
                        'Total Customers',
                        '${_summaryCounts!['total'] ?? 0}',
                        onTap: () => SafeNav.push(
                          context,
                          MaterialPageRoute(builder: (_) => ConsumerRecordsScreen(initialSiteType: _selectedSiteType)),
                          cooldownKey: 'hero_total',
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildHeroMetric(
                        'Completed Sites',
                        '${_summaryCounts!['completed_sites'] ?? 0}',
                        onTap: () => SafeNav.push(
                          context,
                          MaterialPageRoute(builder: (_) => ConsumerRecordsScreen(initialSiteType: _selectedSiteType, initialStatusFilter: 'Completed')),
                          cooldownKey: 'hero_completed',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          if (_isSalesPerson) _buildSalesPersonLeadSection(theme, cs),

          if (!_isSalesPerson &&
              (_canAccessModule('site_gps') ||
                  _canAccessModule('pm_inverter') ||
                  _canAccessModule('pm_surya_ghar') ||
                  (_userProfile?['role'] ??
                              SupabaseService.currentUser?.userMetadata?['role'] ??
                              '')
                          .toString()
                          .toLowerCase() ==
                      'admin' ||
                  (_userProfile?['role'] ??
                              SupabaseService.currentUser?.userMetadata?['role'] ??
                              '')
                          .toString()
                          .toLowerCase() ==
                      'super_admin' ||
                  (_userProfile?['role'] ??
                              SupabaseService.currentUser?.userMetadata?['role'] ??
                              '')
                          .toString()
                          .toLowerCase() ==
                      'owner')) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'DATA COLLECTOR & VILLAGES',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: const Color(0xFF0F766E).withValues(alpha: 0.35)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      if ((_userProfile?['role'] ??
                                      SupabaseService.currentUser?.userMetadata?['role'] ??
                                      '')
                                  .toString()
                                  .toLowerCase() ==
                              'admin' ||
                          (_userProfile?['role'] ??
                                      SupabaseService.currentUser?.userMetadata?['role'] ??
                                      '')
                                  .toString()
                                  .toLowerCase() ==
                              'super_admin' ||
                          (_userProfile?['role'] ??
                                      SupabaseService.currentUser?.userMetadata?['role'] ??
                                      '')
                                  .toString()
                                  .toLowerCase() ==
                              'owner') ...[
                        Expanded(
                          child: Material(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              onTap: () => SafeNav.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const AdminSalesLoginScreen(
                                    initialRoleFilter: 'inverter_data',
                                  ),
                                ),
                                cooldownKey: 'quick_collector_logins',
                              ),
                              borderRadius: BorderRadius.circular(10),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                child: Row(
                                  children: [
                                    Icon(Icons.fact_check_rounded, color: Color(0xFF0F766E), size: 20),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Data Collector Logins',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Material(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            onTap: () => SafeNav.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => AdminDataCollectorReportScreen(
                                  userRole: (_userProfile?['role'] as String?) ?? 'staff',
                                  userProfile: _userProfile,
                                ),
                              ),
                              cooldownKey: 'quick_collector_reports',
                            ),
                            borderRadius: BorderRadius.circular(10),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                              child: Row(
                                children: [
                                  Icon(Icons.pin_drop_rounded, color: Color(0xFF0284C7), size: 20),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Site Data & Villages',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),

          // ── Tasks Compact Card ───────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              '${_selectedSiteType.toUpperCase()} TASKS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Material(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: () => SafeNav.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MyTasksScreen(
                                showOnlyMine: false,
                                initialSiteType: _selectedSiteType,
                                initialTabIndex: 0,
                              ),
                            ),
                            cooldownKey: 'pending_tasks',
                          ),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                            child: Row(
                              children: [
                                const Icon(Icons.assignment_ind_rounded, color: Color(0xFF6366F1), size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${_summaryCounts?['pending_tasks'] ?? 0}',
                                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                                      ),
                                      const Text(
                                        'Pending Tasks',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Material(
                        color: const Color(0xFF059669).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: () => SafeNav.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MyTasksScreen(
                                showOnlyMine: false,
                                initialSiteType: _selectedSiteType,
                                initialTabIndex: 1,
                              ),
                            ),
                            cooldownKey: 'completed_tasks',
                          ),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                            child: Row(
                              children: [
                                const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF059669), size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${_summaryCounts?['completed_tasks'] ?? 0}',
                                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                                      ),
                                      const Text(
                                        'Completed Tasks',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          if (_canAccessModule('payment')) ...[
            const SizedBox(height: 18),

            // ── Payments Compact Card ────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '${_selectedSiteType.toUpperCase()} PAYMENTS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => SafeNav.push(context, MaterialPageRoute(builder: (_) => const PaymentDashboardScreen()), cooldownKey: 'pay_total'),
                              borderRadius: BorderRadius.circular(8),
                              child: _buildPaymentStat(
                                'Total Payment',
                                _formatCurrency(_summaryCounts?['total_payment'] ?? 0),
                                Icons.account_balance_wallet_outlined,
                                cs.primary,
                              ),
                            ),
                          ),
                          Container(width: 1, height: 36, color: cs.outlineVariant.withValues(alpha: 0.5)),
                          Expanded(
                            child: InkWell(
                              onTap: () => SafeNav.push(context, MaterialPageRoute(builder: (_) => const PaymentDashboardScreen()), cooldownKey: 'pay_paid'),
                              borderRadius: BorderRadius.circular(8),
                              child: _buildPaymentStat(
                                'Paid',
                                _formatCurrency(_summaryCounts?['paid_payment'] ?? 0),
                                Icons.check_circle_outline,
                                const Color(0xFF059669),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 18),
                      Material(
                        color: const Color(0xFFD97706).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          onTap: () => SafeNav.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ConsumerRecordsScreen(
                                initialSiteType: _selectedSiteType,
                                initialStatusFilter: 'Pending',
                              ),
                            ),
                            cooldownKey: 'pay_pending_dues',
                          ),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.pending_actions_rounded, color: Color(0xFFD97706), size: 18),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Pending: ${_formatCurrency(_summaryCounts?['pending_payment'] ?? 0)}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFFD97706)),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Text(
                                      '${_summaryCounts?['pending_payment_count'] ?? 0} Dues',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFD97706)),
                                    ),
                                    const Icon(Icons.chevron_right, size: 16, color: Color(0xFFD97706)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),

          // ── Quick modules ─────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'MODULES',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
              ),
              child: Column(
                children: [
                  if (_canAccessModule('pm_surya_ghar')) ...[
                    _buildModuleTile(
                      icon: Icons.wb_sunny_rounded,
                      iconColor: const Color(0xFFF57C00),
                      title: 'PM Surya Ghar Registration',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PmSuryaGharMobileScreen(
                            userRole: (_userProfile?['role'] as String?) ?? 'staff',
                            userProfile: _userProfile,
                            isSalesPerson: _isSalesPerson,
                            salesPersonId: _currentProfileId,
                            salesPersonName: _userProfile?['full_name']?.toString(),
                          ),
                        ),
                        cooldownKey: 'mod_pm_surya_ghar',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                  ],
                  if (!_isSalesPerson &&
                      (_canAccessModule('pm_inverter') ||
                          _canAccessModule('pm_surya_ghar') ||
                          _canAccessModule('installation'))) ...[
                    _buildModuleTile(
                      icon: Icons.bolt_rounded,
                      iconColor: const Color(0xFF0F766E),
                      title: 'PM Surya Ghar Inverter Data',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PmInverterUploadScreen(
                            userRole: (_userProfile?['role'] as String?) ?? 'staff',
                            userProfile: _userProfile,
                          ),
                        ),
                        cooldownKey: 'mod_pm_inverter',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                  ],
                  if (_canAccessModule('leads'))
                    _buildModuleTile(
                      icon: Icons.leaderboard_rounded,
                      iconColor: const Color(0xFF3B82F6),
                      title: 'Leads & Prospects',
                      onTap: () => SafeNav.push(context, MaterialPageRoute(builder: (_) => const MobileLeadsScreen()), cooldownKey: 'mod_leads'),
                    ),
                  if (_canAccessModule('leads'))
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                  if (_canAccessModule('followup') || _canAccessModule('customer')) ...[
                    _buildModuleTile(
                      icon: Icons.assignment_ind_rounded,
                      iconColor: const Color(0xFF6366F1),
                      title: 'Central Task Manager ($_selectedSiteType)',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MyTasksScreen(
                            showOnlyMine: false,
                            initialSiteType: _selectedSiteType,
                          ),
                        ),
                        cooldownKey: 'mod_my_tasks',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.description_outlined,
                      iconColor: const Color(0xFF0284C7),
                      title: 'Document Tasks',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const TasksListScreen()),
                        cooldownKey: 'mod_doc_tasks',
                      ),
                    ),
                  ],
                  if (_canAccessModule('payment')) ...[
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.currency_rupee_rounded,
                      iconColor: cs.primary,
                      title: 'Payments',
                      onTap: () => SafeNav.push(context, MaterialPageRoute(builder: (_) => const PaymentDashboardScreen()), cooldownKey: 'mod_payments'),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.bar_chart_rounded,
                      iconColor: const Color(0xFF7C3AED),
                      title: 'Payment Reports & Analytics',
                      onTap: () => SafeNav.push(context, MaterialPageRoute(builder: (_) => const PaymentReportsScreen()), cooldownKey: 'mod_pay_reports'),
                    ),
                  ],
                  if ((_userProfile?['role'] ??
                                  SupabaseService.currentUser?.userMetadata?['role'] ??
                                  '')
                              .toString()
                              .toLowerCase() ==
                          'admin' ||
                      (_userProfile?['role'] ??
                                  SupabaseService.currentUser?.userMetadata?['role'] ??
                                  '')
                              .toString()
                              .toLowerCase() ==
                          'super_admin' ||
                      (_userProfile?['role'] ??
                                  SupabaseService.currentUser?.userMetadata?['role'] ??
                                  '')
                              .toString()
                              .toLowerCase() ==
                          'owner') ...[
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.badge_outlined,
                      iconColor: const Color(0xFF0D9488),
                      title: 'Sales & Staff Logins (ID & Password)',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminSalesLoginScreen()),
                        cooldownKey: 'mod_admin_sales_login',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.fact_check_rounded,
                      iconColor: const Color(0xFF0F766E),
                      title: 'Data Collector Logins & Permissions',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminSalesLoginScreen(
                            initialRoleFilter: 'inverter_data',
                          ),
                        ),
                        cooldownKey: 'mod_admin_collector_login',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.pin_drop_rounded,
                      iconColor: const Color(0xFF0284C7),
                      title: 'Data Collector & Village Reports',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminDataCollectorReportScreen(),
                        ),
                        cooldownKey: 'mod_admin_collector_reports',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.admin_panel_settings_outlined,
                      iconColor: const Color(0xFF0D2B6F),
                      title: 'Sub-Vendor Admin Hub (All 6 Entries)',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminSubVendorHubScreen()),
                        cooldownKey: 'mod_admin_sv_hub',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.local_shipping_outlined,
                      iconColor: const Color(0xFF0D2B6F),
                      title: '1. Material Outward Entry',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminMaterialOutwardScreen()),
                        cooldownKey: 'mod_admin_sv_outward',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.assignment_return_outlined,
                      iconColor: const Color(0xFF047857),
                      title: '2. Material Received / Return Entry',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminMaterialReceiptReturnScreen()),
                        cooldownKey: 'mod_admin_sv_return',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.payments_outlined,
                      iconColor: const Color(0xFF0284C7),
                      title: '3. Customer Payment Entry',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminCustomerPaymentEntryScreen()),
                        cooldownKey: 'mod_admin_sv_cust_pay',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.account_balance_wallet_outlined,
                      iconColor: const Color(0xFF7C3AED),
                      title: '4. Sub-Vendor Payment Entry',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminVendorPayoutEntryScreen()),
                        cooldownKey: 'mod_admin_sv_payout',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.home_work_outlined,
                      iconColor: const Color(0xFFD97706),
                      title: '5. Site Assignment Entry',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminSiteAssignmentEntryScreen()),
                        cooldownKey: 'mod_admin_sv_assign',
                      ),
                    ),
                    Divider(height: 1, indent: 58, endIndent: 16, color: cs.outlineVariant.withValues(alpha: 0.5)),
                    _buildModuleTile(
                      icon: Icons.savings_outlined,
                      iconColor: const Color(0xFF0F766E),
                      title: '6. Advance / Deposit Entry',
                      onTap: () => SafeNav.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminAdvanceDepositEntryScreen()),
                        cooldownKey: 'mod_admin_sv_advance',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // ── Today's work grid ─────────────────────────────────────────
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              '${_selectedSiteType.toUpperCase()} STAGES',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _selectedSiteType == 'Subsidy'
                  ? [
                      _buildWorkTile(Icons.fact_check_rounded, 'Feasibility', const Color(0xFF2563EB), () => _openStage('Pending Feasibility')),
                      _buildWorkTile(Icons.draw_rounded, 'Agreement', const Color(0xFF0284C7), () => _openStage('Agreement Pending')),
                      _buildWorkTile(Icons.construction_rounded, 'Installation', const Color(0xFF0F766E), () => _openStage('Installation Pending')),
                      _buildWorkTile(Icons.electric_meter_rounded, 'RTS', const Color(0xFF7C3AED), () => _openStage('RTS Pending')),
                      _buildWorkTile(Icons.currency_rupee_rounded, 'Subsidy', const Color(0xFF059669), () => _openStage('Subsidy Pending')),
                    ]
                  : [
                      _buildWorkTile(Icons.draw_rounded, 'Agreement', const Color(0xFF2563EB), () => _openStage('Agreement Pending')),
                      _buildWorkTile(Icons.construction_rounded, 'Installation', const Color(0xFF059669), () => _openStage('Installation Pending')),
                      _buildWorkTile(Icons.electric_meter_rounded, 'RTS', const Color(0xFF7C3AED), () => _openStage('RTS Pending')),
                      _buildWorkTile(Icons.task_alt_rounded, 'Completed', const Color(0xFF059669), () => _openStage('Completed')),
                    ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  String _formatCurrency(num value) {
    if (value >= 10000000) {
      return '₹${(value / 10000000).toStringAsFixed(2)} Cr';
    } else if (value >= 100000) {
      return '₹${(value / 100000).toStringAsFixed(2)} L';
    } else if (value >= 1000) {
      return '₹${(value / 1000).toStringAsFixed(1)} k';
    }
    return '₹${value.toStringAsFixed(0)}';
  }

  Widget _buildPaymentStat(String label, String value, IconData icon, Color color) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                label,
                style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _openStage(String stage) {
    SafeNav.push(
      context,
      MaterialPageRoute(builder: (_) => ActionCenterScreen(initialStageFilter: stage)),
      cooldownKey: 'stage_$stage',
    );
  }

  Widget _buildHeroMetric(String label, String value, {VoidCallback? onTap}) {
    final content = Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );

    return Expanded(
      child: onTap != null
          ? Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(10),
                child: content,
              ),
            )
          : content,
    );
  }

  Widget _buildAttentionSection(ThemeData theme) {
    final cs = theme.colorScheme;
    final ins = _operationalInsights!;

    final items = <_Chip>[];
    if (ins.stalledCount > 0) {
      items.add(_Chip('${ins.stalledCount} Stalled', Icons.timer_outlined, cs.error, () {
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => SearchRecordsScreen(initialFilter: 'Stalled (>10d)', initialRecords: ins.stalledRecords),
        ));
      }));
    }
    if (ins.paymentActionCount > 0) {
      items.add(_Chip('${ins.paymentActionCount} Payments', Icons.payments_outlined, cs.primary, () {
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => SearchRecordsScreen(initialFilter: 'Pending Payment', initialRecords: ins.paymentOpportunityRecords),
        ));
      }));
    }
    if (ins.loanAttentionCount > 0) {
      items.add(_Chip('${ins.loanAttentionCount} Loans', Icons.account_balance_outlined, cs.secondary, () {
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => SearchRecordsScreen(initialFilter: 'Loan Attention', initialRecords: ins.loanAttentionRecords),
        ));
      }));
    }
    if (ins.followupDueCount > 0) {
      items.add(_Chip('${ins.followupDueCount} Follow-ups', Icons.phone_callback_rounded, cs.tertiary, () {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const ActionCenterScreen()));
      }));
    }

    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Row(
              children: [
                Icon(Icons.radar_rounded, size: 14, color: cs.onSurfaceVariant),
                const SizedBox(width: 5),
                Text(
                  'NEEDS ATTENTION',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: items.map((chip) => _buildAttentionChip(chip)).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAttentionChip(_Chip chip) {
    return InkWell(
      onTap: chip.onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: chip.color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: chip.color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(chip.icon, size: 13, color: chip.color),
            const SizedBox(width: 5),
            Text(chip.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: chip.color)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 13, color: chip.color.withValues(alpha: 0.7)),
          ],
        ),
      ),
    );
  }

  Widget _buildModuleTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return ListTile(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 19),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, letterSpacing: -0.1)),
      trailing: trailing ?? Icon(Icons.chevron_right, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildWorkTile(IconData icon, String label, Color color, VoidCallback onTap) {
    final width = (MediaQuery.of(context).size.width - 40) / 2;
    return SizedBox(
      width: width,
      child: Material(
        color: color.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color.withValues(alpha: 0.2)),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 16, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: color),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  _Chip(this.label, this.icon, this.color, this.onTap);
}
