import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/screens/home_screen.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Mobile App — PM Surya Ghar Registration Manager Tests', () {
    testWidgets('1. Admin & permitted staff see PM Surya Ghar Registration module tile on Home',
        (tester) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: {
              'id': 'staff-pm-1',
              'full_name': 'Branch Staff',
              'email': 'branch@siyasolar.com',
              'role': 'office_staff',
              'is_active': true,
              'permissions': {
                'pm_surya_ghar': ['view', 'create', 'edit'],
                'customer': ['view'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('PM Surya Ghar Registration'), findsOneWidget);
    });

    testWidgets('2. Unauthorized staff without pm_surya_ghar permission do not see module tile',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MobileHomeScreen(
            initialProfileForTesting: {
              'id': 'staff-inst-1',
              'full_name': 'Installer',
              'email': 'inst@siyasolar.com',
              'role': 'staff',
              'is_active': true,
              'permissions': {
                'installation': ['view'],
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('PM Surya Ghar Registration'), findsNothing);
    });

    test('3. Combined search filters and Cash vs Loan calculations match Mobile & Web', () {
      final records = [
        PmSuryaGharRegistration(
          id: 'reg-1',
          customerId: 'c-1',
          customerName: 'Prakash Patil',
          mobile: '9822001122',
          consumerNo: '4455667788',
          branchId: 'br-1',
          branchName: 'Betawad',
          villageId: 'v-1',
          villageName: 'Betawad',
          systemCapacity: '3kW',
          assignedStaffId: 'st-1',
          assignedStaffName: 'Ramesh',
          paymentType: PmPaymentType.loan,
          registrationStatus: PmRegistrationStatus.readyForRegistration,
          documentCompletionStatus: 'Complete',
          loanApplicationStatus: 'Applied',
          appliedLoanAmount: 180000,
          loanSanctionStatus: 'Sanctioned',
          sanctionedAmount: 165000,
          disbursementStatus: 'Partially Disbursed',
          disbursedAmount: 100000,
        ),
      ];

      final filtered = PmSuryaGharEngine.applyFilters(
        records,
        const PmSearchFilters(
          branchId: 'br-1',
          villageId: 'v-1',
          paymentType: PmPaymentType.loan,
          documentStatus: 'Complete',
          registrationStatus: PmRegistrationStatus.readyForRegistration,
          searchQuery: '445566',
        ),
      );
      expect(filtered.length, 1);
      expect(filtered.first.pendingLoanAmount, 65000);
      expect(filtered.first.cashBalanceAmount, 0);
    });
  });
}
