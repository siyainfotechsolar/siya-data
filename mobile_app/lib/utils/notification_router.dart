import 'package:flutter/material.dart';
import 'package:siya_shared/siya_shared.dart';
import '../screens/action_center_screen.dart';
import '../screens/admin_advance_deposit_entry_screen.dart';
import '../screens/admin_customer_payment_entry_screen.dart';
import '../screens/admin_material_outward_screen.dart';
import '../screens/admin_material_receipt_return_screen.dart';
import '../screens/admin_site_assignment_entry_screen.dart';
import '../screens/admin_sub_vendor_hub_screen.dart';
import '../screens/admin_vendor_payout_entry_screen.dart';
import '../screens/consumer_records_screen.dart';
import '../screens/leads_screen.dart';
import '../screens/my_tasks_screen.dart';
import '../screens/payment_dashboard_screen.dart';
import '../screens/payment_reports_screen.dart';
import '../screens/pm_surya_ghar_mobile_screen.dart';
import '../screens/sub_vendor_change_of_name_screen.dart';
import '../screens/sub_vendor_dashboard_screen.dart';
import '../screens/tasks_list_screen.dart';
import '../services/app_notification_service.dart';
import '../services/record_service.dart';
import '../services/sub_vendor_service.dart';
import '../services/supabase_service.dart';

/// Role-based route dispatcher for in-app & FCM push notification taps.
class MobileNotificationRouter {
  /// Maps a module name to the corresponding Sub-Vendor Portal tab index.
  static int subVendorTabIndexForModule(String moduleName) {
    switch (moduleName.toLowerCase()) {
      case AppNotificationModules.siteAssignment:
        return 1; // My Sites
      case AppNotificationModules.materialOutward:
      case AppNotificationModules.materialTracking:
      case AppNotificationModules.materialReceiptReturn:
        return 2; // Material Outward
      case AppNotificationModules.subVendorPayments:
        return 3; // Payments
      case AppNotificationModules.customerPayments:
      case AppNotificationModules.marginReceipt:
      case AppNotificationModules.customerCash:
      case AppNotificationModules.loanAccount:
        return 4; // Customer Payments
      case AppNotificationModules.advanceDeposit:
      case AppNotificationModules.ledger:
        return 5; // Account Ledger
      case AppNotificationModules.reports:
      case AppNotificationModules.invoices:
        return 6; // Monthly Statement
      case AppNotificationModules.subVendor:
        return 8; // My Profile & Queries
      default:
        return 0; // Dashboard
    }
  }

  /// Opens the relevant screen cleanly from an FCM tap map or notification item.
  static Future<void> openFromPayload(
    NavigatorState navigator,
    Map<String, dynamic> data,
  ) async {
    final context = navigator.context;
    if (!context.mounted) return;

    final module = (data['module_name'] ?? data['route_target'] ?? AppNotificationModules.systemAnnouncement)
        .toString()
        .toLowerCase();
    final refType = data['reference_type']?.toString() ?? '';

    Map<String, dynamic>? profile;
    try {
      profile = await MobileRecordService.getCurrentStaffProfile();
    } catch (_) {}
    var role = (profile?['role'] ?? SupabaseService.currentUser?.userMetadata?['role'])
        ?.toString()
        .toLowerCase();
    if (role == null || role.isEmpty) {
      final sv = await SubVendorService.fetchCurrentVendorProfile();
      if (sv != null) role = 'sub_vendor';
    }
    role ??= 'staff';

    final rawPerms = profile?['permissions'];
    final permissions = rawPerms is Map ? Map<String, dynamic>.from(rawPerms) : null;

    if (!NotificationPermissionHelper.canAccess(
      role: role,
      moduleName: module,
      permissions: permissions,
    )) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Access restricted for ${AppNotificationModules.label(module)}.'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
      return;
    }

    if (role == 'sub_vendor' || role == 'vendor') {
      if (module == AppNotificationModules.pmSuryaGhar) {
        navigator.push(
          MaterialPageRoute(
            builder: (_) => PmSuryaGharMobileScreen(
              userRole: role ?? 'sub_vendor',
              userProfile: profile,
              isSubVendor: true,
            ),
          ),
        );
        return;
      }
      if (module == AppNotificationModules.msedclChangeOfName) {
        final sv = await SubVendorService.fetchCurrentVendorProfile();
        if (sv != null && navigator.mounted) {
          navigator.push(
            MaterialPageRoute(builder: (_) => SubVendorChangeOfNameScreen(vendor: sv)),
          );
          return;
        }
      }
      final tabIdx = subVendorTabIndexForModule(module);
      navigator.push(
        MaterialPageRoute(builder: (_) => SubVendorMobileDashboardScreen(initialTabIndex: tabIdx)),
      );
      return;
    }

