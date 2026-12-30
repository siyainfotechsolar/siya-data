import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('Phase 1 Security, RBAC & Settlement Math Regression Tests', () {
    test('NotificationPermissionHelper fails closed on empty {} permissions and unknown roles', () {
      // Empty {} map means explicit No Access — must NOT fall back to role defaults
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'office_staff',
          moduleName: AppNotificationModules.pmSuryaGhar,
          permissions: const {},
        ),
        isFalse,
      );

      // Unknown / unrecognized role must fail closed when permissions == null
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'guest_unknown',
          moduleName: AppNotificationModules.customerMaster,
        ),
        isFalse,
      );

      // Viewer must not access admin/ledger modules
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'viewer',
          moduleName: AppNotificationModules.ledger,
        ),
        isFalse,
      );

      // Sub-vendor & sales_person are properly recognized
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'sub_vendor',
          moduleName: AppNotificationModules.pmSuryaGhar,
        ),
        isTrue,
      );
      expect(
        NotificationPermissionHelper.canAccess(
          role: 'sales_person',
          moduleName: AppNotificationModules.pmSuryaGhar,
        ),
        isTrue,
      );
    });

    test('UserProfile & UserRole unify RBAC defaults and handle case/count accurately', () {
      expect(UserRole.defaultPermissions('unknown_role'), isEmpty);
      expect(
        UserRole.defaultPermissions('sales_person')['pm_surya_ghar'],
        ['view', 'create', 'edit'],
      );

      final admin = UserProfile(
        id: 'u-1',
        email: 'admin@siyasolar.com',
        role: 'ADMIN',
        status: 'ACTIVE',
      );
      expect(admin.isAdmin, isTrue);
      expect(admin.isInactive, isFalse);
      expect(admin.allowedModulesCount, AppModuleRegistry.allModules.length);

      final emptyPerms = UserProfile.fromJson({
        'id': 'u-2',
        'email': 'staff@siyasolar.com',
        'role': 'office_staff',
        'status': 'active',
        'is_active': true,
        'permissions': <String, dynamic>{},
      });
      expect(emptyPerms.canView('customer'), isFalse);
      expect(emptyPerms.allowedModulesCount, 0);
    });

    test('SubVendorSettlement fixedFee deducts contractual GST recovery rather than adding it', () {
      final assignment = VendorSiteAssignment(
        id: 'asg-ff-1',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        assignedDate: DateTime(2026, 12, 1),
        siteCapacityKw: 3.0,
        ratePerKw: 1000.0,
        vendorCharges: 3000.0,
        otherExpenses: 1000.0,
        totalCustomerSiteAmount: 200000.0,
        totalCashReceived: 200000.0,
        totalCustomerReceived: 200000.0,
      );

      final recovery = VendorGstRecovery(
        id: 'rec-1',
        assignmentId: 'asg-ff-1',
        vendorId: 'vnd-1',
        taxableValue: 50000.0,
        gstRate: 5.0,
        gstAmount: 2500.0,
        totalRecovery: 2500.0,
        recoveryStatus: 'Approved',
        recoveryDate: DateTime(2026, 12, 2),
      );

      final settlement = SubVendorSettlement.compute(
        assignment: assignment,
        materials: const [],
        previousPayouts: const [],
        gstRecoveries: [recovery],
        settlementMode: SubVendorSettlementMode.fixedFee,
        fixedAgreedFee: 15000.0,
      );

      // Expected: 15,000 fixed fee + 1,000 reimbursed site expenses - 2,500 GST recovery = 13,500
      expect(settlement.subVendorGrossEntitlement, 13500.0);
    });

    test('StorageUrlHelper extracts bucket & path from legacy customer-documents URLs', () async {
      final parsed = StorageUrlHelper.parseStorageUrl(
        'https://unueboqvasadiuvgcvvh.supabase.co/storage/v1/object/public/customer-documents/pm_surya_ghar/1234/Aadhaar%20Card.pdf',
      );
      expect(parsed, isNotNull);
      expect(parsed!.bucket, 'customer-documents');
      expect(parsed.path, 'pm_surya_ghar/1234/Aadhaar Card.pdf');

      final fallback = await StorageUrlHelper.resolveSignedUrl(
        null,
        rawUrl: 'https://example.com/test.pdf',
      );
      expect(fallback, 'https://example.com/test.pdf');
    });
  });
}
