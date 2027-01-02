import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/admin_sub_vendor_service.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';

/// Admin-only screen on Android to create & manage Sales Person, Data Collector,
/// and Staff Login IDs, Passwords, Permissions, Branches, and Active Status.
class AdminSalesLoginScreen extends StatefulWidget {
  final String? roleOverrideForTest;
  final List<Map<String, dynamic>>? initialUsersForTesting;
  final String initialRoleFilter;

  const AdminSalesLoginScreen({
    super.key,
    this.roleOverrideForTest,
    this.initialUsersForTesting,
    this.initialRoleFilter = 'sales',
  });

  @override
  State<AdminSalesLoginScreen> createState() => _AdminSalesLoginScreenState();
}

class _AdminSalesLoginScreenState extends State<AdminSalesLoginScreen> {
  static const Color _deepBlue = Color(0xFF0D2B6F);
  static const Color _emerald = Color(0xFF059669);

  bool _checkingAuth = true;
  bool _isLoading = false;
  String? _authError;
  String? _loadError;

  List<Map<String, dynamic>> _users = [];
  List<PmBranch> _branches = [];
  List<PmVillage> _villages = [];
  List<DataCollectorVillageAccess> _villageAccess = [];
  String _roleFilter = 'sales'; // 'sales', 'inverter_data', 'all'
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _roleFilter = widget.initialRoleFilter;
    _initScreen();
  }

  @override
  void didUpdateWidget(covariant AdminSalesLoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roleOverrideForTest != widget.roleOverrideForTest ||
        oldWidget.initialUsersForTesting != widget.initialUsersForTesting) {
      setState(() {
        _checkingAuth = true;
        _authError = null;
        _loadError = null;
      });
      _initScreen();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initScreen() async {
    try {
      await AdminSubVendorService.requireAdminRole(
        explicitRole: widget.roleOverrideForTest,
      );
      if (!mounted) return;
      setState(() => _checkingAuth = false);
      if (widget.initialUsersForTesting != null) {
        setState(() {
          _users = List<Map<String, dynamic>>.from(widget.initialUsersForTesting!);
          _isLoading = false;
        });
        return;
      }
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingAuth = false;
        _authError = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final profilesFuture = SupabaseService.client
          .from('profiles')
          .select('*')
          .order('created_at', ascending: false);
      final dcRepo = DataCollectorRepository(SupabaseService.client);
      final branchesFuture = MobilePmSuryaGharService.repo
          .fetchBranches(activeOnly: true)
          .catchError((_) => <PmBranch>[]);
      final villagesFuture =
          dcRepo.fetchVillages(activeOnly: true).catchError((_) => <PmVillage>[]);
      final accessFuture =
          dcRepo.fetchAllVillageAccess().catchError((_) => <DataCollectorVillageAccess>[]);

      final res = await Future.wait<dynamic>([
        profilesFuture,
        branchesFuture,
        villagesFuture,
        accessFuture,
      ]);
      if (!mounted) return;
      final rawProfiles = (res[0] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final branches = res[1] as List<PmBranch>;
      final villages = res[2] as List<PmVillage>;
      final access = res[3] as List<DataCollectorVillageAccess>;
      setState(() {
        _users = rawProfiles;
        _branches = branches;
        _villages = villages;
        _villageAccess = access;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  List<Map<String, dynamic>> get _filteredUsers {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _users.where((u) {
      final role = (u['role'] ?? '').toString().toLowerCase();
      if (_roleFilter == 'sales' && role != 'sales' && role != 'sales_person') {
        return false;
      }
      if (_roleFilter == 'inverter_data' && !UserRole.isInverterCollector(role)) {
        return false;
      }
      if (q.isNotEmpty) {
        final name = (u['full_name'] ?? '').toString().toLowerCase();
        final empId = (u['employee_id'] ?? '').toString().toLowerCase();
        final mobile = (u['mobile'] ?? '').toString().toLowerCase();
        final email = (u['email'] ?? '').toString().toLowerCase();
        if (!name.contains(q) &&
            !empId.contains(q) &&
            !mobile.contains(q) &&
            !email.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Future<void> _openAddUserDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final loginIdCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String selectedRole =
        _roleFilter == 'inverter_data' ? 'inverter_data' : 'sales';
    bool obscurePassword = true;
    bool saving = false;
    String? dialogError;
    final selectedBranchIds = <String>{};
    final selectedVillageIds = <String>{};
    final collectorPermissions = <String, List<String>>{
      for (final m in UserRole.dataCollectorModules)
        m.key: ['view', 'create', 'edit'],
    };

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Container(
          padding: EdgeInsets.only(
            left: 18,
            right: 18,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 18,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFE0F2FE),
                        child: Icon(Icons.badge_outlined, color: _deepBlue),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              UserRole.isInverterCollector(selectedRole)
                                  ? 'Add Data Collector Login'
                                  : 'Add Sales Login & Password',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              UserRole.isInverterCollector(selectedRole)
                                  ? 'Create Data Collector Login ID, Password & collection permissions.'
                                  : 'Create Login ID & Password for SIYA ONE mobile & web.',
                              style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: saving ? null : () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (dialogError != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Text(
                        dialogError!,
                        style: const TextStyle(color: Colors.red, fontSize: 12.5),
                      ),
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(
                      labelText: 'Login Role *',
                      prefixIcon: Icon(Icons.shield_outlined),
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'sales', child: Text('Sales Person')),
                      DropdownMenuItem(value: 'inverter_data', child: Text('Data Collector (GPS & Inverter)')),
                      DropdownMenuItem(value: 'office_staff', child: Text('Office Staff')),
                      DropdownMenuItem(value: 'loan_staff', child: Text('Loan Staff')),
                      DropdownMenuItem(value: 'installation_staff', child: Text('Installation Staff')),
                    ],
                    onChanged: saving
                        ? null
                        : (v) {
                            if (v != null) setS(() => selectedRole = v);
                          },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Full Name *',
                      hintText: 'e.g. Rahul Patil',
                      prefixIcon: Icon(Icons.person_outline),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Full Name is required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: mobileCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Mobile Number *',
                      hintText: '10 digit mobile number',
                      prefixIcon: Icon(Icons.phone_outlined),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                      if (digits.length < 10) return 'Enter 10-digit mobile number';
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: loginIdCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Sales Login ID *',
                      hintText: 'e.g. SALES-01',
                      prefixIcon: Icon(Icons.badge_outlined),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().length < 3)
                        ? 'Login ID is required (min 3 chars)'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email (Optional)',
                      hintText: 'Auto-created from Login ID if left blank',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: passwordCtrl,
                    obscureText: obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password *',
                      hintText: 'Min 6 chars (e.g. Siya@1234)',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Auto-fill password',
                            icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                            onPressed: () {
                              final digits = mobileCtrl.text.replaceAll(RegExp(r'\D'), '');
                              final suffix = digits.length >= 4
                                  ? digits.substring(digits.length - 4)
                                  : '2026';
                              setS(() {
                                passwordCtrl.text = 'Siya@$suffix';
                                obscurePassword = false;
                              });
                            },
                          ),
                          IconButton(
                            tooltip: obscurePassword ? 'Show' : 'Hide',
                            icon: Icon(
                              obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            onPressed: () => setS(() => obscurePassword = !obscurePassword),
                          ),
                        ],
                      ),
                    ),
                    validator: (v) => (v == null || v.trim().length < 6)
                        ? 'Password must be at least 6 characters'
                        : null,
                  ),
                  if (UserRole.isInverterCollector(selectedRole)) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDFA),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF0F766E).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.security_rounded, size: 16, color: Color(0xFF0F766E)),
                              SizedBox(width: 6),
                              Text(
                                'Data Collector Module Permissions',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ...UserRole.dataCollectorModules.map((mod) {
                            final list = collectorPermissions[mod.key] ?? const <String>[];
                            final canView = list.isNotEmpty;
                            final canEdit = list.contains('create') || list.contains('edit');
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mod.title,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      FilterChip(
                                        selected: canView,
                                        label: const Text('View', style: TextStyle(fontSize: 11)),
                                        visualDensity: VisualDensity.compact,
                                        onSelected: saving
                                            ? null
                                            : (v) => setS(() {
                                                  if (v) {
                                                    collectorPermissions[mod.key] = canEdit
                                                        ? ['view', 'create', 'edit']
                                                        : ['view'];
                                                  } else {
                                                    collectorPermissions.remove(mod.key);
                                                  }
                                                }),
                                      ),
                                      FilterChip(
                                        selected: canEdit,
                                        label: const Text('Capture / Edit', style: TextStyle(fontSize: 11)),
                                        visualDensity: VisualDensity.compact,
                                        onSelected: saving
                                            ? null
                                            : (v) => setS(() {
                                                  if (v) {
                                                    collectorPermissions[mod.key] = [
                                                      'view',
                                                      'create',
                                                      'edit',
                                                    ];
                                                  } else if (canView) {
                                                    collectorPermissions[mod.key] = ['view'];
                                                  }
                                                }),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }),
                          if (_villages.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Text(
                              'Assign Villages (Data Collector Access)',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _villages.map((v) {
                                final sel = selectedVillageIds.contains(v.id);
                                return FilterChip(
                                  selected: sel,
                                  label: Text(v.name, style: const TextStyle(fontSize: 12)),
                                  visualDensity: VisualDensity.compact,
                                  onSelected: saving
                                      ? null
                                      : (val) => setS(() {
                                            if (val) {
                                              selectedVillageIds.add(v.id);
                                            } else {
                                              selectedVillageIds.remove(v.id);
                                            }
                                          }),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (_branches.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Assign Branches (PM Surya Ghar)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _branches.map((b) {
                        final selected = selectedBranchIds.contains(b.id);
                        return FilterChip(
                          selected: selected,
                          label: Text(b.name, style: const TextStyle(fontSize: 12)),
                          onSelected: saving
                              ? null
                              : (val) => setS(() {
                                    if (val) {
                                      selectedBranchIds.add(b.id);
                                    } else {
                                      selectedBranchIds.remove(b.id);
                                    }
                                  }),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            setS(() {
                              saving = true;
                              dialogError = null;
                            });
                            final loginId = loginIdCtrl.text.trim();
                            final rawEmail = emailCtrl.text.trim();
                            final effectiveEmail = rawEmail.isNotEmpty
                                ? rawEmail
                                : '${loginId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '').toLowerCase()}@staff.siyasolar.com';
                            final pwd = passwordCtrl.text.trim();
                            try {
                              final createdUid = await SupabaseService.client.rpc(
                                'admin_create_staff_user',
                                params: {
                                  'p_email': effectiveEmail,
                                  'p_password': pwd,
                                  'p_full_name': nameCtrl.text.trim(),
                                  'p_mobile': mobileCtrl.text.trim(),
                                  'p_role': selectedRole,
                                  'p_employee_id': loginId,
                                  'p_department': selectedRole == 'sales'
                                      ? 'Sales & Marketing'
                                      : (UserRole.isInverterCollector(selectedRole)
                                          ? 'Technical & Installation'
                                          : 'General Operations'),
                                  'p_status': 'Active',
                                  'p_permissions': UserRole.isInverterCollector(selectedRole)
                                      ? collectorPermissions
                                      : UserRole.defaultPermissions(selectedRole),
                                  'p_remarks': 'Created via SIYA ONE Android App',
                                },
                              );
                              final uidStr = createdUid?.toString() ?? '';
                              if (uidStr.isNotEmpty && selectedBranchIds.isNotEmpty) {
                                try {
                                  await MobilePmSuryaGharService.repo.setStaffBranches(
                                    userId: uidStr,
                                    branchIds: selectedBranchIds.toList(),
                                  );
                                } catch (_) {}
                              }
                              if (uidStr.isNotEmpty &&
                                  UserRole.isInverterCollector(selectedRole)) {
                                try {
                                  await DataCollectorRepository(SupabaseService.client)
                                      .setCollectorVillages(
                                    userId: uidStr,
                                    villageIds: selectedVillageIds.toList(),
                                  );
                                } catch (_) {}
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                              await _loadData();
                              if (mounted) {
                                await _showCredentialsDialog(
                                  name: nameCtrl.text.trim(),
                                  loginId: loginId,
                                  mobile: mobileCtrl.text.trim(),
                                  email: effectiveEmail,
                                  password: pwd,
                                );
                              }
                            } catch (e) {
                              setS(() {
                                saving = false;
                                dialogError = e.toString().replaceAll('Exception: ', '');
                              });
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: _emerald,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(saving ? 'Creating Login...' : 'Create Login & Password'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showCredentialsDialog({
    required String name,
    required String loginId,
    required String mobile,
    required String email,
    required String password,
  }) async {
    final msg = '''SIYA ONE — Sales Login Credentials
Name: $name
Login ID: $loginId
Mobile: $mobile
Email: $email
Password: $password''';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: _emerald),
            SizedBox(width: 8),
            Expanded(child: Text('Login Credentials Created')),
          ],
        ),
        content: SelectableText(
          msg,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.5),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: msg));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Credentials copied!'), backgroundColor: _emerald),
                );
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _openResetPasswordDialog(Map<String, dynamic> user) async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscure = true;
    bool saving = false;
    String? err;
    final userName = (user['full_name'] ?? user['employee_id'] ?? user['email'] ?? 'User').toString();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Reset Password: $userName'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              TextField(
                controller: passCtrl,
                obscureText: obscure,
                decoration: InputDecoration(
                  labelText: 'New Password (min 6 chars) *',
                  prefixIcon: const Icon(Icons.lock_outline),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setS(() => obscure = !obscure),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: obscure,
                decoration: const InputDecoration(
                  labelText: 'Confirm Password *',
                  prefixIcon: Icon(Icons.lock_reset),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final p1 = passCtrl.text.trim();
                      final p2 = confirmCtrl.text.trim();
                      if (p1.length < 6) {
                        setS(() => err = 'Password must be at least 6 characters.');
                        return;
                      }
                      if (p1 != p2) {
                        setS(() => err = 'Passwords do not match.');
                        return;
                      }
                      setS(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await SupabaseService.client.rpc(
                          'admin_set_user_password',
                          params: {
                            'p_target_user_id': user['id'].toString(),
                            'p_new_password': p1,
                          },
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Password updated for $userName.'),
                              backgroundColor: _emerald,
                            ),
                          );
                        }
                      } catch (e) {
                        setS(() {
                          saving = false;
                          err = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: const Text('Update Password'),
            ),
          ],
        ),
      ),
    );
    passCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _openAssignVillagesDialog(Map<String, dynamic> user) async {
    final userId = user['id']?.toString() ?? '';
    final userName = (user['full_name'] ?? user['employee_id'] ?? 'Collector').toString();
    final selectedIds = _villageAccess
        .where((a) => a.userId == userId)
        .map((a) => a.villageId)
        .toSet();
    bool saving = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Assign Villages: $userName', style: const TextStyle(fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                if (_villages.isEmpty)
                  const Text('No active villages configured yet.')
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _villages.map((v) {
                      final sel = selectedIds.contains(v.id);
                      return FilterChip(
                        selected: sel,
                        label: Text(v.name),
                        onSelected: saving
                            ? null
                            : (val) => setS(() {
                                  if (val) {
                                    selectedIds.add(v.id);
                                  } else {
                                    selectedIds.remove(v.id);
                                  }
                                }),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setS(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await DataCollectorRepository(SupabaseService.client)
                            .setCollectorVillages(
                          userId: userId,
                          villageIds: selectedIds.toList(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadData();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Assigned ${selectedIds.length} village(s) to $userName.'),
                              backgroundColor: _emerald,
                            ),
                          );
                        }
                      } catch (e) {
                        setS(() {
                          saving = false;
                          err = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Villages'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditPermissionsDialog(Map<String, dynamic> user) async {
    final userName = (user['full_name'] ?? user['employee_id'] ?? user['email'] ?? 'User').toString();
    final role = (user['role'] ?? 'staff').toString();
    final rawPerms = user['permissions'];
    final Map<String, List<String>> nextPerms = {};
    if (rawPerms is Map) {
      rawPerms.forEach((k, v) {
        if (v is List) {
          nextPerms[k.toString().toLowerCase()] =
              v.map((e) => e.toString().toLowerCase()).toList();
        }
      });
    }
    bool saving = false;
    String? err;

    final modulesToShow = UserRole.isInverterCollector(role)
        ? UserRole.dataCollectorModules
        : <({String key, String title, String subtitle})>[
            ...UserRole.dataCollectorModules,
            const (
              key: 'pm_surya_ghar',
              title: 'PM Surya Ghar Portal',
              subtitle: 'Manage registration & documents',
            ),
            const (
              key: 'customer',
              title: 'Customers',
              subtitle: 'View and update customer records',
            ),
          ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Permissions: $userName', style: const TextStyle(fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Role: ${UserRole.displayName(role)}',
                  style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                ),
                const SizedBox(height: 10),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                ...modulesToShow.map((mod) {
                  final list = nextPerms[mod.key] ?? const <String>[];
                  final canView = list.isNotEmpty;
                  final canEdit = list.contains('create') ||
                      list.contains('edit') ||
                      list.contains('update') ||
                      list.contains('*');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(mod.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        Text(mod.subtitle, style: const TextStyle(fontSize: 11, color: Colors.black54)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilterChip(
                              selected: canView,
                              label: const Text('View'),
                              visualDensity: VisualDensity.compact,
                              onSelected: saving
                                  ? null
                                  : (v) => setS(() {
                                        if (v) {
                                          nextPerms[mod.key] =
                                              canEdit ? ['view', 'create', 'edit'] : ['view'];
                                        } else {
                                          nextPerms.remove(mod.key);
                                        }
                                      }),
                            ),
                            FilterChip(
                              selected: canEdit,
                              label: const Text('Capture / Edit'),
                              visualDensity: VisualDensity.compact,
                              onSelected: saving
                                  ? null
                                  : (v) => setS(() {
                                        if (v) {
                                          nextPerms[mod.key] = ['view', 'create', 'edit'];
                                        } else if (canView) {
                                          nextPerms[mod.key] = ['view'];
                                        }
                                      }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setS(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await SupabaseService.client
                            .from('profiles')
                            .update({
                              'permissions': nextPerms,
                              'updated_at': DateTime.now().toIso8601String(),
                            })
                            .eq('id', user['id'].toString());
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadData();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Permissions saved for $userName.'),
                              backgroundColor: _emerald,
                            ),
                          );
                        }
                      } catch (e) {
                        setS(() {
                          saving = false;
                          err = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Permissions'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleActive(Map<String, dynamic> user, bool nextActive) async {
    try {
      await SupabaseService.client
          .from('profiles')
          .update({
            'is_active': nextActive,
            'status': nextActive ? 'Active' : 'Inactive',
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', user['id'].toString());
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update status: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingAuth) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_authError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sales & Staff Logins')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_authError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
          ),
        ),
      );
    }

    final filtered = _filteredUsers;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: _deepBlue,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sales & Staff Logins', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text('SIYA ONE — Login IDs & Passwords', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadData,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _roleFilter == 'inverter_data' ? const Color(0xFF0F766E) : _emerald,
        foregroundColor: Colors.white,
        onPressed: _openAddUserDialog,
        icon: Icon(
          _roleFilter == 'inverter_data' ? Icons.fact_check_rounded : Icons.person_add_alt_1_rounded,
        ),
        label: Text(
          _roleFilter == 'inverter_data' ? 'Add Data Collector' : 'Add Sales Login',
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search by Name, Login ID, or Mobile...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Sales Persons'),
                        selected: _roleFilter == 'sales',
                        onSelected: (_) => setState(() => _roleFilter = 'sales'),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Data Collector'),
                        selected: _roleFilter == 'inverter_data',
                        onSelected: (_) => setState(() => _roleFilter = 'inverter_data'),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('All Users'),
                        selected: _roleFilter == 'all',
                        onSelected: (_) => setState(() => _roleFilter = 'all'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_loadError!, style: const TextStyle(color: Colors.red)),
                            const SizedBox(height: 8),
                            FilledButton(onPressed: _loadData, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              _roleFilter == 'inverter_data'
                                  ? 'No Data Collector logins found.\nTap "Add Data Collector" to create one.'
                                  : 'No Sales logins found.\nTap "Add Sales Login" to create one.',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final u = filtered[idx];
                              final name = (u['full_name'] ?? 'User').toString();
                              final loginId = (u['employee_id'] ?? '-').toString();
                              final mobile = (u['mobile'] ?? '-').toString();
                              final role = (u['role'] ?? 'staff').toString();
                              final isActive = u['is_active'] as bool? ?? true;
                              final isCollector = UserRole.isInverterCollector(role);
                              final rawPerms = u['permissions'];
                              final permsMap = rawPerms is Map<String, dynamic>
                                  ? rawPerms
                                  : (rawPerms is Map ? Map<String, dynamic>.from(rawPerms) : null);
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              name,
                                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                                            ),
                                          ),
                                          Chip(
                                            label: Text(
                                              UserRole.displayName(role),
                                              style: const TextStyle(fontSize: 10.5),
                                            ),
                                            visualDensity: VisualDensity.compact,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Login ID: $loginId  •  Mob: $mobile',
                                        style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                                      ),
                                      if (isCollector) ...[
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: UserRole.dataCollectorModules.map((mod) {
                                            final canView = UserRole.hasDataCollectorModuleAccess(
                                              permsMap,
                                              mod.key,
                                            );
                                            final canEdit = UserRole.hasDataCollectorModuleAccess(
                                              permsMap,
                                              mod.key,
                                              requireEdit: true,
                                            );
                                            final statusLabel = !canView
                                                ? 'Off'
                                                : (canEdit ? 'View & Edit' : 'View Only');
                                            return Chip(
                                              visualDensity: VisualDensity.compact,
                                              backgroundColor: canEdit
                                                  ? const Color(0xFFD1FAE5)
                                                  : (canView
                                                      ? const Color(0xFFE0F2FE)
                                                      : Colors.grey.shade200),
                                              label: Text(
                                                '${mod.title}: $statusLabel',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: canEdit
                                                      ? const Color(0xFF065F46)
                                                      : (canView
                                                          ? const Color(0xFF075985)
                                                          : Colors.black54),
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                        const SizedBox(height: 4),
                                        Builder(builder: (_) {
                                          final uid = u['id']?.toString() ?? '';
                                          final vIds = _villageAccess
                                              .where((a) => a.userId == uid)
                                              .map((a) => a.villageId)
                                              .toSet();
                                          final names = _villages
                                              .where((v) => vIds.contains(v.id))
                                              .map((v) => v.name)
                                              .toList();
                                          return Text(
                                            'Villages: ${names.isEmpty ? "None assigned" : names.join(", ")}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: names.isEmpty
                                                  ? const Color(0xFFD97706)
                                                  : const Color(0xFF0F2D69),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          );
                                        }),
                                      ],
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                isActive ? 'Active' : 'Inactive',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: isActive ? _emerald : Colors.red,
                                                ),
                                              ),
                                              Switch.adaptive(
                                                value: isActive,
                                                onChanged: (v) => _toggleActive(u, v),
                                              ),
                                            ],
                                          ),
                                          if (isCollector)
                                            OutlinedButton.icon(
                                              onPressed: () => _openAssignVillagesDialog(u),
                                              icon: const Icon(Icons.location_city_rounded, size: 16),
                                              label: const Text('Assign Villages'),
                                            ),
                                          if (role.toLowerCase() != 'admin' &&
                                              role.toLowerCase() != 'super_admin' &&
                                              role.toLowerCase() != 'owner')
                                            OutlinedButton.icon(
                                              onPressed: () => _openEditPermissionsDialog(u),
                                              icon: const Icon(Icons.security_rounded, size: 16),
                                              label: const Text('Permissions'),
                                            ),
                                          OutlinedButton.icon(
                                            onPressed: () => _openResetPasswordDialog(u),
                                            icon: const Icon(Icons.password_rounded, size: 16),
                                            label: const Text('Reset Password'),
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
      ),
    );
  }
}