    final isAdmin = role == 'admin' || role == 'super_admin' || role == 'owner';

    switch (module) {
      case AppNotificationModules.newCustomer:
      case AppNotificationModules.customerMaster:
        navigator.push(MaterialPageRoute(builder: (_) => const ConsumerRecordsScreen()));
        return;
      case AppNotificationModules.pmSuryaGhar:
        navigator.push(
          MaterialPageRoute(
            builder: (_) => PmSuryaGharMobileScreen(
              userRole: role ?? 'staff',
              userProfile: profile,
            ),
          ),
        );
        return;
      case AppNotificationModules.leads:
        navigator.push(MaterialPageRoute(builder: (_) => const MobileLeadsScreen()));
        return;
      case AppNotificationModules.tasks:
        if (refType == 'customer_task') {
          navigator.push(MaterialPageRoute(builder: (_) => const TasksListScreen()));
        } else if (refType == 'customer_issue') {
          navigator.push(MaterialPageRoute(builder: (_) => const ActionCenterScreen()));
        } else {
          navigator.push(MaterialPageRoute(builder: (_) => const MyTasksScreen(initialSiteType: 'Subsidy')));
        }
        return;
      case AppNotificationModules.customerPayments:
      case AppNotificationModules.marginReceipt:
      case AppNotificationModules.customerCash:
      case AppNotificationModules.loanAccount:
        if (isAdmin && refType == 'vendor_customer_payment') {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminCustomerPaymentEntryScreen()));
        } else {
          navigator.push(MaterialPageRoute(builder: (_) => const PaymentDashboardScreen()));
        }
        return;
      case AppNotificationModules.reports:
      case AppNotificationModules.invoices:
        navigator.push(MaterialPageRoute(builder: (_) => const PaymentReportsScreen()));
        return;
      case AppNotificationModules.materialOutward:
        if (isAdmin) {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminMaterialOutwardScreen()));
        }
        return;
      case AppNotificationModules.materialTracking:
      case AppNotificationModules.materialReceiptReturn:
        if (isAdmin) {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminMaterialReceiptReturnScreen()));
        }
        return;
      case AppNotificationModules.siteAssignment:
        if (isAdmin) {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminSiteAssignmentEntryScreen()));
        }
        return;
      case AppNotificationModules.subVendorPayments:
        if (isAdmin) {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminVendorPayoutEntryScreen()));
        }
        return;
      case AppNotificationModules.advanceDeposit:
        if (isAdmin) {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminAdvanceDepositEntryScreen()));
        }
        return;
      case AppNotificationModules.subVendor:
      case AppNotificationModules.gst:
      case AppNotificationModules.ledger:
        if (isAdmin) {
          navigator.push(MaterialPageRoute(builder: (_) => const AdminSubVendorHubScreen()));
        }
        return;
      default:
        // Show full announcement dialog when available
        if (context.mounted) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(data['title']?.toString() ?? 'SIYA ONE Notification'),
              content: Text(data['message']?.toString() ?? data['push_preview']?.toString() ?? ''),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
            ),
          );
        }
        return;
    }
  }

  /// Marks an in-app notification read and navigates (or opens detail sheet if announcement/general).
  static Future<void> openNotificationItem(
    BuildContext context,
    AppNotificationItem item, {
    required String role,
    Map<String, dynamic>? permissions,
  }) async {
    if (!item.isRead) {
      await AppNotificationService.markRead(item);
    }
    if (!context.mounted) return;

    if (!NotificationPermissionHelper.canAccess(
      role: role,
      moduleName: item.moduleName,
      permissions: permissions,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Access restricted for ${AppNotificationModules.label(item.moduleName)}.'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }

    if (item.moduleName == AppNotificationModules.systemAnnouncement) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(item.title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.message),
              const SizedBox(height: 10),
              Text(
                'From: ${item.senderName}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );
      return;
    }

    await openFromPayload(
      Navigator.of(context),
      {
        'notification_id': item.id,
        'module_name': item.moduleName,
        'route_target': item.routeTarget,
        'reference_type': item.referenceType,
        'reference_id': item.referenceId,
        'reference_label': item.referenceLabel,
        'title': item.title,
        'message': item.message,
      },
    );
  }
}
