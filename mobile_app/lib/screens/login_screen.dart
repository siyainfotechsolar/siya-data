import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import '../services/record_service.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';
import 'home_screen.dart';
import 'pm_inverter_upload_screen.dart';
import 'sales_person_dashboard_screen.dart';
import 'sub_vendor_dashboard_screen.dart';

class MobileLoginScreen extends StatefulWidget {
  const MobileLoginScreen({super.key});

  @override
  State<MobileLoginScreen> createState() => _MobileLoginScreenState();
}

class _MobileLoginScreenState extends State<MobileLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  static const String _prefKeyRememberPassword = 'siya_mobile_remember_password';
  static const String _prefKeySavedEmail = 'siya_mobile_saved_email';
  static const String _prefKeyLegacyPassword = 'siya_mobile_saved_password';

  bool _rememberPassword = true;
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
  }

  Future<void> _loadSavedCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Remove any legacy plaintext password that may have been persisted previously.
      await prefs.remove(_prefKeyLegacyPassword);
      final remember = prefs.getBool(_prefKeyRememberPassword) ?? true;
      if (remember) {
        final savedEmail = prefs.getString(_prefKeySavedEmail) ?? '';
        if (mounted) {
          setState(() {
            _rememberPassword = true;
            if (savedEmail.isNotEmpty && _emailController.text.isEmpty) {
              _emailController.text = savedEmail;
            }
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _rememberPassword = false;
          });
        }
      }
    } catch (_) {
      // Non-fatal if storage read fails
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final input = _emailController.text.trim();
      final password = _passwordController.text;

      // Resolve Mobile Number, Vendor Code, or Email to Auth Email
      final email = await SupabaseService.resolveLoginEmail(input);

      await SupabaseService.signInWithEmailPassword(
        email: email,
        password: password,
      );

      final user = SupabaseService.currentUser;
      final profile = user != null ? await MobileRecordService.getCurrentStaffProfile() : null;
      if (profile != null) {
        final status = (profile['status'] as String? ?? 'Active').toLowerCase();
        final isActive = profile['is_active'] as bool? ?? true;
        if (status == 'inactive' || status == 'suspended' || status == 'blocked' || !isActive) {
          await SupabaseService.signOut();
          throw Exception('Your account is inactive or blocked. Please contact Admin.');
        }
      }

      // Persist Login ID only (never store plaintext passwords on device storage)
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_prefKeyLegacyPassword);
        if (_rememberPassword) {
          await prefs.setBool(_prefKeyRememberPassword, true);
          await prefs.setString(_prefKeySavedEmail, input);
        } else {
          await prefs.setBool(_prefKeyRememberPassword, false);
          await prefs.remove(_prefKeySavedEmail);
        }
      } catch (_) {
        // Non-fatal
      }

      TextInput.finishAutofillContext();

      // Check role & verify linked Sub-Vendor status before navigating
      if (user != null) {
        var role = (profile?['role'] ?? user.userMetadata?['role'])
            ?.toString()
            .toLowerCase();
        if (role == 'sub_vendor' || role == 'vendor' || profile == null) {
          final sv = await SubVendorService.fetchCurrentVendorProfile();
          if (sv != null) {
            if (sv.isBlocked) {
              await SupabaseService.signOut();
              throw Exception('Your Sub-Vendor account is blocked or inactive. Please contact Admin.');
            }
            role = 'sub_vendor';
          } else if (role == 'sub_vendor' || role == 'vendor' || profile == null) {
            await SupabaseService.signOut();
            throw Exception('No active account profile is linked to this login.');
          }
        }
        if (role == 'sub_vendor' || role == 'vendor') {
          try {
            await SupabaseService.client.rpc('record_sub_vendor_login');
          } catch (_) {}
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const SubVendorMobileDashboardScreen()),
            );
          }
          return;
        }
        if (role == 'sales' || role == 'sales_person') {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const SalesPersonDashboardScreen()),
            );
          }
          return;
        }
        if (UserRole.isInverterCollector(role ?? '')) {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => PmInverterUploadScreen(
                  userRole: role!,
                  userProfile: profile,
                  isDedicatedLogin: true,
                ),
              ),
            );
          }
          return;
        }
      }

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const MobileHomeScreen()),
        );
      }
    } catch (e) {
      final rawErr = e.toString().replaceAll('Exception: ', '').replaceAll('AuthException: ', '');
      setState(() {
        _errorMessage = rawErr.toLowerCase().contains('invalid login credentials')
            ? 'Invalid login ID or password.'
            : rawErr;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleForgotPassword() async {
    final identifierFromInput = _emailController.text.trim();
    final idController = TextEditingController(text: identifierFromInput);

    final submittedId = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter your registered Mobile Number, Vendor ID (e.g. SIYA-VND), or Email address.',
              style: TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: idController,
              keyboardType: TextInputType.emailAddress,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Mobile / Vendor ID / Email',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final val = idController.text.trim();
              if (val.isNotEmpty) {
                Navigator.of(ctx).pop(val);
              }
            },
            child: const Text('Submit Reset Request'),
          ),
        ],
      ),
    );

    if (submittedId == null || submittedId.isEmpty) return;

    try {
      bool sentEmail = false;
      if (submittedId.contains('@') && !submittedId.toLowerCase().endsWith('@vendor.siyasolar.com')) {
        await SupabaseService.resetPassword(submittedId);
        sentEmail = true;
      }
      try {
        await SupabaseService.client.rpc('request_sub_vendor_password_reset', params: {
          'p_identifier': submittedId,
        });
      } catch (_) {}

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sentEmail
                  ? 'Password reset email sent to $submittedId and Admin notified.'
                  : 'Password reset request notified to SIYA ONE Admin. Admin will share your new password.',
            ),
            backgroundColor: const Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Reset failed: ${e.toString().replaceAll('Exception: ', '')}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  void _handleContactAdmin() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: Color(0xFF0D2B6F)),
            SizedBox(width: 8),
            Text('Contact SIYA ONE Admin'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('SIYA INFOTECH & SOLAR ENERGY', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text('For Sub-Vendor Login Activation, Password Reset, or Account Support, please contact your SIYA ONE Administrator or submit a Reset Request via Forgot Password.'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  void _bypassForDevDemo() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MobileHomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/images/logo.png',
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Container(
                            color: theme.colorScheme.primaryContainer,
                            child: Icon(
                              Icons.solar_power_rounded,
                              size: 48,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'SIYA ONE',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Unified Login — Admin, Staff, Sales Person & Sub Vendor',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AutofillGroup(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.email, AutofillHints.username],
                                  decoration: InputDecoration(
                                    labelText: 'Login ID / Mobile / Vendor Code / Email',
                                    hintText: 'e.g. SIYA-104, 9822334455, or staff@siyasolar.com',
                                    prefixIcon: const Icon(Icons.person_outline),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  validator: (val) =>
                                      (val == null || val.trim().isEmpty) ? 'Please enter Login ID, mobile, vendor ID or email' : null,
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _passwordController,
                                  obscureText: _obscurePassword,
                                  autofillHints: const [AutofillHints.password],
                                  onFieldSubmitted: (_) => _isLoading ? null : _handleLogin(),
                                  decoration: InputDecoration(
                                    labelText: 'Password',
                                    prefixIcon: const Icon(Icons.lock_outline),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscurePassword ? Icons.visibility : Icons.visibility_off,
                                      ),
                                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                    ),
                                  ),
                                  validator: (val) =>
                                      (val == null || val.length < 6) ? 'Min 6 characters' : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: _isLoading
                                      ? null
                                      : () {
                                          setState(() {
                                            _rememberPassword = !_rememberPassword;
                                          });
                                        },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: Checkbox(
                                            value: _rememberPassword,
                                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            visualDensity: VisualDensity.compact,
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            onChanged: _isLoading
                                                ? null
                                                : (val) {
                                                    setState(() {
                                                      _rememberPassword = val ?? false;
                                                    });
                                                  },
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            'Remember Login ID',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.normal,
                                              color: theme.colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _isLoading ? null : _handleForgotPassword,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                ),
                                child: Text(
                                  'Forgot Password?',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: _isLoading ? null : _handleLogin,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: _isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text('Sign In', style: TextStyle(fontSize: 16)),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _isLoading ? null : _handleContactAdmin,
                            icon: const Icon(Icons.support_agent, size: 18),
                            label: const Text('Contact Admin'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Dev Demo bypass — only visible in debug builds, never in production APK
                  if (kDebugMode) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _bypassForDevDemo,
                      child: Text(
                        'Dev Demo (Skip Login)',
                        style: TextStyle(color: theme.colorScheme.outline, fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
