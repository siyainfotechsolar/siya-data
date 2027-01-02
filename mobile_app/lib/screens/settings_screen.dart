import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_update_service.dart';
import '../widgets/optional_update_dialog.dart';
import '../utils/tap_guard.dart';
import 'app_information_screen.dart';
import 'sync_center_screen.dart';

class MobileSettingsScreen extends StatelessWidget {
  const MobileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        children: [
          // Section 1: System & Diagnostics
          _buildSectionHeader('SYSTEM & DIAGNOSTICS'),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.info_outline_rounded, color: theme.colorScheme.primary, size: 22),
                  ),
                  title: const Text(
                    'App Information',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Server parameters, device info, system health & sync',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    SafeNav.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AppInformationScreen()),
                      cooldownKey: 'settings_app_info',
                    );
                  },
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.sync_rounded, color: Colors.blue, size: 22),
                  ),
                  title: const Text(
                    'Sync Center',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Offline database status, pending changes & conflict resolution',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    SafeNav.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SyncCenterScreen()),
                      cooldownKey: 'settings_sync',
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // Section 2: Preferences & Device
          _buildSectionHeader('DEVICE & PERMISSIONS'),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.notifications_active_outlined, color: Colors.orange, size: 22),
                  ),
                  title: const Text(
                    'Notification Alerts',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Stage updates, customer alerts and notifications',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showNotificationPrefs(context),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.security_rounded, color: Color(0xFF059669), size: 22),
                  ),
                  title: const Text(
                    'Security & Telemetry Policy',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Safe diagnostic telemetry without sensitive IDs',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    SafeNav.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AppInformationScreen()),
                      cooldownKey: 'settings_app_info',
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // Section 3: About
          _buildSectionHeader('ABOUT SIYA ONE'),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.solar_power_rounded, color: theme.colorScheme.primary, size: 22),
                  ),
                  title: const Text(
                    'SIYA ONE',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: ListenableBuilder(
                    listenable: AppUpdateService.instance,
                    builder: (context, _) {
                      final info = AppUpdateService.instance.state.installedInfo;
                      final ver = (info != null && info.versionName.isNotEmpty)
                          ? info.versionName
                          : '1.0.72';
                      final code = info?.versionCode ?? 73;
                      return Text(
                        'Version $ver (Build $code)',
                        style: const TextStyle(fontSize: 12),
                      );
                    },
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                  onTap: () {
                    SafeNav.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AppInformationScreen()),
                      cooldownKey: 'settings_app_info',
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                       color: const Color(0xFF059669).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.system_update_rounded, color: Color(0xFF059669), size: 22),
                  ),
                  title: const Text(
                    'Check for Updates',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: ListenableBuilder(
                    listenable: AppUpdateService.instance,
                    builder: (context, _) {
                      final latestVer = AppUpdateService.instance.state.config?.latestVersionName;
                      final label = (latestVer != null && latestVer.isNotEmpty)
                          ? 'Latest release available: v$latestVer'
                          : 'Check for latest SIYA ONE APK';
                      return Text(label, style: const TextStyle(fontSize: 12));
                    },
                  ),
                  trailing: const Icon(Icons.system_update_alt_rounded, size: 18),
                  onTap: () async {
                    await AppUpdateService.instance.checkForUpdates(force: true);
                    if (!context.mounted) return;
                    final s = AppUpdateService.instance.state;
                    if (s.shouldShowOptionalDialog) {
                      OptionalUpdateDialog.showIfNeeded(
                          context, AppUpdateService.instance);
                    } else if (!s.isMandatoryActive) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(s.checkFailedDueToNetwork
                              ? 'Could not reach update server. Check internet and try again.'
                              : 'SIYA ONE is up to date (Build ${s.installedInfo?.versionCode ?? 71}).'),
                        ),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.phone_in_talk_rounded, color: Colors.blue, size: 22),
                  ),
                  title: const Text(
                    'Helpline & Support',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: const Text(
                    '+91 7972143798 (Owner: Manoj Kshirsagar)',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.call_rounded, size: 18, color: Colors.green),
                  onTap: () async {
                    final uri = Uri.parse('tel:+917972143798');
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showNotificationPrefs(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    bool stageAlerts = prefs.getBool('pref_notify_stage') ?? true;
    bool paymentAlerts = prefs.getBool('pref_notify_payment') ?? true;
    bool updateAlerts = prefs.getBool('pref_notify_updates') ?? true;
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Notification Preferences',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Site & Stage Updates'),
                  subtitle: const Text('Feasibility, RTS & Subsidy stage alerts'),
                  value: stageAlerts,
                  onChanged: (v) async {
                    await prefs.setBool('pref_notify_stage', v);
                    setModalState(() => stageAlerts = v);
                  },
                ),
                SwitchListTile(
                  title: const Text('Payment & Follow-up Alerts'),
                  subtitle: const Text('Dues and payment verification alerts'),
                  value: paymentAlerts,
                  onChanged: (v) async {
                    await prefs.setBool('pref_notify_payment', v);
                    setModalState(() => paymentAlerts = v);
                  },
                ),
                SwitchListTile(
                  title: const Text('App Update Notifications'),
                  subtitle: const Text('Alert when new SIYA ONE releases publish'),
                  value: updateAlerts,
                  onChanged: (v) async {
                    await prefs.setBool('pref_notify_updates', v);
                    setModalState(() => updateAlerts = v);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4.0, bottom: 8.0),
      child: Builder(
        builder: (ctx) => Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
            letterSpacing: 0.8,
          ),
        ),
      ),
    );
  }
}
