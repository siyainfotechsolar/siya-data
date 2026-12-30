import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/app_module_permission.dart';
import 'supabase_service.dart';

class ExportPermissionService {
  static SupabaseClient get _client => SupabaseService.client;

  /// Check if current authenticated user has permission to export Excel reports.
  /// Admins/super_admins/owners: always allowed.
  /// Staff: allowed only when authorized via permissions matrix / can_export flag.
  /// Sub-Vendors, Viewers (unless granted), and errors/missing profiles fail closed (`false`).
  static Future<bool> canCurrentUserExport() async {
    try {
      final user = SupabaseService.currentUser;
      if (user == null) return false;

      final profile = await _client
          .from('profiles')
          .select('role, is_active, status, permissions, can_export')
          .eq('id', user.id)
          .maybeSingle();

      if (profile == null) return false;

      final isActive = profile['is_active'] as bool? ?? true;
      final status = (profile['status']?.toString() ?? 'Active').trim().toLowerCase();
      if (!isActive || status == 'inactive' || status == 'suspended' || status == 'blocked') {
        return false;
      }

      final role = (profile['role']?.toString() ?? '').trim().toLowerCase();
      if (role == 'admin' || role == 'super_admin' || role == 'owner') {
        return true;
      }
      if (role == 'sub_vendor' || role == 'vendor') {
        return false;
      }

      final canExportFlag = profile['can_export'];
      if (canExportFlag is bool && canExportFlag == false) {
        return false;
      }

      final rawPerms = profile['permissions'];
      if (rawPerms is Map) {
        final parsed = <String, List<String>>{};
        rawPerms.forEach((k, v) {
          if (v is List) {
            parsed[k.toString().toLowerCase()] =
                v.map((e) => e.toString().toLowerCase()).toList();
          }
        });
        return AppModuleRegistry.hasView(parsed, 'export_excel') ||
            AppModuleRegistry.hasView(parsed, 'reports');
      }

      if (canExportFlag is bool) {
        return canExportFlag;
      }

      // Role default fallback only when no custom permissions map is stored
      if (role == 'office_staff' || role == 'sales' || role == 'sales_person' || role == 'accounts') {
        return true;
      }
      return false;
    } catch (_) {
      // Fail closed on profile lookup errors
      return false;
    }
  }
}
