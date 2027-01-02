import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:siya_shared/siya_shared.dart';
import '../models/user_profile.dart';
import '../models/app_module_permission.dart';
import '../services/pm_surya_ghar_service.dart';
import '../services/supabase_service.dart';
import '../services/user_management_service.dart';

class AddEditUserDialog extends StatefulWidget {
  final UserProfile? user;
  final String? initialRole;
  final String? initialDepartment;
  final VoidCallback onSaved;

  const AddEditUserDialog({
    super.key,
    this.user,
    this.initialRole,
    this.initialDepartment,
    required this.onSaved,
  });

  @override
  State<AddEditUserDialog> createState() => _AddEditUserDialogState();
}

class _AddEditUserDialogState extends State<AddEditUserDialog> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  late TabController _tabController;

  late TextEditingController _nameCtrl;
  late TextEditingController _mobileCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _employeeIdCtrl;
  late TextEditingController _departmentCtrl;
  late TextEditingController _remarksCtrl;
  late TextEditingController _tempPasswordCtrl;

  late String _selectedRole;
  late String _selectedStatus;
  late Map<String, List<String>> _permissions;
  List<PmBranch> _branches = [];
  Set<String> _selectedBranchIds = {};
  List<PmVillage> _villages = [];
  Set<String> _selectedVillageIds = {};
  bool _loadingBranches = false;
  bool _isSaving = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  final List<String> _departments = [
    'General Operations',
    'Sales & Marketing',
    'Loan & Finance',
    'Technical & Installation',
    'MSEDCL & RTS Liaison',
    'Subsidy & Compliance',
    'Accounts & Billing',
    'Customer Support',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    final u = widget.user;
    _nameCtrl = TextEditingController(text: u?.fullName ?? '');
    _mobileCtrl = TextEditingController(text: u?.mobile ?? '');
    _emailCtrl = TextEditingController(text: u?.email ?? '');
    _employeeIdCtrl = TextEditingController(text: u?.employeeId ?? '');
    _departmentCtrl = TextEditingController(text: u?.department ?? '');
    _remarksCtrl = TextEditingController(text: u?.remarks ?? '');
    _tempPasswordCtrl = TextEditingController();

    _selectedRole = u?.role ?? widget.initialRole ?? UserRole.officeStaff;
    _selectedStatus = u?.status ?? 'Active';
    if (u == null && _departmentCtrl.text.isEmpty) {
      if (widget.initialDepartment != null && widget.initialDepartment!.isNotEmpty) {
        _departmentCtrl.text = widget.initialDepartment!;
      } else if (_selectedRole.toLowerCase() == UserRole.sales) {
        _departmentCtrl.text = 'Sales & Marketing';
      } else if (UserRole.isInverterCollector(_selectedRole)) {
        _departmentCtrl.text = 'Technical & Installation';
      }
    }
    _permissions = u != null
        ? Map<String, List<String>>.from(u.permissions.map((k, v) => MapEntry(k, List<String>.from(v))))
        : UserRole.defaultPermissions(_selectedRole);
    _loadBranchAssignments();
  }

  Future<void> _loadBranchAssignments() async {
    setState(() => _loadingBranches = true);
    try {
      final dcRepo = DataCollectorRepository(SupabaseService.client);
      final futures = await Future.wait<dynamic>([
        PmSuryaGharService.repo.fetchBranches(activeOnly: true),
        dcRepo.fetchVillages(activeOnly: true).catchError((_) => <PmVillage>[]),
        if (widget.user != null)
          PmSuryaGharService.repo.fetchStaffBranchAccess(widget.user!.id)
        else
          Future.value(<PmStaffBranchAccess>[]),
        if (widget.user != null)
          dcRepo.fetchCollectorVillageAccess(widget.user!.id)
        else
          Future.value(<DataCollectorVillageAccess>[]),
      ]);
      final branches = futures[0] as List<PmBranch>;
      final villages = futures[1] as List<PmVillage>;
      final branchAccess = futures[2] as List<PmStaffBranchAccess>;
      final villageAccess = futures[3] as List<DataCollectorVillageAccess>;
      if (mounted) {
        setState(() {
          _branches = branches;
          _villages = villages;
          _selectedBranchIds = branchAccess.map((e) => e.branchId).toSet();
          _selectedVillageIds = villageAccess.map((e) => e.villageId).toSet();
          _loadingBranches = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingBranches = false);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _emailCtrl.dispose();
    _employeeIdCtrl.dispose();
    _departmentCtrl.dispose();
    _remarksCtrl.dispose();
    _tempPasswordCtrl.dispose();
    super.dispose();
  }

  void _onRoleChanged(String? newRole) {
    if (newRole == null) return;
    setState(() {
      _selectedRole = newRole;
      _permissions = UserRole.defaultPermissions(newRole);
      if (widget.user == null && newRole.toLowerCase() == UserRole.sales && _departmentCtrl.text.trim().isEmpty) {
        _departmentCtrl.text = 'Sales & Marketing';
      } else if (widget.user == null && UserRole.isInverterCollector(newRole) && _departmentCtrl.text.trim().isEmpty) {
        _departmentCtrl.text = 'Technical & Installation';
      }
    });
  }

  bool _hasPerm(String module, String action) {
    final list = _permissions[module.toLowerCase()];
    return list != null && list.contains(action.toLowerCase());
  }

  void _togglePerm(String module, String action, bool enable) {
    final m = module.toLowerCase();
    final a = action.toLowerCase();
    setState(() {
      final current = List<String>.from(_permissions[m] ?? []);
      if (enable) {
        if (!current.contains(a)) current.add(a);
      } else {
        current.remove(a);
      }
      _permissions[m] = current;
    });
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) {
      _tabController.animateTo(0);
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final enteredEmpId = _employeeIdCtrl.text.trim();
      final enteredEmail = _emailCtrl.text.trim();
      final enteredMobile = _mobileCtrl.text.trim();
      final enteredPass = _tempPasswordCtrl.text.trim();
      final usedPassword = enteredPass.length >= 6
          ? enteredPass
          : 'Siya@${enteredMobile.length >= 4 ? enteredMobile.substring(enteredMobile.length - 4) : "2026"}';

      String? targetUserId = widget.user?.id;
      if (widget.user == null) {
        // Create new user
        targetUserId = await UserManagementService.createUser(
          fullName: _nameCtrl.text.trim(),
          mobile: enteredMobile,
          email: enteredEmail,
          role: _selectedRole,
          employeeId: enteredEmpId,
          department: _departmentCtrl.text.trim(),
          status: _selectedStatus,
          permissions: _permissions,
          remarks: _remarksCtrl.text.trim(),
          temporaryPassword: enteredPass.isNotEmpty ? enteredPass : null,
        );
      } else {
        // Update user
        await UserManagementService.updateUser(
          userId: widget.user!.id,
          fullName: _nameCtrl.text.trim(),
          mobile: enteredMobile,
          email: enteredEmail,
          role: _selectedRole,
          employeeId: enteredEmpId,
          department: _departmentCtrl.text.trim(),
          status: _selectedStatus,
          permissions: _permissions,
          remarks: _remarksCtrl.text.trim(),
        );
      }

      if (targetUserId != null && targetUserId.isNotEmpty && _branches.isNotEmpty) {
        try {
          await PmSuryaGharService.repo.setStaffBranches(
            userId: targetUserId,
            branchIds: _selectedBranchIds.toList(),
          );
        } catch (_) {}
      }

      if (targetUserId != null &&
          targetUserId.isNotEmpty &&
          UserRole.isInverterCollector(_selectedRole)) {
        try {
          await DataCollectorRepository(SupabaseService.client).setCollectorVillages(
            userId: targetUserId,
            villageIds: _selectedVillageIds.toList(),
          );
        } catch (_) {}
      }

      if (mounted) {
        widget.onSaved();
        if (widget.user == null) {
          var effectiveEmail = enteredEmail;
          if (effectiveEmail.isEmpty && enteredEmpId.isNotEmpty) {
            final slug = enteredEmpId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '').toLowerCase();
            effectiveEmail = '$slug@staff.siyasolar.com';
          }
          await _showCreatedCredentialsDialog(
            fullName: _nameCtrl.text.trim(),
            roleLabel: UserRole.displayName(_selectedRole),
            loginId: enteredEmpId.isNotEmpty ? enteredEmpId : enteredMobile,
            mobile: enteredMobile,
            email: effectiveEmail,
            password: usedPassword,
          );
        }
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(widget.user == null ? 'User added successfully' : 'User updated successfully'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        String msg = e.toString().replaceAll('Exception: ', '');
        if (msg.contains('email_address_invalid') || msg.contains('is invalid')) {
          msg = 'Invalid email address or domain. Please check the email format.';
        } else if (msg.contains('already exists')) {
          msg = 'A user with this email address already exists.';
        } else if (msg.contains('Password must be')) {
          msg = 'Initial password must be at least 6 characters long.';
        }
        setState(() {
          _isSaving = false;
          _errorMessage = msg;
        });
      }
    }
  }

  void _fillSuggestedPassword() {
    final digits = _mobileCtrl.text.replaceAll(RegExp(r'\D'), '');
    final suffix = digits.length >= 4 ? digits.substring(digits.length - 4) : '2026';
    setState(() {
      _tempPasswordCtrl.text = 'Siya@$suffix';
      _obscurePassword = false;
    });
  }

  Future<void> _showCreatedCredentialsDialog({
    required String fullName,
    required String roleLabel,
    required String loginId,
    required String mobile,
    required String email,
    required String password,
  }) async {
    final shareText = '''SIYA ONE — Login Credentials
Name: $fullName
Role: $roleLabel
Login ID: $loginId
Mobile: $mobile${email.isNotEmpty ? '\nAuth Email: $email' : ''}
Password: $password''';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.verified_user_rounded, color: Colors.green.shade700),
            const SizedBox(width: 8),
            const Expanded(child: Text('Login Credentials Created')),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Share these credentials with the user so they can sign in to SIYA ONE:',
                style: TextStyle(fontSize: 12.5, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: SelectableText(
                  shareText,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: shareText));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Login credentials copied!'), backgroundColor: Colors.green),
                );
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy Credentials'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleAdminSetPasswordDialog() async {
    final user = widget.user;
    if (user == null) return;
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? dialogErr;
    bool saving = false;
    bool obscure = true;

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Reset Password: ${user.fullName ?? user.email}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Set a new password (min 6 characters). Stored encrypted in authentication.',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                if (dialogErr != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(dialogErr!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                TextField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'New Password *',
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
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      final p1 = passCtrl.text.trim();
                      final p2 = confirmCtrl.text.trim();
                      if (p1.length < 6) {
                        setS(() => dialogErr = 'Password must be at least 6 characters.');
                        return;
                      }
                      if (p1 != p2) {
                        setS(() => dialogErr = 'Passwords do not match.');
                        return;
                      }
                      setS(() {
                        saving = true;
                        dialogErr = null;
                      });
                      try {
                        await UserManagementService.setUserPassword(
                          user.id,
                          p1,
                          targetUserName: user.fullName ?? user.email,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setS(() {
                          saving = false;
                          dialogErr = e.toString().replaceAll('Exception: ', '');
                        });
                      }
                    },
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Update Password'),
            ),
          ],
        ),
      ),
    );
    passCtrl.dispose();
    confirmCtrl.dispose();

    if (updated == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Password reset successfully for ${user.fullName ?? user.email}.'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _handleSendResetLink() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid email first'), backgroundColor: Colors.red),
      );
      return;
    }

    try {
      await UserManagementService.sendPasswordResetEmail(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Password recovery link sent to '),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: '), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNew = widget.user == null;

    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 820,
          maxHeight: screenHeight * 0.9,
          minWidth: screenWidth < 850 ? screenWidth * 0.95 : 600,
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            // Header
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  radius: 22,
                  child: Icon(
                    isNew ? Icons.person_add_rounded : Icons.manage_accounts_rounded,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isNew
                            ? (_selectedRole.toLowerCase() == UserRole.sales
                                ? 'Add Sales Person Login'
                                : (UserRole.isInverterCollector(_selectedRole)
                                    ? 'Add Data Collector Login'
                                    : 'Add Staff Member'))
                            : 'Edit Staff & Permissions',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        isNew
                            ? (_selectedRole.toLowerCase() == UserRole.sales
                                ? 'Create Sales Person Login ID & Password for SIYA ONE lead uploads.'
                                : (UserRole.isInverterCollector(_selectedRole)
                                    ? 'Create Data Collector Login ID, Password & collection permissions.'
                                    : 'Create staff credentials and configure operational permissions.'))
                            : 'Update profile details, access rights, and staff status.',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Tab bar for General info vs Granular permissions
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(icon: Icon(Icons.badge_outlined), text: 'Profile & Role'),
                Tab(icon: Icon(Icons.security_outlined), text: 'Granular Permissions'),
              ],
            ),
            const SizedBox(height: 14),

            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.red, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),

            // Tab View Body
            Expanded(
              child: Form(
                key: _formKey,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildGeneralTab(theme, isNew),
                    _buildPermissionsTab(theme),
                  ],
                ),
              ),
            ),
            const Divider(height: 24),

            // Footer Actions
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (!isNew)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _handleAdminSetPasswordDialog,
                        icon: const Icon(Icons.password_rounded, size: 16),
                        label: const Text('Set / Reset Password'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _handleSendResetLink,
                        icon: const Icon(Icons.email_outlined, size: 16),
                        label: const Text('Email Reset Link'),
                      ),
                    ],
                  )
                else
                  const SizedBox(),
                Row(
                  children: [
                    TextButton(
                      onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: _isSaving ? null : _handleSave,
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check, size: 18),
                      label: Text(isNew ? 'Create User' : 'Save Changes'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGeneralTab(ThemeData theme, bool isNew) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Full Name
              Expanded(
                child: TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name *',
                    hintText: 'e.g. Rushikesh Jadhav',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Full Name is required' : null,
                ),
              ),
              const SizedBox(width: 16),
              // Mobile Number
              Expanded(
                child: TextFormField(
                  controller: _mobileCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Mobile Number *',
                    hintText: '10 digit mobile number',
                    prefixIcon: Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.phone,
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Mobile is required';
                    if (v.replaceAll(RegExp(r'\D'), '').length < 10) return 'Enter 10-digit mobile';
                    return null;
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Email
              Expanded(
                child: TextFormField(
                  controller: _emailCtrl,
                  decoration: InputDecoration(
                    labelText: isNew ? 'Email (or auto from Login ID)' : 'Email Address *',
                    hintText: 'staff@siyasolar.com',
                    prefixIcon: const Icon(Icons.email_outlined),
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.emailAddress,
                  validator: (v) {
                    final val = (v ?? '').trim();
                    final emp = _employeeIdCtrl.text.trim();
                    if (val.isEmpty) {
                      if (isNew && emp.isNotEmpty) return null;
                      return 'Enter Email or Login ID';
                    }
                    if (val.contains('@') && !val.contains('.')) return 'Enter valid email';
                    return null;
                  },
                ),
              ),
              const SizedBox(width: 16),
              // Role Dropdown
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _selectedRole,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'System Role *',
                    prefixIcon: Icon(Icons.shield_outlined),
                    border: OutlineInputBorder(),
                  ),
                  items: UserRole.allRoles.map((r) {
                    return DropdownMenuItem(
                      value: r,
                      child: Text(UserRole.displayName(r)),
                    );
                  }).toList(),
                  onChanged: _onRoleChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Login ID / Employee ID
              Expanded(
                child: TextFormField(
                  controller: _employeeIdCtrl,
                  decoration: InputDecoration(
                    labelText: _selectedRole.toLowerCase() == UserRole.sales
                        ? 'Sales Login ID *'
                        : 'Login ID / Employee Code *',
                    hintText: _selectedRole.toLowerCase() == UserRole.sales
                        ? 'e.g. SALES-01'
                        : 'e.g. SIYA-104 or SALES-01',
                    prefixIcon: const Icon(Icons.badge_outlined),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (isNew &&
                        _selectedRole.toLowerCase() == UserRole.sales &&
                        (v == null || v.trim().length < 3)) {
                      return 'Sales Login ID is required (min 3 chars, e.g. SALES-01)';
                    }
                    return null;
                  },
                ),
              ),
              const SizedBox(width: 16),
              // Department Autocomplete / Dropdown
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _departments.contains(_departmentCtrl.text) ? _departmentCtrl.text : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Department',
                    prefixIcon: Icon(Icons.business_outlined),
                    border: OutlineInputBorder(),
                  ),
                  items: _departments.map((d) {
                    return DropdownMenuItem(value: d, child: Text(d));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _departmentCtrl.text = val);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Status Dropdown
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _selectedStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'User Status',
                    prefixIcon: Icon(Icons.toggle_on_outlined),
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Active', child: Text('Active (Can Login & Work)')),
                    DropdownMenuItem(value: 'Inactive', child: Text('Inactive (Disabled)')),
                    DropdownMenuItem(value: 'Suspended', child: Text('Suspended (Restricted)')),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _selectedStatus = val);
                  },
                ),
              ),
              const SizedBox(width: 16),
              // Temporary Password (Only on Create)
              if (isNew)
                Expanded(
                  child: TextFormField(
                    controller: _tempPasswordCtrl,
                    decoration: InputDecoration(
                      labelText: _selectedRole.toLowerCase() == UserRole.sales
                          ? 'Sales Login Password *'
                          : 'Initial Password (Optional)',
                      hintText: 'Min 6 chars (blank = Siya@Last4Digits)',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                            tooltip: 'Auto-generate password',
                            onPressed: _fillSuggestedPassword,
                          ),
                          IconButton(
                            icon: Icon(
                              _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                        ],
                      ),
                    ),
                    obscureText: _obscurePassword,
                    validator: (v) {
                      final trimmed = v?.trim() ?? '';
                      if (trimmed.isNotEmpty && trimmed.length < 6) {
                        return 'Password must be at least 6 characters';
                      }
                      return null;
                    },
                  ),
                )
              else
                const Expanded(child: SizedBox()),
            ],
          ),
          const SizedBox(height: 16),

          // Data Collector Module Permissions quick selector
          if (UserRole.isInverterCollector(_selectedRole)) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.35)),
                color: const Color(0xFFF0FDFA),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.security_rounded, size: 18, color: Color(0xFF0F766E)),
                      SizedBox(width: 8),
                      Text(
                        'Data Collector Module Permissions',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Control which field collection modules this Data Collector can view or capture/edit.',
                    style: TextStyle(fontSize: 11.5, color: Colors.black54),
                  ),
                  const SizedBox(height: 8),
                  ...UserRole.dataCollectorModules.map((mod) {
                    final canView = _hasPerm(mod.key, 'view') || _hasPerm(mod.key, 'edit');
                    final canEdit = _hasPerm(mod.key, 'create') || _hasPerm(mod.key, 'edit');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(mod.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                Text(mod.subtitle, style: const TextStyle(fontSize: 11, color: Colors.black54)),
                              ],
                            ),
                          ),
                          FilterChip(
                            selected: canView,
                            label: const Text('View', style: TextStyle(fontSize: 11.5)),
                            onSelected: (v) {
                              setState(() {
                                if (v) {
                                  _permissions[mod.key] = canEdit
                                      ? ['view', 'create', 'edit']
                                      : ['view'];
                                } else {
                                  _permissions.remove(mod.key);
                                }
                              });
                            },
                          ),
                          const SizedBox(width: 6),
                          FilterChip(
                            selected: canEdit,
                            label: const Text('Capture / Edit', style: TextStyle(fontSize: 11.5)),
                            onSelected: (v) {
                              setState(() {
                                if (v) {
                                  _permissions[mod.key] = ['view', 'create', 'edit'];
                                } else if (canView) {
                                  _permissions[mod.key] = ['view'];
                                }
                              });
                            },
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  const Divider(height: 16),
                  const Row(
                    children: [
                      Icon(Icons.location_city_rounded, size: 18, color: Color(0xFF0F766E)),
                      SizedBox(width: 8),
                      Text(
                        'Assigned Villages (Data Collector Access)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_loadingBranches)
                    const LinearProgressIndicator(minHeight: 2)
                  else if (_villages.isEmpty)
                    const Text(
                      'No active villages found. Add villages from Data Collector & Villages.',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _villages.map((v) {
                        final selected = _selectedVillageIds.contains(v.id);
                        return FilterChip(
                          selected: selected,
                          label: Text(
                            v.expectedTotalSites != null
                                ? '${v.name} (${v.expectedTotalSites})'
                                : v.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onSelected: (val) {
                            setState(() {
                              if (val) {
                                _selectedVillageIds.add(v.id);
                              } else {
                                _selectedVillageIds.remove(v.id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Remarks
          TextFormField(
            controller: _remarksCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Remarks / Notes',
              hintText: 'Staff background, specialized skills, territories, etc.',
              border: OutlineInputBorder(),
            ),
          ),
          if (_selectedRole.toLowerCase() != UserRole.admin &&
              _selectedRole.toLowerCase() != UserRole.superAdmin) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outlineVariant),
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.account_tree_outlined, size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      const Text(
                        'Assigned Branches (PM Surya Ghar & Operations)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_loadingBranches)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: LinearProgressIndicator(minHeight: 2),
                    )
                  else if (_branches.isEmpty)
                    const Text(
                      'No active branches configured yet.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _branches.map((b) {
                        final selected = _selectedBranchIds.contains(b.id);
                        return FilterChip(
                          selected: selected,
                          label: Text('${b.name} (${b.discomName})', style: const TextStyle(fontSize: 12)),
                          onSelected: (val) {
                            setState(() {
                              if (val) {
                                _selectedBranchIds.add(b.id);
                              } else {
                                _selectedBranchIds.remove(b.id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPermissionsTab(ThemeData theme) {
    final modules = AppModuleRegistry.allModules;

    return Column(
      children: [
        // Presets toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Text('Presets:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _permissions = AppModuleRegistry.fullAccessPermissions();
                  });
                },
                icon: const Icon(Icons.check_circle_outline, size: 14, color: Colors.green),
                label: const Text('Full Access', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _permissions = AppModuleRegistry.readOnlyPermissions();
                  });
                },
                icon: const Icon(Icons.visibility_outlined, size: 14, color: Colors.blue),
                label: const Text('Read Only', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _permissions = UserRole.defaultPermissions(_selectedRole);
                  });
                },
                icon: const Icon(Icons.refresh, size: 14, color: Colors.orange),
                label: const Text('Reset to Role Default', style: TextStyle(fontSize: 12)),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _permissions.clear();
                  });
                },
                icon: const Icon(Icons.clear_all, size: 14, color: Colors.red),
                label: const Text('Clear All', style: TextStyle(fontSize: 12, color: Colors.red)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Modules List
        Expanded(
          child: ListView.builder(
            itemCount: modules.length,
            itemBuilder: (ctx, i) {
              final mod = modules[i];
              final hasView = AppModuleRegistry.hasView(_permissions, mod.key);
              final hasEdit = AppModuleRegistry.hasEdit(_permissions, mod.key);
              final hasDelete = AppModuleRegistry.hasDelete(_permissions, mod.key);

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: hasView
                        ? theme.colorScheme.primary.withValues(alpha: 0.4)
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Icon(mod.icon, size: 20, color: theme.colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mod.nameMr,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              '${mod.nameEn} (${mod.category})',
                              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 5,
                        child: Wrap(
                          spacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            FilterChip(
                              selected: hasView,
                              avatar: Icon(Icons.visibility, size: 14, color: hasView ? Colors.green.shade900 : null),
                              label: const Text('View (पाहणे)', style: TextStyle(fontSize: 11)),
                              selectedColor: Colors.green.shade100,
                              onSelected: (val) {
                                setState(() {
                                  _permissions = AppModuleRegistry.setModulePermission(
                                    currentPerms: _permissions,
                                    moduleKey: mod.key,
                                    action: 'view',
                                    enabled: val,
                                  );
                                });
                              },
                            ),
                            FilterChip(
                              selected: hasEdit,
                              avatar: Icon(Icons.edit, size: 14, color: hasEdit ? Colors.blue.shade900 : null),
                              label: const Text('Edit (बदलणे)', style: TextStyle(fontSize: 11)),
                              selectedColor: Colors.blue.shade100,
                              onSelected: (val) {
                                setState(() {
                                  _permissions = AppModuleRegistry.setModulePermission(
                                    currentPerms: _permissions,
                                    moduleKey: mod.key,
                                    action: 'edit',
                                    enabled: val,
                                  );
                                });
                              },
                            ),
                            FilterChip(
                              selected: hasDelete,
                              avatar: Icon(Icons.delete_outline, size: 14, color: hasDelete ? Colors.red.shade900 : null),
                              label: const Text('Delete (हटवणे)', style: TextStyle(fontSize: 11)),
                              selectedColor: Colors.red.shade100,
                              onSelected: (val) {
                                setState(() {
                                  _permissions = AppModuleRegistry.setModulePermission(
                                    currentPerms: _permissions,
                                    moduleKey: mod.key,
                                    action: 'delete',
                                    enabled: val,
                                  );
                                });
                              },
                            ),
                          ],
                        ),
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
