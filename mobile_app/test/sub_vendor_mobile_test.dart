import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:mobile_app/screens/admin_advance_deposit_entry_screen.dart';
import 'package:mobile_app/screens/admin_customer_payment_entry_screen.dart';
import 'package:mobile_app/screens/admin_material_outward_screen.dart';
import 'package:mobile_app/screens/admin_material_receipt_return_screen.dart';
import 'package:mobile_app/screens/admin_site_assignment_entry_screen.dart';
import 'package:mobile_app/screens/admin_sub_vendor_entry_screen.dart';
import 'package:mobile_app/screens/admin_sub_vendor_hub_screen.dart';
import 'package:mobile_app/screens/admin_vendor_payout_entry_screen.dart';
import 'package:mobile_app/screens/sub_vendor_dashboard_screen.dart';
import 'package:mobile_app/services/admin_sub_vendor_service.dart';
import 'package:mobile_app/services/sub_vendor_realtime_sync.dart';
import 'package:mobile_app/services/supabase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sub-Vendor Mobile Integration & Financial Calculation Tests', () {
    // -------------------------------------------------------------------------
    // 1. LOGIN IDENTIFIER RESOLUTION & VENDOR ACCOUNT CREATION
    // -------------------------------------------------------------------------
    test('1. Sub-Vendor login identifier resolves mobile number, +91 mobile, email & vendor code correctly', () async {
      expect(await SupabaseService.resolveLoginEmail('9822334455'), equals('9822334455@vendor.siyasolar.com'));
      expect(await SupabaseService.resolveLoginEmail('+91 98223 34455'), equals('9822334455@vendor.siyasolar.com'));
      expect(await SupabaseService.resolveLoginEmail('SIYA-VND-001'), equals('siyavnd001@vendor.siyasolar.com'));
      expect(await SupabaseService.resolveLoginEmail('Staff@SiyaSolar.com'), equals('staff@siyasolar.com'));
      expect(await SupabaseService.resolveLoginEmail('  9876543210  '), equals('9876543210@vendor.siyasolar.com'));
    });

    test('2. Sub-Vendor Account model handles Active, Inactive, and Blocked status', () {
      final vendorActive = SubVendor(
        id: 'vnd_001',
        vendorCode: 'SIYA-VND-001',
        name: 'Omkar Solar Services',
        mobile: '9822334455',
        email: '9822334455@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
        isActive: true,
        status: 'Active',
      );
      expect(vendorActive.isActive, isTrue);
      expect(vendorActive.status, equals('Active'));

      final vendorBlocked = vendorActive.copyWith(
        isActive: false,
        status: 'Blocked',
      );
      expect(vendorBlocked.isActive, isFalse);
      expect(vendorBlocked.status, equals('Blocked'));
    });

    // -------------------------------------------------------------------------
    // 3. AUTOMATIC CALCULATION: CAPACITY × ₹1,000/KW & DYNAMIC MATERIALS (5% vs 18%)
    // -------------------------------------------------------------------------
    test('3. Dynamic calculations: Vendor Charges = kW × ₹1,000, 5% Panels/Inverters, 18% BOS, and Returns deduction', () {
      final assignment = VendorSiteAssignment(
        id: 'asg_site_01',
        vendorId: 'vnd_001',
        customerId: 'cust_ramesh',
        customerName: 'Ramesh Patil',
        consumerNo: '096590001234',
        customerVillageCity: 'Betawad',
        assignedDate: DateTime(2026, 11, 1),
        siteCapacityKw: 4.5,
        ratePerKw: 1000.0,
        vendorCharges: 4500.0, // 4.5 kW * ₹1,000 = ₹4,500
        otherExpenses: 500.0,
        expenseRemarks: 'High rise civil work',
        status: 'In Progress',
      );

      // Actual dynamic materials issued & returned
      final materials = [
        // 1. Solar Panels (5% GST) Issue: 8 panels @ ₹9,000 = ₹72,000 + 5% GST = ₹75,600
        VendorMaterialTransaction(
          id: 'mat_01',
          assignmentId: assignment.id,
          vendorId: 'vnd_001',
          customerId: 'cust_ramesh',
          transactionType: 'ISSUE',
          transactionDate: DateTime(2026, 11, 2),
          itemName: '550 Wp TopCon Bifacial Panels',
          itemCategory: 'SOLAR_PANEL',
          gstRate: 5.0,
          quantity: 8,
          unit: 'Nos',
          unitRate: 9000.0,
          taxableAmount: 72000.0,
          gstAmount: 3600.0,
          totalAmount: 75600.0,
        ),
        // 2. Solar Inverter (5% GST) Issue: 1 unit @ ₹25,000 = ₹25,000 + 5% GST = ₹26,250
        VendorMaterialTransaction(
          id: 'mat_02',
          assignmentId: assignment.id,
          vendorId: 'vnd_001',
          customerId: 'cust_ramesh',
          transactionType: 'ISSUE',
          transactionDate: DateTime(2026, 11, 2),
          itemName: '5 kW On-Grid Inverter',
          itemCategory: 'INVERTER',
          gstRate: 5.0,
          quantity: 1,
          unit: 'Nos',
          unitRate: 25000.0,
          taxableAmount: 25000.0,
          gstAmount: 1250.0,
          totalAmount: 26250.0,
        ),
        // 3. Solar BOS (18% GST) Issue: ACDB/DCDB & GI structure @ ₹15,000 + 18% GST = ₹17,700
        VendorMaterialTransaction(
          id: 'mat_03',
          assignmentId: assignment.id,
          vendorId: 'vnd_001',
          customerId: 'cust_ramesh',
          transactionType: 'ISSUE',
          transactionDate: DateTime(2026, 11, 3),
          itemName: 'Solar BOS Kit & Structure',
          itemCategory: 'BOS',
          gstRate: 18.0,
          quantity: 1,
          unit: 'Set',
          unitRate: 15000.0,
          taxableAmount: 15000.0,
          gstAmount: 2700.0,
          totalAmount: 17700.0,
        ),
        // 4. Material Return (RETURN): 1 excess panel returned (-₹9,000 - 5% = -₹9,450)
        VendorMaterialTransaction(
          id: 'mat_04',
          assignmentId: assignment.id,
          vendorId: 'vnd_001',
          customerId: 'cust_ramesh',
          transactionType: 'RETURN',
          transactionDate: DateTime(2026, 11, 4),
          itemName: '550 Wp TopCon Bifacial Panels',
          itemCategory: 'SOLAR_PANEL',
          gstRate: 5.0,
          quantity: 1,
          unit: 'Nos',
          unitRate: 9000.0,
          taxableAmount: 9000.0,
          gstAmount: 450.0,
          totalAmount: 9450.0,
        ),
      ];

      final payouts = [
        VendorPayout(
          id: 'pay_01',
          vendorId: 'vnd_001',
          assignmentId: assignment.id,
          payoutDate: DateTime(2026, 11, 5),
          amount: 3000.0,
          paymentMode: 'Bank Transfer',
          referenceNumber: 'UTR20261105001',
          status: 'Paid',
        ),
      ];

      final detail = SiteFinancialDetail.compute(
        assignment: assignment,
        materials: materials,
        payouts: payouts,
      );

      // 1. Capacity Charges: 4.5 kW * ₹1,000/kW = ₹4,500
      expect(detail.vendorCharges, equals(4500.0));

      // 2. 5% GST Category: (72,000 - 9,000) taxable = 63,000 + 25,000 inverter = 88,000 taxable; GST = 4,400; Total = 92,400
      expect(detail.material5Total, equals(92400.0));

      // 3. 18% GST Category: 17,700
      expect(detail.material18Total, equals(17700.0));

      // 4. Total Dynamic Material Cost: 92,400 + 17,700 = 110,100
      expect(detail.totalMaterialCost, equals(110100.0));

      // 5. Net Site Settlement Amount: Charges (₹4,500) + Other Expenses (₹500) = ₹5,000
      expect(detail.totalVendorPayable, equals(5000.0));

      // 6. Paid: ₹3,000 -> Remaining Settlement: ₹2,000
      expect(detail.totalPaidToVendor, equals(3000.0));
      expect(detail.outstandingVendorPayable, equals(2000.0));
    });

    // -------------------------------------------------------------------------
    // 4. SECURITY & ACCESS ISOLATION TEST BETWEEN TWO DIFFERENT SUB-VENDORS
    // -------------------------------------------------------------------------
    test('4. Security: Complete access isolation between Sub-Vendor A and Sub-Vendor B', () {
      // Sub-Vendor A
      final vendorA = SubVendor(
        id: 'vnd_a',
        vendorCode: 'SIYA-VND-001',
        name: 'Sanjay Solar Works',
        mobile: '9822110001',
        email: '9822110001@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
      );

      // Sub-Vendor B
      final vendorB = SubVendor(
        id: 'vnd_b',
        vendorCode: 'SIYA-VND-002',
        name: 'Rajesh Electricals',
        mobile: '9822110002',
        email: '9822110002@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
      );

      final assignmentsA = [
        VendorSiteAssignment(
          id: 'asg_a1',
          vendorId: vendorA.id,
          customerId: 'cust_1',
          customerName: 'Customer A1',
          consumerNo: '096590001111',
          assignedDate: DateTime(2026, 11, 1),
          siteCapacityKw: 3.0,
          ratePerKw: 1000.0,
          vendorCharges: 3000.0,
          status: 'Completed',
        ),
        VendorSiteAssignment(
          id: 'asg_a2',
          vendorId: vendorA.id,
          customerId: 'cust_2',
          customerName: 'Customer A2',
          consumerNo: '096590002222',
          assignedDate: DateTime(2026, 11, 2),
          siteCapacityKw: 5.0,
          ratePerKw: 1000.0,
          vendorCharges: 5000.0,
          status: 'In Progress',
        ),
      ];

      final assignmentsB = [
        VendorSiteAssignment(
          id: 'asg_b1',
          vendorId: vendorB.id,
          customerId: 'cust_3',
          customerName: 'Customer B1',
          consumerNo: '096590003333',
          assignedDate: DateTime(2026, 11, 3),
          siteCapacityKw: 10.0,
          ratePerKw: 1000.0,
          vendorCharges: 10000.0,
          status: 'Assigned',
        ),
      ];

      final materialsA = [
        VendorMaterialTransaction(
          id: 'mat_a1',
          assignmentId: 'asg_a1',
          vendorId: vendorA.id,
          customerId: 'cust_1',
          transactionType: 'ISSUE',
          transactionDate: DateTime(2026, 11, 1),
          itemName: 'Panels A',
          itemCategory: 'SOLAR_PANEL',
          gstRate: 5.0,
          quantity: 6,
          unitRate: 10000.0,
          taxableAmount: 60000.0,
          gstAmount: 3000.0,
          totalAmount: 63000.0,
        ),
      ];

      final materialsB = [
        VendorMaterialTransaction(
          id: 'mat_b1',
          assignmentId: 'asg_b1',
          vendorId: vendorB.id,
          customerId: 'cust_3',
          transactionType: 'ISSUE',
          transactionDate: DateTime(2026, 11, 3),
          itemName: 'Panels B',
          itemCategory: 'SOLAR_PANEL',
          gstRate: 5.0,
          quantity: 20,
          unitRate: 10000.0,
          taxableAmount: 200000.0,
          gstAmount: 10000.0,
          totalAmount: 210000.0,
        ),
      ];

      final summaryA = VendorFinancialSummary.compute(
        vendorId: vendorA.id,
        vendorCode: vendorA.vendorCode,
        vendorName: vendorA.name,
        assignments: assignmentsA,
        allMaterials: materialsA,
        allPayouts: [],
      );

      final summaryB = VendorFinancialSummary.compute(
        vendorId: vendorB.id,
        vendorCode: vendorB.vendorCode,
        vendorName: vendorB.name,
        assignments: assignmentsB,
        allMaterials: materialsB,
        allPayouts: [],
      );

      // Verify Vendor A sees only Vendor A's data
      expect(summaryA.vendorId, equals(vendorA.id));
      expect(summaryA.totalAssignedSites, equals(2));
      expect(summaryA.completedSites, equals(1));
      expect(summaryA.pendingSites, equals(1));
      expect(summaryA.totalCapacityKw, equals(8.0)); // 3.0 + 5.0
      expect(summaryA.totalVendorCharges, equals(8000.0));
      expect(summaryA.totalMaterialCost, equals(63000.0));

      // Verify Vendor B sees only Vendor B's data
      expect(summaryB.vendorId, equals(vendorB.id));
      expect(summaryB.totalAssignedSites, equals(1));
      expect(summaryB.totalCapacityKw, equals(10.0));
      expect(summaryB.totalVendorCharges, equals(10000.0));
      expect(summaryB.totalMaterialCost, equals(210000.0));

      // STRICT ISOLATION ASSERTIONS
      // Vendor A summary must NOT contain Vendor B's customer IDs or material IDs
      expect(summaryA.siteDetails.any((d) => d.assignment.customerId == 'cust_3'), isFalse);
      expect(summaryA.siteDetails.any((d) => d.assignment.vendorId == vendorB.id), isFalse);

      // Vendor B summary must NOT contain Vendor A's customer IDs or material IDs
      expect(summaryB.siteDetails.any((d) => d.assignment.customerId == 'cust_1'), isFalse);
      expect(summaryB.siteDetails.any((d) => d.assignment.customerId == 'cust_2'), isFalse);
      expect(summaryB.siteDetails.any((d) => d.assignment.vendorId == vendorA.id), isFalse);
    });

    // -------------------------------------------------------------------------
    // 5. MOBILE DASHBOARD SCREEN WIDGET RENDERING
    // -------------------------------------------------------------------------
    testWidgets('5. SubVendorMobileDashboardScreen renders responsive mobile UI with tabs and metrics', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844); // iPhone/Pixel mobile viewport
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final testVendor = SubVendor(
        id: 'vnd_mock',
        vendorCode: 'SIYA-VND-088',
        name: 'Omkar Solar Tech',
        mobile: '9822334455',
        email: '9822334455@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
        status: 'Active',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedAssignments: const [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Header & Vendor details
      expect(find.text('Omkar Solar Tech'), findsOneWidget);
      expect(find.textContaining('SIYA-VND-088'), findsOneWidget);

      // Verify Spec Mobile Portal Tabs & KPIs
      expect(find.descendant(of: find.byType(TabBar), matching: find.text('Dashboard')), findsOneWidget);
      expect(find.descendant(of: find.byType(TabBar), matching: find.text('My Sites (0)')), findsOneWidget);
      expect(find.descendant(of: find.byType(TabBar), matching: find.text('Material Outward')), findsOneWidget);
      expect(find.text('Total Assigned Sites'), findsOneWidget);
      expect(find.text('Material Receivable Balance'), findsOneWidget);
      expect(find.text('Advance / Deposit Balance'), findsOneWidget);
    });

    // -------------------------------------------------------------------------
    // 6. CUSTOMER PAYMENT & BANK LOAN TRACKING (SUB-VENDOR VIEW-ONLY)
    // -------------------------------------------------------------------------
    test('6. Customer Payment & Bank Loan Tracking: Read-only visibility of Cash & Loan Credit Installments', () {
      final hybridSite = VendorSiteAssignment(
        id: 'asg-mob-hybrid-1',
        vendorId: 'vnd_001',
        customerId: 'cust_hybrid',
        customerName: 'Shrikant Patil',
        consumerNo: '1899002233',
        customerVillageCity: 'Betawad',
        assignedDate: DateTime(2026, 11, 1),
        siteCapacityKw: 3.0,
        ratePerKw: 1000.0,
        paymentType: 'Part Cash + Part Loan',
        totalCustomerSiteAmount: 200000.0,
        loanBankName: 'State Bank of India',
        loanApplicationId: 'SBI-2026-9911',
        loanAppliedAmount: 150000.0,
        loanSanctionedAmount: 150000.0,
        loanStatus: 'Partially Credited',
        totalCashReceived: 50000.0,
        totalLoanCredited: 100000.0,
        totalCustomerReceived: 150000.0,
        customerOutstanding: 50000.0,
        customerPaymentStatus: 'Partial',
      );

      // Verify calculated values
      expect(hybridSite.isBankLoan, isTrue);
      expect(hybridSite.effectiveSiteAmount, equals(200000.0));
      expect(hybridSite.totalCashReceived, equals(50000.0));
      expect(hybridSite.totalLoanCredited, equals(100000.0));
      expect(hybridSite.loanPendingCredit, equals(50000.0)); // ₹1,50,000 - ₹1,00,000
      expect(hybridSite.effectiveReceivedAmount, equals(150000.0));
      expect(hybridSite.effectiveCustomerOutstanding, equals(50000.0));
      expect(hybridSite.loanStatus, equals('Partially Credited'));

      // Vendor summary calculation incorporates customer payment totals
      final summary = VendorFinancialSummary.compute(
        vendorId: 'vnd_001',
        vendorCode: 'SIYA-VND-001',
        vendorName: 'Omkar Solar Services',
        assignments: [hybridSite],
        allMaterials: [],
        allPayouts: [],
      );

      expect(summary.totalCustomerSiteAmount, equals(200000.0));
      expect(summary.totalCashReceived, equals(50000.0));
      expect(summary.totalLoanSanctioned, equals(150000.0));
      expect(summary.totalLoanCredited, equals(100000.0));
      expect(summary.totalLoanPendingCredit, equals(50000.0));
      expect(summary.totalCustomerCollection, equals(150000.0));
      expect(summary.totalCustomerOutstanding, equals(50000.0));
    });

    test('7. UnifiedSubVendorMaterialBuilder combines Site Materials and Outward Dispatches for Mobile view', () {
      const vid = 'vnd-mob-1';
      final siteMat = VendorMaterialTransaction(
        id: 'vmt-1',
        assignmentId: 'asg-1',
        vendorId: vid,
        customerId: 'cust-1',
        transactionType: 'ISSUE',
        itemName: 'tata 3.5kw kit',
        itemCategory: 'SOLAR_PANEL',
        gstRate: 5.0,
        quantity: 1,
        unit: 'NOS',
        unitRate: 135000.0,
        taxableAmount: 135000.0,
        gstAmount: 6750.0,
        totalAmount: 141750.0,
        transactionDate: DateTime(2026, 11, 26),
      );
      final headerOnlyOutward = SubVendorMaterialOutward(
        id: 'out-mob-1',
        outwardNumber: 'OUT-20261126-0001',
        vendorId: vid,
        vendorName: 'Dhanshree solar',
        outwardDate: DateTime(2026, 11, 22),
        totalItems: 1,
        totalQuantity: 618.0,
        totalValue: 63809.74,
        status: 'Active',
        items: const [],
      );

      final res = UnifiedSubVendorMaterialBuilder.build(
        siteMaterials: [siteMat],
        materialOutwards: [headerOnlyOutward],
        vendorNameById: {vid: 'Dhanshree solar'},
        customerNameByAssignmentId: {'asg-1': 'Customer A'},
        vendorIdFilter: vid,
      );

      expect(res.entries.length, equals(2));
      expect(res.combinedMaterialTotal, closeTo(205559.74, 0.01));
    });

    testWidgets('8. Payouts tab renders direct ADVANCE_GIVEN & MATERIAL_PAYMENT ledger history without duplicate vp_ rows', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-dhanshree-mob';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND',
        name: 'Dhanshree solar',
        mobile: '8600952048',
        email: '8600952048@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
        status: 'Active',
      );

      final ledgerEntries = [
        SubVendorAccountLedgerEntry(
          id: 'adv-1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 25),
          transactionType: 'ADVANCE_GIVEN',
          category: 'ADVANCE',
          debitAmount: 150000.0,
          referenceNumber: 'UTR-ADV-150',
          paymentMode: 'Bank Transfer',
          particulars: 'Working Capital Advance',
        ),
        SubVendorAccountLedgerEntry(
          id: 'pay-1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 24),
          transactionType: 'MATERIAL_PAYMENT',
          category: 'MATERIAL',
          creditAmount: 200000.0,
          referenceNumber: 'UTR-MAT-200',
          paymentMode: 'NEFT',
          particulars: 'Direct Material Settlement Payment',
        ),
        // Synthetic mirrored vp_ entry must be deduplicated out
        SubVendorAccountLedgerEntry(
          id: 'vp_mirrored_1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 23),
          transactionType: 'ADVANCE_GIVEN',
          category: 'ADVANCE',
          debitAmount: 99999.0,
          referenceNumber: 'MIRROR-99',
          paymentMode: 'Cash',
          particulars: 'Mirrored payout',
        ),
      ];

      final summary = VendorFinancialSummary.compute(
        vendorId: vid,
        vendorCode: 'SIYA-VND',
        vendorName: 'Dhanshree solar',
        assignments: const [],
        allMaterials: const [],
        allPayouts: const [],
        accountLedgerEntries: ledgerEntries,
      );

      expect(summary.combinedPaidAndAdvances, equals(150000.0));
      expect(summary.totalDirectVendorPayments, equals(200000.0));

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedSummary: summary,
            preloadedPayouts: const [],
            preloadedLedgerEntries: ledgerEntries,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final paymentsTab = find.descendant(of: find.byType(TabBar), matching: find.text('Payments'));
      await tester.ensureVisible(paymentsTab);
      await tester.tap(paymentsTab);
      await tester.pumpAndSettle();

      expect(find.text('No payment records yet.'), findsNothing);
      expect(find.textContaining('UTR-ADV-150'), findsOneWidget);
      expect(find.textContaining('UTR-MAT-200'), findsOneWidget);
      expect(find.textContaining('MIRROR-99'), findsNothing);
    });

    test('9. VendorSiteAssignment parses loan sites under customer or consumer_records join without defaulting to Cash', () {
      final loanSiteFromMobileJoin = VendorSiteAssignment.fromJson({
        'id': 'asg-loan-1',
        'vendor_id': 'vnd-1',
        'customer_id': 'cust-1',
        'site_capacity_kw': 3.0,
        'rate_per_kw': 1000.0,
        'payment_type': 'Cash Customer',
        'customer': {
          'name': 'Vipula Khairnar',
          'consumer_no': '0902731273',
          'loan_required': 'Yes',
          'loan_status': 'Sanctioned',
          'total_amount': 210000,
          'paid_amount': 50000,
        },
      });

      expect(loanSiteFromMobileJoin.paymentType, equals('Bank Loan Customer'));
      expect(loanSiteFromMobileJoin.isBankLoan, isTrue);
      expect(loanSiteFromMobileJoin.loanStatus, equals('Sanctioned'));
      expect(loanSiteFromMobileJoin.effectiveSiteAmount, equals(210000.0));
    });

    testWidgets('10. Material Outward tab expands GST breakup and preserves Cancelled status visibility', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-dhanshree-mat';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND',
        name: 'Dhanshree solar',
        mobile: '8600952048',
        email: '8600952048@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
        status: 'Active',
      );

      final outward = SubVendorMaterialOutward(
        id: 'out-1',
        outwardNumber: 'OUT-20261127-0001',
        vendorId: vid,
        vendorName: 'Dhanshree solar',
        outwardDate: DateTime(2026, 11, 27),
        taxSupplyType: 'INTRA_STATE',
        gstMode: 'EXCLUSIVE',
        totalItems: 1,
        totalQuantity: 6.0,
        subtotal: 90294.0,
        totalCgst: 2257.35,
        totalSgst: 2257.35,
        totalGst: 4514.70,
        totalValue: 94808.70,
        status: 'Active',
        items: [
          SubVendorMaterialOutwardItem(
            id: 'oi-1',
            outwardId: 'out-1',
            materialName: 'waree 585w panel',
            unit: 'NOS',
            quantity: 6,
            unitRate: 15049.0,
            baseAmount: 90294.0,
            gstPercentage: 5.0,
            cgstPercentage: 2.5,
            cgstAmount: 2257.35,
            sgstPercentage: 2.5,
            sgstAmount: 2257.35,
            gstAmount: 4514.70,
            totalPrice: 94808.70,
          ),
        ],
      );

      final cancelledOutward = SubVendorMaterialOutward(
        id: 'out-2',
        outwardNumber: 'OUT-20261128-0002',
        vendorId: vid,
        vendorName: 'Dhanshree solar',
        outwardDate: DateTime(2026, 11, 28),
        totalItems: 1,
        totalQuantity: 1.0,
        subtotal: 1000.0,
        totalGst: 50.0,
        totalValue: 1050.0,
        status: 'Cancelled',
        cancellationReason: 'Wrong dispatch quantity',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedOutwards: [outward, cancelledOutward],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final matTab = find.descendant(of: find.byType(TabBar), matching: find.text('Material Outward'));
      await tester.ensureVisible(matTab);
      await tester.tap(matTab);
      await tester.pumpAndSettle();

      expect(find.text('OUT-20261128-0002'), findsOneWidget);
      expect(find.textContaining('Wrong dispatch quantity'), findsOneWidget);

      final listScroll = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(
        find.text('OUT-20261127-0001'),
        120,
        scrollable: listScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('OUT-20261127-0001'), findsOneWidget);

      await tester.tap(find.text('OUT-20261127-0001'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('waree 585w panel'),
        100,
        scrollable: listScroll,
      );
      expect(find.text('waree 585w panel'), findsOneWidget);
      expect(find.textContaining('CGST'), findsWidgets);
    });

    testWidgets('11. My Sites renders flat read-only list ONLY with zero Site Details Screen or Installation Tracking', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-dhanshree-site-out';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND',
        name: 'Dhanshree solar',
        mobile: '8600952048',
        email: '8600952048@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
        status: 'Active',
      );
      final assignment = VendorSiteAssignment(
        id: 'asg-vipula-1234',
        vendorId: vid,
        customerId: 'cust-vipula',
        assignedDate: DateTime(2026, 12, 1),
        siteCapacityKw: 3.0,
        ratePerKw: 1000.0,
        vendorCharges: 3000.0,
        customerName: 'vipula khairnar',
        consumerNo: '0902731273',
        customerAddress: 'Chimthane, Dhule',
        status: 'Assigned',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedAssignments: [assignment],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.textContaining('My Sites'));
      await tester.tap(find.textContaining('My Sites'));
      await tester.pumpAndSettle();

      expect(find.text('vipula khairnar'), findsOneWidget);
      expect(find.textContaining('0902731273'), findsOneWidget);
      expect(find.textContaining('3.0 kW'), findsOneWidget);
      expect(find.textContaining('Chimthane, Dhule'), findsOneWidget);

      // Tapping a site card must NOT open a Site Details sheet or installation actions
      await tester.tap(find.text('vipula khairnar'));
      await tester.pumpAndSettle();

      expect(find.text('Mark Site Work as Completed'), findsNothing);
      expect(find.text('Site Details'), findsNothing);
    });

    testWidgets('12. Ledger shows separated A/B/C accounts and excludes CRM customer cash collections', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-dhanshree-ledger';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND',
        name: 'Dhanshree solar',
        mobile: '8600952048',
        email: '8600952048@vendor.siyasolar.com',
        defaultRatePerKw: 1000.0,
        status: 'Active',
      );
      final ledger = [
        SubVendorAccountLedgerEntry(
          id: 'l-out-1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 20),
          transactionType: 'MATERIAL_OUTWARD',
          category: 'MATERIAL',
          debitAmount: 100000.0,
          referenceNumber: 'OUT-20261120-0001',
          particulars: 'Material Outward Dispatch',
        ),
        SubVendorAccountLedgerEntry(
          id: 'l-pay-1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 21),
          transactionType: 'MATERIAL_PAYMENT',
          category: 'MATERIAL',
          creditAmount: 40000.0,
          referenceNumber: 'UTR-PAY-40',
          particulars: 'Material Payment Received',
        ),
        SubVendorAccountLedgerEntry(
          id: 'l-adv-1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 22),
          transactionType: 'ADVANCE_GIVEN',
          category: 'ADVANCE',
          debitAmount: 25000.0,
          referenceNumber: 'UTR-ADV-25',
          particulars: 'Advance Given',
        ),
        SubVendorAccountLedgerEntry(
          id: 'l-ref-1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 23),
          transactionType: 'ADVANCE_REFUND',
          category: 'ADVANCE',
          creditAmount: 5000.0,
          referenceNumber: 'UTR-REF-05',
          particulars: 'Advance / Deposit Refund Received',
        ),
        // Customer payment mirror entry excluded from pure vendor portal view
        SubVendorAccountLedgerEntry(
          id: 'cp_cust_1',
          vendorId: vid,
          vendorName: 'Dhanshree solar',
          transactionDate: DateTime(2026, 11, 29),
          transactionType: 'MATERIAL_PAYMENT',
          category: 'MATERIAL',
          creditAmount: 120000.0,
          referenceNumber: 'UTR-LOAN-120',
          particulars: 'Bank Loan Credited - vipula khairnar',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedLedgerEntries: ledger,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ledgerTab = find.descendant(of: find.byType(TabBar), matching: find.text('Account Ledger'));
      await tester.ensureVisible(ledgerTab);
      await tester.tap(ledgerTab);
      await tester.pumpAndSettle();

      expect(find.text('A. Material Account'), findsOneWidget);
      expect(find.text('B. Advance / Deposit Account'), findsOneWidget);
      expect(find.text('C. Net Outstanding'), findsOneWidget);
      expect(find.textContaining('UTR-LOAN-120'), findsNothing);
    });

    testWidgets('13. My Sites clearly distinguishes Cash vs Bank Loan sites with working filters', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-cash-loan-test';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND-CL',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar@vendor.siyasolar.com',
        status: 'Active',
      );
      final cashSite = VendorSiteAssignment(
        id: 'asg-cash-1',
        vendorId: vid,
        customerId: 'c-cash-1',
        assignedDate: DateTime(2026, 11, 10),
        siteCapacityKw: 3.0,
        customerName: 'Ramesh Cash Site',
        consumerNo: 'CN-CASH-101',
        paymentType: 'Cash Customer',
        totalCustomerSiteAmount: 180000,
        totalCashReceived: 120000,
        status: 'Assigned',
      );
      final loanSite = VendorSiteAssignment(
        id: 'asg-loan-2',
        vendorId: vid,
        customerId: 'c-loan-2',
        assignedDate: DateTime(2026, 11, 15),
        siteCapacityKw: 5.0,
        customerName: 'Suresh Bank Loan Site',
        consumerNo: 'CN-LOAN-202',
        paymentType: 'Bank Loan Customer',
        loanBankName: 'State Bank of India',
        loanStatus: 'Sanctioned',
        loanSanctionedAmount: 240000,
        totalLoanCredited: 120000,
        totalCustomerSiteAmount: 265000,
        status: 'Assigned',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedAssignments: [cashSite, loanSite],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dashboard shows Assigned Sites (Cash vs Loan) and Cash/Loan counts
      expect(find.text('Assigned Sites (Cash vs Loan)'), findsOneWidget);
      expect(find.text('Cash: 1'), findsOneWidget);
      expect(find.text('Bank Loan: 1'), findsOneWidget);

      // Tap Bank Loan chip on Dashboard to jump straight to filtered My Sites
      await tester.ensureVisible(find.text('Bank Loan: 1'));
      await tester.tap(find.text('Bank Loan: 1'));
      await tester.pumpAndSettle();

      expect(find.text('Suresh Bank Loan Site'), findsOneWidget);
      expect(find.text('Ramesh Cash Site'), findsNothing);
      expect(find.textContaining('State Bank of India'), findsOneWidget);

      // Switch filter to Cash (1)
      await tester.tap(find.text('Cash (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Ramesh Cash Site'), findsOneWidget);
      expect(find.text('Suresh Bank Loan Site'), findsNothing);
    });

    testWidgets('14. Material Outward displays Issue Site and direct Site Material Issues with detail sheet', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-mat-site-issue';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND-MI',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar@vendor.siyasolar.com',
        status: 'Active',
      );
      final site = VendorSiteAssignment(
        id: 'asg-mat-1',
        vendorId: vid,
        customerId: 'cust-mat-1',
        assignedDate: DateTime(2026, 11, 10),
        customerName: 'Prakash Patil',
        consumerNo: '123450001',
        paymentType: 'Bank Loan Customer',
        loanBankName: 'Bank of Maharashtra',
        status: 'Assigned',
      );
      final outward = SubVendorMaterialOutward(
        id: 'out-site-1',
        outwardNumber: 'OUT-20261201-0001',
        vendorId: vid,
        vendorName: 'Omkar Solar',
        assignmentId: 'asg-mat-1',
        outwardDate: DateTime(2026, 12, 1),
        totalItems: 1,
        totalQuantity: 10,
        subtotal: 50000,
        totalGst: 2500,
        totalValue: 52500,
        status: 'Active',
        items: [
          SubVendorMaterialOutwardItem(
            id: 'item-site-1',
            outwardId: 'out-site-1',
            materialName: 'Solar Structure GI',
            unit: 'SET',
            quantity: 10,
            unitRate: 5000,
            baseAmount: 50000,
            gstPercentage: 5,
            gstAmount: 2500,
            totalPrice: 52500,
          ),
        ],
      );
      final directIssue = VendorMaterialTransaction(
        id: 'vmt-direct-1',
        assignmentId: 'asg-mat-1',
        vendorId: vid,
        customerId: 'cust-mat-1',
        transactionType: 'ISSUE',
        transactionDate: DateTime(2026, 12, 2),
        itemName: 'Growatt 5kW Inverter',
        itemCategory: 'INVERTER',
        gstRate: 5,
        quantity: 1,
        unitRate: 40000,
        taxableAmount: 40000,
        gstAmount: 2000,
        totalAmount: 42000,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedAssignments: [site],
            preloadedOutwards: [outward],
            preloadedMaterials: [directIssue],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final matTab = find.descendant(of: find.byType(TabBar), matching: find.text('Material Outward'));
      await tester.ensureVisible(matTab);
      await tester.tap(matTab);
      await tester.pumpAndSettle();

      // Outward card displays Issue Site enriched from assignment
      expect(find.textContaining('Issue Site: Prakash Patil (123450001)'), findsWidgets);
      expect(find.textContaining('Direct Site Material Issues (1)'), findsOneWidget);

      // Tap direct site issue to open full details modal
      await tester.ensureVisible(find.text('Growatt 5kW Inverter (ISSUE)'));
      await tester.tap(find.text('Growatt 5kW Inverter (ISSUE)'));
      await tester.pumpAndSettle();
      expect(find.text('Prakash Patil'), findsWidgets);
      expect(find.text('INVERTER'), findsOneWidget);
    });

    testWidgets('15. Payments, Customer Payments, and Bank Master Ledger open details on tap', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-tap-details';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND-TD',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar@vendor.siyasolar.com',
        bankName: 'HDFC Bank',
        accountNumber: '501000123456',
        ifscCode: 'HDFC0001234',
        status: 'Active',
      );
      final site = VendorSiteAssignment(
        id: 'asg-td-1',
        vendorId: vid,
        customerId: 'cust-td-1',
        assignedDate: DateTime(2026, 11, 1),
        customerName: 'Neha Deshmukh',
        consumerNo: '88887777',
        paymentType: 'Bank Loan Customer',
        loanBankName: 'State Bank of India',
        loanApplicationId: 'SBI-APP-99',
        totalCustomerSiteAmount: 210000,
        status: 'Assigned',
      );
      final payout = VendorPayout(
        id: 'vp-1',
        vendorId: vid,
        assignmentId: 'asg-td-1',
        payoutDate: DateTime(2026, 11, 20),
        amount: 50000,
        paymentMode: 'NEFT/RTGS',
        referenceNumber: 'UTR-PAY-901',
        bankName: 'ICICI Bank',
      );
      final ledger = [
        SubVendorAccountLedgerEntry(
          id: 'pay-td-1',
          vendorId: vid,
          vendorName: 'Omkar Solar',
          transactionDate: DateTime(2026, 11, 20),
          transactionType: 'MATERIAL_PAYMENT',
          category: 'MATERIAL',
          creditAmount: 50000,
          referenceNumber: 'UTR-PAY-901',
          referenceId: 'vp-1',
          paymentMode: 'NEFT/RTGS',
          particulars: 'Material Settlement NEFT',
        ),
      ];
      final custPay = VendorCustomerPayment(
        id: 'cp-td-1',
        assignmentId: 'asg-td-1',
        vendorId: vid,
        customerId: 'cust-td-1',
        paymentType: 'BANK_LOAN',
        paymentStage: 'LOAN_CREDIT',
        amount: 150000,
        paymentDate: DateTime(2026, 11, 22),
        paymentMode: 'NEFT/RTGS',
        referenceNumber: 'SBI-DISB-77',
        bankName: 'State Bank of India',
        loanApplicationId: 'SBI-APP-99',
        customerName: 'Neha Deshmukh',
        consumerNo: '88887777',
        status: 'Approved',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedAssignments: [site],
            preloadedPayouts: [payout],
            preloadedLedgerEntries: ledger,
            preloadedCustomerPayments: [custPay],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Payments tab tap opens detail sheet with Bank Name
      final payTab = find.descendant(of: find.byType(TabBar), matching: find.text('Payments'));
      await tester.ensureVisible(payTab);
      await tester.tap(payTab);
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('UTR-PAY-901').first);
      await tester.pumpAndSettle();
      expect(find.text('ICICI Bank'), findsWidgets);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // 2. Customer Payments tab tap opens detail sheet with Loan App ID
      final custTab = find.descendant(of: find.byType(TabBar), matching: find.text('Customer Payments'));
      await tester.ensureVisible(custTab);
      await tester.tap(custTab);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.textContaining('Neha Deshmukh').first);
      await tester.tap(find.textContaining('Neha Deshmukh').first);
      await tester.pumpAndSettle();
      expect(find.text('SBI-APP-99'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // 3. Account Ledger tab shows Bank Master Ledger & taps entry for details
      final ledgerTab = find.descendant(of: find.byType(TabBar), matching: find.text('Account Ledger'));
      await tester.ensureVisible(ledgerTab);
      await tester.tap(ledgerTab);
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('Bank Master Ledger & Mode Summary'), findsOneWidget);
      expect(find.textContaining('HDFC Bank'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Material Settlement NEFT'));
      await tester.pumpAndSettle();
      expect(find.text('Account Category'), findsOneWidget);
    });

    testWidgets('16. Site Issues combines Direct Site Issues and Site-linked Outwards (via assignment or remarks)', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-site-issues-all';
      final testVendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND-SI',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar@vendor.siyasolar.com',
        status: 'Active',
      );
      final site1 = VendorSiteAssignment(
        id: 'asg-si-1',
        vendorId: vid,
        customerId: 'cust-si-1',
        assignedDate: DateTime(2026, 11, 1),
        customerName: 'Raju Chaudhari',
        consumerNo: '99110022',
        paymentType: 'Cash Customer',
        status: 'Assigned',
      );
      final site2 = VendorSiteAssignment(
        id: 'asg-si-2',
        vendorId: vid,
        customerId: 'cust-si-2',
        assignedDate: DateTime(2026, 11, 5),
        customerName: 'Kiran Sonawane',
        consumerNo: '88220033',
        paymentType: 'Bank Loan Customer',
        status: 'Assigned',
      );
      final directIssue = VendorMaterialTransaction(
        id: 'vmt-si-1',
        assignmentId: 'asg-si-1',
        vendorId: vid,
        customerId: 'cust-si-1',
        transactionType: 'ISSUE',
        transactionDate: DateTime(2026, 11, 12),
        itemName: 'Solis 3kW Inverter',
        itemCategory: 'INVERTER',
        quantity: 1,
        unitRate: 30000,
        taxableAmount: 30000,
        gstAmount: 1500,
        totalAmount: 31500,
      );
      final outwardLinked = SubVendorMaterialOutward(
        id: 'out-si-1',
        outwardNumber: 'OUT-20261114-0001',
        vendorId: vid,
        vendorName: 'Omkar Solar',
        assignmentId: 'asg-si-1',
        outwardDate: DateTime(2026, 11, 14),
        totalItems: 1,
        totalQuantity: 6,
        totalValue: 60000,
        status: 'Active',
      );
      final outwardViaRemarks = SubVendorMaterialOutward(
        id: 'out-si-2',
        outwardNumber: 'OUT-20261116-0002',
        vendorId: vid,
        vendorName: 'Omkar Solar',
        outwardDate: DateTime(2026, 11, 16),
        totalItems: 1,
        totalQuantity: 4,
        totalValue: 40000,
        remarks: 'Issued for Site Consumer 88220033 Kiran Sonawane',
        status: 'Active',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: testVendor,
            preloadedAssignments: [site1, site2],
            preloadedMaterials: [directIssue],
            preloadedOutwards: [outwardLinked, outwardViaRemarks],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final matTab = find.descendant(of: find.byType(TabBar), matching: find.text('Material Outward'));
      await tester.ensureVisible(matTab);
      await tester.tap(matTab);
      await tester.pumpAndSettle();

      expect(find.text('Site Issues (3)'), findsOneWidget);
      await tester.tap(find.text('Site Issues (3)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Solis 3kW Inverter'), findsOneWidget);
      final siteListScroll = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(
        find.textContaining('OUT-20261116-0002 • Kiran Sonawane'),
        150,
        scrollable: siteListScroll,
      );
      expect(find.textContaining('OUT-20261116-0002 • Kiran Sonawane'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('OUT-20261114-0001 • Raju Chaudhari'),
        150,
        scrollable: siteListScroll,
      );
      expect(find.textContaining('OUT-20261114-0001 • Raju Chaudhari'), findsOneWidget);
    });

    test('17. SubVendorQuotationSyncHelper produces exact 70:30 GST & app-wide table payloads', () {
      final sync = SubVendorQuotationSyncHelper.compute(
        quotationTotalAmount: 210000.0,
        paymentType: 'Bank Loan Customer',
        siteCapacityKw: SubVendorQuotationSyncHelper.parseCapacityKw('3.5 kW'),
        ratePerKw: 12000.0,
        customerPaidAmount: 21000.0,
        refQuotationNo: 'SIYA-Q-2026-999',
        loanBankName: 'State Bank of India',
        loanSanctionedAmount: 180000.0,
      );

      final expectedBreakdown = SolarQuotationGstBreakdown.calculate(210000.0);
      expect(sync.quotationTotalAmount, 210000.0);
      expect(sync.isBankLoan, isTrue);
      expect(sync.normalizedPaymentType, 'Bank Loan Customer');
      expect(sync.expectedLoanAmount, 189000.0);
      expect(sync.remaining10Percent, 21000.0);
      expect(sync.loanShortfall, 9000.0);
      expect(sync.customerOutstanding, 189000.0);
      expect(sync.customerPaymentStatus, 'Partial');
      expect(sync.taxableAmount, SubVendorFinancialEngine.round2(expectedBreakdown.totalTaxableValue));
      expect(sync.gstAmount, SubVendorFinancialEngine.round2(expectedBreakdown.totalGstIncluded));
      expect(sync.siteCapacityKw, 3.5);

      final asgMap = sync.toAssignmentUpdateMap();
      expect(asgMap['quotation_total_amount'], 210000.0);
      expect(asgMap['total_customer_site_amount'], 210000.0);
      expect(asgMap['expected_loan_amount'], 189000.0);
      expect(asgMap['remaining_10_percent'], 21000.0);
      expect(asgMap['ref_quotation_no'], 'SIYA-Q-2026-999');

      final crMap = sync.toConsumerRecordUpdateMap();
      expect(crMap['total_amount'], 210000.0);
      expect(crMap['pending_amount'], 189000.0);
      expect(crMap['payment_status'], 'Partial');
      expect(crMap['loan_required'], 'Yes');
      expect(crMap['system_capacity'], '3.50 kW');

      final cqMap = sync.toCustomerQuotationUpdateMap();
      expect(cqMap['grand_total'], 210000.0);
      expect(cqMap['bank_loan_amount'], 189000.0);
      expect(cqMap['customer_contribution'], 21000.0);
      expect(cqMap['quotation_no'], 'SIYA-Q-2026-999');

      final stMap = sync.toUnapprovedSettlementUpdateMap();
      expect(stMap['total_quotation'], 210000.0);
      expect(stMap['expected_loan_amount'], 189000.0);
      expect(stMap['loan_difference_amount'], 21000.0);
      expect(stMap['taxable_revenue'], sync.taxableAmount);
      expect(stMap['output_gst_liability'], sync.gstAmount);
    });

    testWidgets('18. Dashboard menu shortcuts open exact tabs and My Sites displays Ref Quote & 70:30 Taxable/GST', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final quoteVendor = SubVendor(
        id: 'vnd-quote-test',
        vendorCode: 'SIYA-VND-Q',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar@vendor.siyasolar.com',
        status: 'Active',
      );
      final siteWithQuote = VendorSiteAssignment(
        id: 'asg-quote-1',
        vendorId: quoteVendor.id,
        customerId: 'cust-quote-1',
        customerName: 'Prakash Kulkarni',
        consumerNo: '7766554433',
        siteCapacityKw: 5.0,
        ratePerKw: 1000.0,
        vendorCharges: 5000.0,
        paymentType: 'Bank Loan Customer',
        loanBankName: 'Bank of Maharashtra',
        refQuotationNo: 'SIYA-Q-2026-505',
        quotationTotalAmount: 300000.0,
        totalCustomerSiteAmount: 300000.0,
        assignedDate: DateTime(2026, 11, 20),
      );
      final custPay = VendorCustomerPayment(
        id: 'cp-quote-1',
        assignmentId: 'asg-quote-1',
        vendorId: quoteVendor.id,
        customerId: 'cust-quote-1',
        consumerNo: '7766554433',
        customerName: 'Prakash Kulkarni',
        paymentType: 'CASH',
        paymentStage: 'PARTIAL',
        paymentMode: 'UPI',
        amount: 30000.0,
        paymentDate: DateTime(2026, 11, 21),
        referenceNumber: 'RCP-505',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: quoteVendor,
            preloadedAssignments: [siteWithQuote],
            preloadedCustomerPayments: [custPay],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll vertical ListView until Customer Payments shortcut chip is built & visible, then tap
      final verticalScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ).first;
      final cpChip = find.textContaining('Customer Payments (1)');
      await tester.scrollUntilVisible(cpChip, 200, scrollable: verticalScroll);
      await tester.pumpAndSettle();
      await tester.tap(cpChip);
      await tester.pumpAndSettle();
      expect(find.textContaining('RCP-505'), findsOneWidget);

      // Jump to My Sites via TabBar and verify Ref Quotation No & 70:30 Taxable/GST display
      final sitesTab = find.descendant(of: find.byType(TabBar), matching: find.text('My Sites (1)'));
      await tester.ensureVisible(sitesTab);
      await tester.tap(sitesTab);
      await tester.pumpAndSettle();

      expect(find.textContaining('Quotation Ref: SIYA-Q-2026-505'), findsOneWidget);
      expect(find.textContaining('Taxable (70:30):'), findsOneWidget);
    });

    test('19. VendorFinancialSummary calculates GST Output vs Input, Net GST Payable, and Per-kW Charges cleanly', () {
      const vid = 'vnd-fin-19';
      final siteA = VendorSiteAssignment(
        id: 'asg-fin-1',
        vendorId: vid,
        customerId: 'cust-fin-1',
        customerName: 'Ramesh Shinde',
        consumerNo: '100200300',
        siteCapacityKw: 4.0,
        ratePerKw: 1500.0,
        vendorCharges: 6000.0,
        paymentType: 'Cash Customer',
        quotationTotalAmount: 210000.0,
        totalCustomerSiteAmount: 210000.0,
        assignedDate: DateTime(2026, 11, 10),
      );
      final matSite = VendorMaterialTransaction(
        id: 'mat-fin-1',
        vendorId: vid,
        assignmentId: 'asg-fin-1',
        customerId: 'cust-fin-1',
        transactionType: 'ISSUE',
        transactionDate: DateTime(2026, 11, 11),
        itemName: '550W Solar Panels',
        itemCategory: 'SOLAR_PANEL',
        quantity: 8,
        unitRate: 10000,
        gstRate: 5.0,
        taxableAmount: 80000,
        gstAmount: 4000,
        totalAmount: 84000,
        isItcEligible: true,
      );
      final outwardUnalloc = SubVendorMaterialOutward(
        id: 'out-fin-1',
        outwardNumber: 'OUT-20261112-0009',
        vendorId: vid,
        vendorName: 'Omkar Solar',
        outwardDate: DateTime(2026, 11, 12),
        totalItems: 1,
        totalQuantity: 2,
        subtotal: 20000,
        totalGst: 3600,
        totalValue: 23600,
        status: 'Active',
      );

      final summary = VendorFinancialSummary.compute(
        vendorId: vid,
        vendorCode: 'VND-19',
        vendorName: 'Omkar Solar',
        assignments: [siteA],
        allMaterials: [matSite],
        allPayouts: const [],
        materialOutwards: [outwardUnalloc],
      );

      final expected7030 = SolarQuotationGstBreakdown.calculate(210000.0);
      expect(summary.totalCapacityKw, 4.0);
      expect(summary.totalVendorCharges, 6000.0);
      expect(summary.averageRatePerKw, 1500.0);
      expect(summary.totalOutputGst, SubVendorFinancialEngine.round2(expected7030.totalGstIncluded));
      expect(summary.totalEligibleInputGst, 4000.0);
      expect(summary.totalOutwardInputGst, 3600.0);
      expect(summary.totalCombinedInputGst, 7600.0);
      expect(
        summary.estimatedNetGstPayable,
        SubVendorFinancialEngine.round2(summary.totalOutputGst - 7600.0),
      );
      expect(summary.excessInputGstCredit, 0.0);
    });

    testWidgets('20. Mobile Dashboard shows Amount Pending banner, GST Input/Output card & Per-kW Charges Statement', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const vid = 'vnd-dash-20';
      final vendor = SubVendor(
        id: vid,
        vendorCode: 'SIYA-VND-20',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar20@vendor.siyasolar.com',
        status: 'Active',
      );
      final site = VendorSiteAssignment(
        id: 'asg-20',
        vendorId: vid,
        customerId: 'cust-20',
        customerName: 'Vijay Deshmukh',
        consumerNo: '5544332211',
        siteCapacityKw: 5.0,
        ratePerKw: 1200.0,
        vendorCharges: 6000.0,
        paymentType: 'Cash Customer',
        quotationTotalAmount: 300000.0,
        totalCustomerSiteAmount: 300000.0,
        assignedDate: DateTime(2026, 11, 15),
      );
      final outward = SubVendorMaterialOutward(
        id: 'out-20',
        outwardNumber: 'OUT-20261116-0020',
        vendorId: vid,
        vendorName: 'Omkar Solar',
        assignmentId: 'asg-20',
        outwardDate: DateTime(2026, 11, 16),
        totalItems: 1,
        totalQuantity: 5,
        subtotal: 100000,
        totalGst: 5000,
        totalValue: 105000,
        status: 'Active',
        items: const [
          SubVendorMaterialOutwardItem(
            id: 'oi-20',
            outwardId: 'out-20',
            materialName: 'Mono PERC Panel',
            quantity: 5,
            unitRate: 20000,
            gstPercentage: 5.0,
            gstMode: 'EXCLUSIVE',
            taxSupplyType: 'INTRA_STATE',
            taxCategory: 'TAXABLE',
            baseAmount: 100000,
            gstAmount: 5000,
            cgstPercentage: 2.5,
            cgstAmount: 2500,
            sgstPercentage: 2.5,
            sgstAmount: 2500,
            totalPrice: 105000,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: vendor,
            preloadedAssignments: [site],
            preloadedOutwards: [outward],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify top Pending Amount & Balance Summary hero banner renders immediately
      expect(find.text('Amount Pending & Balance Summary'), findsOneWidget);
      expect(find.textContaining('Per-kW Charges:'), findsOneWidget);

      // Scroll vertical ListView to GST Input/Output & Per-kW Charges Statement cards
      final verticalScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ).first;
      final gstTitle = find.text('GST Input vs Output & Payable');
      await tester.scrollUntilVisible(gstTitle, 200, scrollable: verticalScroll);
      await tester.pumpAndSettle();
      expect(gstTitle, findsOneWidget);
      expect(find.text('Output GST (70:30 Quotation)'), findsOneWidget);
      expect(find.text('Input GST (ITC Given)'), findsOneWidget);

      final perKwTitle = find.text('Per-kW Charges Statement');
      await tester.scrollUntilVisible(perKwTitle, 200, scrollable: verticalScroll);
      await tester.pumpAndSettle();
      expect(perKwTitle, findsOneWidget);
      expect(find.textContaining('5.00 kW'), findsWidgets);

      // Tap Per-kW Charges Statement card & verify full breakdown modal opens
      await tester.tap(perKwTitle);
      await tester.pumpAndSettle();
      expect(find.text('Vijay Deshmukh (5544332211)'), findsOneWidget);
    });

    testWidgets('21. AdminSubVendorEntryScreen supports Material Outward & Direct Site Issue entry on Android', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final v = SubVendor(
        id: 'vnd-admin-21',
        vendorCode: 'SIYA-VND-21',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'omkar21@vendor.siyasolar.com',
        status: 'Active',
      );
      final s = VendorSiteAssignment(
        id: 'asg-admin-21',
        vendorId: v.id,
        customerId: 'cust-admin-21',
        customerName: 'Anil Kulkarni',
        consumerNo: '6677889900',
        siteCapacityKw: 4.0,
        ratePerKw: 1000.0,
        vendorCharges: 4000.0,
        paymentType: 'Cash Customer',
        quotationTotalAmount: 220000.0,
        assignedDate: DateTime(2026, 11, 22),
      );
      const m = MaterialMasterItem(
        id: 'mat-m-21',
        itemName: 'Waaree 550W Panel',
        unit: 'NOS',
        category: 'SOLAR_PANEL',
        defaultRate: 12000.0,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminSubVendorEntryScreen(
            preloadedVendors: [v],
            preloadedAssignments: [s],
            preloadedMasterItems: const [m],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Admin — Sub-Vendor Material Entry'), findsOneWidget);
      expect(find.textContaining('Omkar Solar (SIYA-VND-21)'), findsWidgets);
      final outwardSaveBtn = find.text('Save Material Outward');
      await tester.scrollUntilVisible(
        outwardSaveBtn,
        200,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
      );
      await tester.pumpAndSettle();
      expect(outwardSaveBtn, findsOneWidget);

      // Switch to Site Issue/Return tab and verify fields
      await tester.tap(find.text('Site Issue/Return'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Anil Kulkarni (6677889900)'), findsOneWidget);
      final directSaveBtn = find.text('Save Site Material Entry');
      await tester.scrollUntilVisible(
        directSaveBtn,
        200,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
      );
      await tester.pumpAndSettle();
      expect(directSaveBtn, findsOneWidget);
    });

    test('22. Form 1 validateOutwardRequest enforces available stock & edit reason cleanly', () {
      const panel = MaterialMasterItem(
        id: 'mat-panel-1',
        itemCode: 'MAT-SOL-001',
        itemName: '550W Solar Panel',
        unit: 'NOS',
        category: 'SOLAR_PANEL',
        defaultRate: 12000,
        availableStock: 10,
      );

      // Exceeding stock throws ArgumentError
      expect(
        () => AdminSubVendorService.validateOutwardRequest(
          vendorId: 'v-1',
          catalog: const [panel],
          items: const [
            OutwardDispatchItemDraft(
              materialId: 'mat-panel-1',
              itemCode: 'MAT-SOL-001',
              materialName: '550W Solar Panel',
              quantity: 12,
              unitRate: 12000,
              gstPercentage: 5,
            ),
          ],
        ),
        throwsArgumentError,
      );

      // On edit, prior outward qty (5) + current stock (10) = 15 allowed; empty edit reason throws
      final existing = SubVendorMaterialOutward(
        id: 'out-e-1',
        outwardNumber: 'OUT-20261204-0001',
        vendorId: 'v-1',
        vendorName: 'Vendor 1',
        outwardDate: DateTime(2026, 12, 4),
        items: const [
          SubVendorMaterialOutwardItem(
            id: 'oi-1',
            outwardId: 'out-e-1',
            materialId: 'mat-panel-1',
            itemCode: 'MAT-SOL-001',
            materialName: '550W Solar Panel',
            quantity: 5,
            unitRate: 12000,
            gstPercentage: 5,
          ),
        ],
      );

      expect(
        () => AdminSubVendorService.validateOutwardRequest(
          vendorId: 'v-1',
          catalog: const [panel],
          editingExisting: existing,
          editReason: '',
          items: const [
            OutwardDispatchItemDraft(
              materialId: 'mat-panel-1',
              itemCode: 'MAT-SOL-001',
              materialName: '550W Solar Panel',
              quantity: 14,
              unitRate: 12000,
              gstPercentage: 5,
            ),
          ],
        ),
        throwsArgumentError,
      );

      AdminSubVendorService.validateOutwardRequest(
        vendorId: 'v-1',
        catalog: const [panel],
        editingExisting: existing,
        editReason: 'Quantity adjusted by Admin',
        items: const [
          OutwardDispatchItemDraft(
            materialId: 'mat-panel-1',
            itemCode: 'MAT-SOL-001',
            materialName: '550W Solar Panel',
            quantity: 14,
            unitRate: 12000,
            gstPercentage: 5,
          ),
        ],
      );
    });

    test('23. Form 2 outstanding qty check & Receipt Ack zero-financial-impact rule work cleanly', () {
      final outward = SubVendorMaterialOutward(
        id: 'out-ret-1',
        outwardNumber: 'OUT-20261201-0001',
        vendorId: 'v-2',
        vendorName: 'Vendor 2',
        outwardDate: DateTime(2026, 12, 1),
        items: const [
          SubVendorMaterialOutwardItem(
            id: 'oi-r1',
            outwardId: 'out-ret-1',
            materialName: '550W Solar Panel',
            quantity: 10,
            unitRate: 12000,
            gstPercentage: 5,
          ),
        ],
      );

      final ackTx = VendorMaterialTransaction.create(
        assignmentId: 'a-1',
        vendorId: 'v-2',
        customerId: 'c-1',
        transactionType: 'RECEIPT',
        entryKind: 'RECEIPT_ACK',
        outwardId: 'out-ret-1',
        itemName: '550W Solar Panel',
        itemCategory: 'SOLAR_PANEL',
        quantity: 6,
        unitRate: 12000,
        gstRate: 5,
      );
      final retTx = VendorMaterialTransaction.create(
        assignmentId: 'a-1',
        vendorId: 'v-2',
        customerId: 'c-1',
        transactionType: 'RETURN',
        entryKind: 'PHYSICAL_RETURN',
        outwardId: 'out-ret-1',
        itemName: '550W Solar Panel',
        itemCategory: 'SOLAR_PANEL',
        quantity: 2,
        unitRate: 12000,
        gstRate: 5,
      );
      final cancelledRet = retTx.copyWith(id: 'cancel-1', status: 'Cancelled', quantity: 5);

      // Receipt Ack has 0 taxable/GST/total & is ignored by classifySiteMaterialsGst
      expect(ackTx.taxableAmount, 0.0);
      expect(ackTx.gstAmount, 0.0);
      final breakdown = SubVendorFinancialEngine.classifySiteMaterialsGst([
        ackTx,
        retTx,
        cancelledRet,
      ]);
      // Only active PHYSICAL_RETURN (-2 * 12000 = -24000, GST -1200) is counted; cancelled & receipt ack excluded
      expect(breakdown.totalTaxable, -24000.0);
      expect(breakdown.totalInvoiceGst, -1200.0);

      // Outstanding for further Receipt Ack: 10 - (6 ack + 2 return) = 2.0
      final remAck = AdminSubVendorService.computeOutstandingDispatchQty(
        entryKind: 'RECEIPT_ACK',
        vendorId: 'v-2',
        itemName: '550W Solar Panel',
        outwardId: 'out-ret-1',
        outwards: [outward],
        existingTxs: [ackTx, retTx, cancelledRet],
      );
      expect(remAck, 2.0);

      // Outstanding for Physical Return: 10 - 2 returned = 8.0
      final remRet = AdminSubVendorService.computeOutstandingDispatchQty(
        entryKind: 'PHYSICAL_RETURN',
        vendorId: 'v-2',
        itemName: '550W Solar Panel',
        outwardId: 'out-ret-1',
        outwards: [outward],
        existingTxs: [ackTx, retTx, cancelledRet],
      );
      expect(remRet, 8.0);
    });

    test('24. Form 5 site assignment prevents duplicate active assignment & flags reassignment', () {
      final existing = [
        VendorSiteAssignment(
          id: 'asg-1',
          vendorId: 'v-1',
          vendorName: 'Vendor A',
          customerId: 'cust-1',
          assignedDate: DateTime(2026, 12, 1),
          status: 'Assigned',
        ),
        VendorSiteAssignment(
          id: 'asg-old',
          vendorId: 'v-1',
          vendorName: 'Vendor A',
          customerId: 'cust-2',
          assignedDate: DateTime(2026, 11, 1),
          status: 'Cancelled',
        ),
      ];

      final dupCheck = AdminSubVendorService.classifySiteAssignment(
        vendorId: 'v-1',
        customerId: 'cust-1',
        allAssignments: existing,
      );
      expect(dupCheck.kind, SiteAssignmentCheckKind.duplicateSameVendor);

      final reassignCheck = AdminSubVendorService.classifySiteAssignment(
        vendorId: 'v-2',
        customerId: 'cust-1',
        allAssignments: existing,
      );
      expect(reassignCheck.kind, SiteAssignmentCheckKind.reassignOtherVendor);
      expect(reassignCheck.conflictingAssignment?.id, 'asg-1');

      final freshCheck = AdminSubVendorService.classifySiteAssignment(
        vendorId: 'v-1',
        customerId: 'cust-2',
        allAssignments: existing,
      );
      expect(freshCheck.kind, SiteAssignmentCheckKind.freshOrReactivate);
    });

    test('25. Admin role authorization blocks Sub-Vendors & Staff', () async {
      await AdminSubVendorService.requireAdminRole(explicitRole: 'admin');
      await AdminSubVendorService.requireAdminRole(explicitRole: 'super_admin');
      await AdminSubVendorService.requireAdminRole(explicitRole: 'owner');

      await expectLater(
        AdminSubVendorService.requireAdminRole(explicitRole: 'sub_vendor'),
        throwsStateError,
      );
      await expectLater(
        AdminSubVendorService.requireAdminRole(explicitRole: 'vendor'),
        throwsStateError,
      );
      await expectLater(
        AdminSubVendorService.requireAdminRole(explicitRole: 'staff'),
        throwsStateError,
      );
    });

    testWidgets('26. AdminSubVendorHubScreen enforces Admin gate and renders all 6 entry modules', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(home: AdminSubVendorHubScreen(roleOverrideForTest: 'sub_vendor')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unauthorized'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(home: AdminSubVendorHubScreen(roleOverrideForTest: 'admin')),
      );
      await tester.pumpAndSettle();
      expect(find.text('1. Material Outward Entry'), findsOneWidget);
      expect(find.text('2. Material Received / Return'), findsOneWidget);
      expect(find.text('3. Customer Payment Entry'), findsOneWidget);
      expect(find.text('4. Sub-Vendor Payment Entry'), findsOneWidget);
      expect(find.text('5. Site Assignment Entry'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('6. Advance / Deposit Entry'), 200);
      await tester.pumpAndSettle();
      expect(find.text('6. Advance / Deposit Entry'), findsOneWidget);
    });

    testWidgets('27. Forms 1 & 2 render multi-item outward and Receipt Ack vs Physical Return on Android', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final v = SubVendor(
        id: 'v-27',
        vendorCode: 'SIYA-VND-27',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'v27@vendor.siyasolar.com',
        status: 'Active',
      );
      final s = VendorSiteAssignment(
        id: 'asg-27',
        vendorId: v.id,
        customerId: 'c-27',
        customerName: 'Ramesh Jadhav',
        consumerNo: 'CN-27',
        assignedDate: DateTime(2026, 12, 1),
        status: 'Assigned',
      );
      const m = MaterialMasterItem(
        id: 'mat-27',
        itemCode: 'MAT-SOL-027',
        itemName: '550W Mono PERC',
        unit: 'NOS',
        category: 'SOLAR_PANEL',
        defaultRate: 12000,
        availableStock: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminMaterialOutwardScreen(
            preloadedVendors: [v],
            preloadedAssignments: [s],
            preloadedCatalog: const [m],
            preloadedOutwards: const [],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1. Material Outward Entry'), findsOneWidget);
      expect(find.text('Add Material'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: AdminMaterialReceiptReturnScreen(
            preloadedVendors: [v],
            preloadedAssignments: [s],
            preloadedOutwards: const [],
            preloadedTransactions: const [],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2. Material Received / Return'), findsOneWidget);
      expect(find.text('Receipt Ack.'), findsOneWidget);
      expect(find.text('Physical Return'), findsOneWidget);
    });

    testWidgets('28. Forms 3 & 4 render Customer Payment & Sub-Vendor Payment forms cleanly', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final v = SubVendor(
        id: 'v-28',
        vendorCode: 'SIYA-VND-28',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'v28@vendor.siyasolar.com',
        status: 'Active',
      );
      final s = VendorSiteAssignment(
        id: 'asg-28',
        vendorId: v.id,
        vendorName: 'Omkar Solar',
        customerId: 'c-28',
        customerName: 'Suresh Pawar',
        consumerNo: 'CN-28',
        quotationTotalAmount: 200000,
        assignedDate: DateTime(2026, 12, 1),
        status: 'Assigned',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminCustomerPaymentEntryScreen(
            preloadedAssignments: [s],
            preloadedPayments: const [],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('3. Customer Payment Entry'), findsOneWidget);
      expect(find.textContaining('Suresh Pawar'), findsWidgets);
      expect(find.text('Cash / Customer Direct'), findsOneWidget);
      expect(find.text('Bank Loan Credit'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: AdminVendorPayoutEntryScreen(
            preloadedVendors: [v],
            preloadedAssignments: [s],
            preloadedPayouts: const [],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4. Sub-Vendor Payment Entry'), findsOneWidget);
      expect(find.text('Site Work Payout'), findsOneWidget);
    });

    testWidgets('29. Forms 5 & 6 render Site Assignment & Advance Ledger forms cleanly', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final v = SubVendor(
        id: 'v-29',
        vendorCode: 'SIYA-VND-29',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'v29@vendor.siyasolar.com',
        status: 'Active',
      );
      const cust = ConsumerSiteOption(
        id: 'c-29',
        name: 'Mahesh Mali',
        consumerNo: 'CN-29',
        capacityKw: 3.0,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminSiteAssignmentEntryScreen(
            preloadedVendors: [v],
            preloadedCustomers: const [cust],
            preloadedAssignments: const [],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('5. Site Assignment Entry'), findsOneWidget);
      expect(find.text('Assign Site'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: AdminAdvanceDepositEntryScreen(
            preloadedVendors: [v],
            preloadedAdvanceEntries: const [],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('6. Advance / Deposit Entry'), findsOneWidget);
      expect(find.text('Advance Given'), findsOneWidget);
      expect(find.text('Refund Received'), findsOneWidget);
    });

    testWidgets('30. My Sites & Admin Assignments accurately filter sites without issued material', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final v = SubVendor(
        id: 'v-30',
        vendorCode: 'SIYA-VND-30',
        name: 'Omkar Solar',
        mobile: '9876543210',
        email: 'v30@vendor.siyasolar.com',
        status: 'Active',
      );
      final siteWithMat = VendorSiteAssignment(
        id: 'asg-30-yes',
        vendorId: v.id,
        vendorName: v.name,
        customerId: 'c-30-yes',
        customerName: 'Issued Material Site',
        consumerNo: 'CN-YES-30',
        assignedDate: DateTime(2026, 12, 1),
        status: 'Assigned',
      );
      final siteWithoutMat = VendorSiteAssignment(
        id: 'asg-30-no',
        vendorId: v.id,
        vendorName: v.name,
        customerId: 'c-30-no',
        customerName: 'Unissued Material Site',
        consumerNo: 'CN-NO-30',
        assignedDate: DateTime(2026, 12, 2),
        status: 'Assigned',
      );
      final issuedOutward = SubVendorMaterialOutward(
        id: 'out-30',
        outwardNumber: 'OUT-20261202-0030',
        vendorId: v.id,
        vendorName: v.name,
        assignmentId: siteWithMat.id,
        outwardDate: DateTime(2026, 12, 2),
        totalItems: 1,
        totalQuantity: 5,
        totalValue: 50000,
        status: 'Active',
      );

      expect(
        SubVendorFinancialEngine.hasSiteMaterialIssued(siteWithMat, outwards: [issuedOutward]),
        isTrue,
      );
      expect(
        SubVendorFinancialEngine.hasSiteMaterialIssued(siteWithoutMat, outwards: [issuedOutward]),
        isFalse,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: v,
            preloadedAssignments: [siteWithMat, siteWithoutMat],
            preloadedOutwards: [issuedOutward],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sitesTab = find.descendant(of: find.byType(TabBar), matching: find.textContaining('My Sites'));
      await tester.ensureVisible(sitesTab);
      await tester.tap(sitesTab);
      await tester.pumpAndSettle();

      final noMatChip = find.text('No Material (1)');
      expect(noMatChip, findsOneWidget);
      await tester.ensureVisible(noMatChip);
      await tester.tap(noMatChip);
      await tester.pumpAndSettle();

      expect(find.text('Unissued Material Site'), findsOneWidget);
      expect(find.text('Issued Material Site'), findsNothing);

      // Admin Site Assignment History tab also filters Material Not Issued (1)
      await tester.pumpWidget(
        MaterialApp(
          home: AdminSiteAssignmentEntryScreen(
            preloadedVendors: [v],
            preloadedCustomers: const [],
            preloadedAssignments: [siteWithMat, siteWithoutMat],
            preloadedOutwards: [issuedOutward],
            skipRoleGateForTest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Assignments (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Material Not Issued (1)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Unissued Material Site'), findsOneWidget);
      expect(find.textContaining('Issued Material Site'), findsNothing);
    });

    testWidgets('31. My Profile displays expanded KYC/bank/sites fields & threaded Query messages', (tester) async {
      final v = SubVendor(
        id: 'v-31',
        vendorCode: 'SIYA-VND-31',
        name: 'Surya Partner',
        contactPerson: 'Rajesh Sharma',
        mobile: '9822334455',
        email: 'surya@vendor.siyasolar.com',
        address: 'Nashik Road, Nashik',
        panNumber: 'ABCDE1234F',
        gstNumber: '27ABCDE1234F1Z5',
        bankName: 'HDFC Bank',
        accountNumber: '123456789012',
        ifscCode: 'HDFC0000123',
        defaultRatePerKw: 1250.0,
        status: 'Active',
      );
      final q = SubVendorQuery(
        id: 'q-31',
        queryNumber: 'QRY-31',
        vendorId: v.id,
        vendorName: v.name,
        category: 'MATERIAL',
        subject: 'Panel rate check',
        description: 'Please verify outward invoice.',
        status: 'In Review',
        createdAt: DateTime(2026, 12, 1, 10, 0),
        updatedAt: DateTime(2026, 12, 2, 11, 0),
        messages: [
          SubVendorQueryMessage(
            id: 'qm-1',
            queryId: 'q-31',
            vendorId: v.id,
            senderRole: 'admin',
            senderName: 'Siya Admin',
            message: 'Checked snapshot, rate is 5% GST.',
            createdAt: DateTime(2026, 12, 2, 11, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: v,
            preloadedAssignments: [
              VendorSiteAssignment(
                id: 'asg-31',
                vendorId: v.id,
                customerId: 'c-31',
                customerName: 'Anil Kulkarni',
                siteCapacityKw: 5.0,
                assignedDate: DateTime(2026, 12, 1),
                status: 'Assigned',
              ),
            ],
            preloadedQueries: [q],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final profileTab = find.descendant(of: find.byType(TabBar), matching: find.text('My Profile'));
      await tester.ensureVisible(profileTab);
      await tester.tap(profileTab);
      await tester.pumpAndSettle();

      expect(find.text('Rajesh Sharma'), findsOneWidget);
      expect(find.text('surya@vendor.siyasolar.com'), findsOneWidget);
      expect(find.text('ABCDE1234F'), findsOneWidget);
      expect(find.text('27ABCDE1234F1Z5'), findsOneWidget);
      expect(find.textContaining('HDFC Bank • A/C: ********9012'), findsOneWidget);
      expect(find.text('123456789012'), findsNothing);

      final qryTile = find.textContaining('QRY-31');
      await tester.ensureVisible(qryTile);
      await tester.tap(qryTile);
      await tester.pumpAndSettle();

      expect(find.text('Conversation Thread'), findsOneWidget);
      expect(find.text('Checked snapshot, rate is 5% GST.'), findsOneWidget);
      expect(find.text('Reply'), findsOneWidget);
    });

    testWidgets('32. Ledger filters out synthetic vmt_ entries and masks vendor account number', (tester) async {
      final v = SubVendor(
        id: 'v-32',
        vendorCode: 'SIYA-VND-32',
        name: 'Ledger Check Vendor',
        mobile: '9822001122',
        email: 'v32@vendor.siyasolar.com',
        bankName: 'SBI',
        accountNumber: '987654321098',
        ifscCode: 'SBIN0001234',
        status: 'Active',
      );
      final ledger = [
        SubVendorAccountLedgerEntry(
          id: 'out_1',
          vendorId: v.id,
          vendorName: v.name,
          transactionDate: DateTime(2026, 12, 1),
          transactionType: 'MATERIAL_OUTWARD',
          category: 'MATERIAL',
          debitAmount: 50000,
          runningBalance: -50000,
          referenceNumber: 'OUT-001',
          particulars: 'Material Dispatch 1',
          status: 'Active',
        ),
        SubVendorAccountLedgerEntry(
          id: 'vmt_synthetic',
          vendorId: v.id,
          vendorName: v.name,
          transactionDate: DateTime(2026, 12, 2),
          transactionType: 'MATERIAL_OUTWARD',
          category: 'MATERIAL',
          debitAmount: 99999,
          runningBalance: -149999,
          referenceNumber: 'VMT-001',
          particulars: 'Synthetic VMT Should Not Double Count',
          status: 'Active',
        ),
        SubVendorAccountLedgerEntry(
          id: 'pay_1',
          vendorId: v.id,
          vendorName: v.name,
          transactionDate: DateTime(2026, 12, 3),
          transactionType: 'MATERIAL_PAYMENT',
          category: 'MATERIAL',
          creditAmount: 20000,
          runningBalance: -30000,
          referenceNumber: 'PAY-001',
          particulars: 'NEFT Payment Received',
          status: 'Active',
        ),
      ];

      final filtered = SubVendorFinancialEngine.filterPureVendorPortalEntries(
        ledger,
        vendorId: v.id,
        includeCancelled: true,
      );
      expect(filtered.any((e) => e.id == 'vmt_synthetic'), isFalse);
      expect(filtered.length, equals(2));

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: v,
            preloadedLedgerEntries: ledger,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ledgerTab = find.descendant(of: find.byType(TabBar), matching: find.textContaining('Ledger'));
      await tester.ensureVisible(ledgerTab);
      await tester.tap(ledgerTab);
      await tester.pumpAndSettle();

      expect(find.textContaining('SBI • A/C: ********1098'), findsOneWidget);
      expect(find.text('987654321098'), findsNothing);
      expect(find.textContaining('Synthetic VMT Should Not Double Count'), findsNothing);
      expect(find.textContaining('NEFT Payment Received'), findsOneWidget);
    });

    testWidgets('33. Customer Payments separates Approved vs Pending status filters cleanly', (tester) async {
      final v = SubVendor(
        id: 'v-33',
        vendorCode: 'SIYA-VND-33',
        name: 'Pay Filter Vendor',
        mobile: '9822001133',
        email: 'v33@vendor.siyasolar.com',
        status: 'Active',
      );
      final site = VendorSiteAssignment(
        id: 'asg-33',
        vendorId: v.id,
        customerId: 'c-33',
        customerName: 'Very Long Customer Enterprise Pvt Ltd Maharashtra Division',
        consumerNo: 'CN-3300',
        assignedDate: DateTime(2026, 12, 1),
        status: 'Assigned',
      );
      final payments = [
        VendorCustomerPayment(
          id: 'cp-app',
          assignmentId: site.id,
          vendorId: v.id,
          customerId: site.customerId,
          customerName: site.customerName,
          consumerNo: site.consumerNo,
          paymentType: 'CASH',
          paymentStage: 'PARTIAL',
          amount: 25000,
          paymentDate: DateTime(2026, 12, 2),
          referenceNumber: 'UTR-APP-01',
          status: 'Approved',
        ),
        VendorCustomerPayment(
          id: 'cp-pen',
          assignmentId: site.id,
          vendorId: v.id,
          customerId: site.customerId,
          customerName: site.customerName,
          consumerNo: site.consumerNo,
          paymentType: 'BANK_LOAN',
          paymentStage: 'LOAN_CREDIT',
          amount: 15000,
          paymentDate: DateTime(2026, 12, 3),
          referenceNumber: 'UTR-PEN-02',
          status: 'Pending',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: SubVendorMobileDashboardScreen(
            preloadedVendor: v,
            preloadedAssignments: [site],
            preloadedCustomerPayments: payments,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cpTab = find.descendant(of: find.byType(TabBar), matching: find.text('Customer Payments'));
      await tester.ensureVisible(cpTab);
      await tester.tap(cpTab);
      await tester.pumpAndSettle();

      expect(find.textContaining('UTR-APP-01'), findsOneWidget);
      expect(find.textContaining('UTR-PEN-02'), findsOneWidget);

      await tester.tap(find.text('All Statuses'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pending').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('UTR-PEN-02'), findsOneWidget);
      expect(find.textContaining('UTR-APP-01'), findsNothing);
    });

    test('34. SubVendor.isBlocked blocks both Blocked status and inactive accounts', () {
      const blocked = SubVendor(
        id: 'v-blk',
        vendorCode: 'SIYA-VND-BLK',
        name: 'Blocked Vendor',
        mobile: '9999999999',
        email: 'blk@vendor.siyasolar.com',
        isActive: true,
        status: 'Blocked',
      );
      const inactive = SubVendor(
        id: 'v-ina',
        vendorCode: 'SIYA-VND-INA',
        name: 'Inactive Vendor',
        mobile: '8888888888',
        email: 'ina@vendor.siyasolar.com',
        isActive: false,
        status: 'Active',
      );
      const active = SubVendor(
        id: 'v-act',
        vendorCode: 'SIYA-VND-ACT',
        name: 'Active Vendor',
        mobile: '7777777777',
        email: 'act@vendor.siyasolar.com',
        isActive: true,
        status: 'Active',
      );
      expect(blocked.isBlocked, isTrue);
      expect(inactive.isBlocked, isTrue);
      expect(active.isBlocked, isFalse);
    });

    testWidgets(
      '35. Home Dashboard renders Customer Receivables Separate Accounts with all 5 cards & Overdue kept separate',
      (tester) async {
        final v = SubVendor(
          id: 'v-35',
          vendorCode: 'SIYA-VND-35',
          name: 'Receivables Partner',
          mobile: '9822334435',
          email: 'v35@vendor.siyasolar.com',
          status: 'Active',
        );
        final loanSite = VendorSiteAssignment(
          id: 'asg-35-loan',
          vendorId: v.id,
          vendorName: v.name,
          customerId: 'c-35-loan',
          customerName: 'Suresh Deshmukh',
          consumerNo: 'CN-35-LOAN',
          assignedDate: DateTime(2026, 11, 1),
          paymentType: 'Bank Loan Customer',
          quotationTotalAmount: 200000.0,
          expectedLoanAmount: 180000.0,
          remaining10Percent: 20000.0,
          loanSanctionedAmount: 180000.0, // Sanction must NOT appear as Disbursed
          totalLoanCredited: 90000.0,
          customerPaymentDueDate: DateTime(2020, 1, 1), // Past due -> Overdue
          status: 'Assigned',
        );
        final cashSite = VendorSiteAssignment(
          id: 'asg-35-cash',
          vendorId: v.id,
          vendorName: v.name,
          customerId: 'c-35-cash',
          customerName: 'Kavita More',
          consumerNo: 'CN-35-CASH',
          assignedDate: DateTime(2026, 11, 5),
          paymentType: 'Cash Customer',
          quotationTotalAmount: 100000.0,
          totalCashReceived: 40000.0,
          customerPaymentDueDate: DateTime(2099, 1, 1),
          status: 'Assigned',
        );
        final payments = [
          VendorCustomerPayment(
            id: 'vcp-35-mr',
            assignmentId: loanSite.id,
            vendorId: v.id,
            customerId: loanSite.customerId,
            customerName: loanSite.customerName,
            consumerNo: loanSite.consumerNo,
            paymentType: 'CASH',
            paymentStage: 'ADVANCE',
            amount: 15000.0,
            paymentDate: DateTime(2026, 11, 2),
            paymentMode: 'UPI',
            receiptNumber: 'MR-35-01',
            referenceNumber: 'UTR-MR-35',
            status: 'Approved',
          ),
          VendorCustomerPayment(
            id: 'vcp-35-loan',
            assignmentId: loanSite.id,
            vendorId: v.id,
            customerId: loanSite.customerId,
            customerName: loanSite.customerName,
            consumerNo: loanSite.consumerNo,
            paymentType: 'BANK_LOAN',
            paymentStage: 'LOAN_CREDIT',
            amount: 90000.0,
            paymentDate: DateTime(2026, 11, 10),
            paymentMode: 'NEFT/RTGS',
            receiptNumber: 'LN-35-01',
            referenceNumber: 'UTR-LN-35',
            status: 'Approved',
          ),
          VendorCustomerPayment(
            id: 'vcp-35-cash',
            assignmentId: cashSite.id,
            vendorId: v.id,
            customerId: cashSite.customerId,
            customerName: cashSite.customerName,
            consumerNo: cashSite.consumerNo,
            paymentType: 'CASH',
            paymentStage: 'PARTIAL',
            amount: 40000.0,
            paymentDate: DateTime(2026, 11, 8),
            paymentMode: 'Cash',
            receiptNumber: 'CS-35-01',
            referenceNumber: 'CASH-35',
            status: 'Approved',
          ),
          VendorCustomerPayment(
            id: 'cpt_35-other',
            assignmentId: cashSite.id,
            vendorId: v.id,
            customerId: cashSite.customerId,
            customerName: cashSite.customerName,
            consumerNo: cashSite.consumerNo,
            paymentType: 'CASH',
            paymentStage: 'ADDITIONAL',
            additionalCategory: 'METER_SHIFT',
            amount: 5000.0,
            paymentDate: DateTime(2026, 11, 12),
            paymentMode: 'UPI',
            receiptNumber: 'OTH-35-01',
            referenceNumber: 'UTR-OTH-35',
            status: 'Approved',
          ),
          VendorCustomerPayment(
            id: 'cpt_35-ambig',
            assignmentId: loanSite.id,
            vendorId: v.id,
            customerId: loanSite.customerId,
            customerName: loanSite.customerName,
            consumerNo: loanSite.consumerNo,
            paymentType: 'CASH',
            rawPaymentType: 'Payment',
            paymentStage: 'PARTIAL',
            amount: 3000.0,
            paymentDate: DateTime(2026, 11, 14),
            paymentMode: 'Online',
            referenceNumber: 'AMBIG-35',
            status: 'Approved',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: SubVendorMobileDashboardScreen(
              preloadedVendor: v,
              preloadedAssignments: [loanSite, cashSite],
              preloadedCustomerPayments: payments,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 5 Separate Cards visible directly on Main Dashboard (Tab 1)
        expect(find.text('Customer Receivables (Separate Accounts)'), findsOneWidget);
        expect(find.text('Total Receivables'), findsOneWidget);
        expect(find.text('Margin Receipt'), findsOneWidget);
        expect(find.text('Customer Cash'), findsOneWidget);
        expect(find.text('Loan Account'), findsOneWidget);
        expect(find.text('Other Receivables'), findsOneWidget);

        // Admin Review warning badge shown for uncategorized record instead of guessing
        expect(find.textContaining('1 payment record(s) Needs Admin Review'), findsOneWidget);

        // Verify pending math: Margin 5k + Cash 60k + Loan 90k + Other 0 = 1,55,000
        // Overdue kept separate (only loanSite: 5k + 90k = 95,000)
        expect(find.textContaining('1,55,000.00'), findsWidgets);
        expect(find.textContaining('95,000.00'), findsWidgets);
      },
    );

    testWidgets(
      '36. Tapping category cards on Home Dashboard opens separate Customer-wise Details & Transaction Lists',
      (tester) async {
        final v = SubVendor(
          id: 'v-36',
          vendorCode: 'SIYA-VND-36',
          name: 'Drilldown Partner',
          mobile: '9822334436',
          email: 'v36@vendor.siyasolar.com',
          status: 'Active',
        );
        final loanSite = VendorSiteAssignment(
          id: 'asg-36-loan',
          vendorId: v.id,
          vendorName: v.name,
          customerId: 'c-36-loan',
          customerName: 'Nitin Pawar',
          consumerNo: 'CN-36-LN',
          assignedDate: DateTime(2026, 11, 1),
          paymentType: 'Bank Loan Customer',
          quotationTotalAmount: 200000.0,
          expectedLoanAmount: 180000.0,
          remaining10Percent: 20000.0,
          loanSanctionedAmount: 180000.0,
          totalLoanCredited: 90000.0,
          status: 'Assigned',
        );
        final payments = [
          VendorCustomerPayment(
            id: 'vcp-36-mr',
            assignmentId: loanSite.id,
            vendorId: v.id,
            customerId: loanSite.customerId,
            customerName: loanSite.customerName,
            consumerNo: loanSite.consumerNo,
            paymentType: 'CASH',
            paymentStage: 'ADVANCE',
            amount: 12000.0,
            paymentDate: DateTime(2026, 11, 3),
            paymentMode: 'UPI',
            receiptNumber: 'MR-36-REC',
            referenceNumber: 'UTR-36-MR',
            status: 'Approved',
          ),
          VendorCustomerPayment(
            id: 'vcp-36-loan',
            assignmentId: loanSite.id,
            vendorId: v.id,
            customerId: loanSite.customerId,
            customerName: loanSite.customerName,
            consumerNo: loanSite.consumerNo,
            paymentType: 'BANK_LOAN',
            paymentStage: 'LOAN_CREDIT',
            amount: 90000.0,
            paymentDate: DateTime(2026, 11, 9),
            paymentMode: 'NEFT/RTGS',
            receiptNumber: 'LN-36-REC',
            referenceNumber: 'UTR-36-LN',
            status: 'Approved',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: SubVendorMobileDashboardScreen(
              preloadedVendor: v,
              preloadedAssignments: [loanSite],
              preloadedCustomerPayments: payments,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final loanCard = find.text('Loan Account');
        await tester.ensureVisible(loanCard);
        await tester.tap(loanCard);
        await tester.pumpAndSettle();

        // Separate Loan Account sheet must show LN-36-REC & NOT Margin UTR-36-MR
        expect(find.text('Loan Account Details'), findsOneWidget);
        expect(find.text('LN-36-REC'), findsOneWidget);
        expect(find.text('UTR-36-LN'), findsOneWidget);
        expect(find.text('asg-36-loan'), findsOneWidget);
        expect(find.text('CN-36-LN'), findsOneWidget);
        expect(find.text('UTR-36-MR'), findsNothing);
      },
    );

    testWidgets(
      '37. Sub-Vendor Material Outward Date-wise view groups vouchers & direct issues chronologically with day totals and item preview',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        const vid = 'vnd-37-datewise';
        final vendor = SubVendor(
          id: vid,
          vendorCode: 'SIYA-37',
          name: 'Datewise Vendor',
          mobile: '9888877777',
          email: 'd37@vendor.siyasolar.com',
          status: 'Active',
        );
        final olderOutward = SubVendorMaterialOutward(
          id: 'out-37-1',
          outwardNumber: 'OUT-37-OLD',
          vendorId: vid,
          vendorName: vendor.name,
          outwardDate: DateTime(2026, 12, 1, 9, 30),
          totalItems: 1,
          totalQuantity: 6,
          subtotal: 50000,
          totalGst: 2500,
          totalValue: 52500,
          status: 'Active',
          items: [
            SubVendorMaterialOutwardItem(
              id: 'oi-37-1',
              outwardId: 'out-37-1',
              materialName: 'Waaree 585W Panel',
              unit: 'NOS',
              quantity: 6,
              unitRate: 8333.33,
              baseAmount: 50000,
              gstPercentage: 5,
              gstAmount: 2500,
              totalPrice: 52500,
            ),
          ],
        );
        final cancelledSameDay = SubVendorMaterialOutward(
          id: 'out-37-cancel',
          outwardNumber: 'OUT-37-CXL',
          vendorId: vid,
          vendorName: vendor.name,
          outwardDate: DateTime(2026, 12, 1, 14, 0),
          totalItems: 1,
          totalQuantity: 1,
          totalValue: 9999,
          status: 'Cancelled',
          cancellationReason: 'Duplicate dispatch',
        );
        final newerSiteIssue = VendorMaterialTransaction(
          id: 'vmt-37-2',
          assignmentId: 'asg-37',
          vendorId: vid,
          customerId: 'cust-37',
          transactionType: 'ISSUE',
          transactionDate: DateTime(2026, 12, 3, 11, 0),
          itemName: 'Deye 5kW Inverter',
          itemCategory: 'INVERTER',
          quantity: 1,
          unitRate: 40000,
          taxableAmount: 40000,
          gstAmount: 2000,
          totalAmount: 42000,
        );

        // Unit verification on SubVendorMaterialDateGrouper
        final groups = SubVendorMaterialDateGrouper.groupByDate(
          outwards: [olderOutward, cancelledSameDay],
          siteMaterials: [newerSiteIssue],
          descending: true,
        );
        expect(groups.length, 2);
        expect(groups.first.date, DateTime(2026, 12, 3));
        expect(groups.first.activeTotalAmount, 42000.0);
        expect(groups.last.date, DateTime(2026, 12, 1));
        expect(groups.last.outwardCount, 2);
        expect(groups.last.cancelledCount, 1);
        // Cancelled outward excluded from daily total
        expect(groups.last.activeTotalAmount, 52500.0);

        await tester.pumpWidget(
          MaterialApp(
            home: SubVendorMobileDashboardScreen(
              preloadedVendor: vendor,
              preloadedOutwards: [olderOutward, cancelledSameDay],
              preloadedMaterials: [newerSiteIssue],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final matTab = find.descendant(of: find.byType(TabBar), matching: find.text('Material Outward'));
        await tester.ensureVisible(matTab);
        await tester.tap(matTab);
        await tester.pumpAndSettle();

        expect(find.textContaining('03 Dec 2026'), findsOneWidget);
        expect(find.textContaining('01 Dec 2026'), findsOneWidget);
        expect(find.text('Newest First'), findsOneWidget);

        // Chronological order: 03 Dec appears above 01 Dec when Newest First
        final dyNew = tester.getTopLeft(find.textContaining('03 Dec 2026')).dy;
        final dyOld = tester.getTopLeft(find.textContaining('01 Dec 2026')).dy;
        expect(dyNew, lessThan(dyOld));

        final listScroll37 = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable));
        await tester.scrollUntilVisible(
          find.textContaining('Waaree 585W Panel (6 NOS)'),
          120,
          scrollable: listScroll37,
        );
        expect(find.textContaining('Waaree 585W Panel (6 NOS)'), findsOneWidget);

        // Scroll back to top and toggle to Oldest First
        await tester.scrollUntilVisible(
          find.text('Newest First'),
          -150,
          scrollable: listScroll37,
        );
        await tester.tap(find.text('Newest First'));
        await tester.pumpAndSettle();
        expect(find.text('Oldest First'), findsOneWidget);
        expect(find.textContaining('01 Dec 2026'), findsOneWidget);
        if (find.textContaining('03 Dec 2026').evaluate().isNotEmpty) {
          expect(
            tester.getTopLeft(find.textContaining('01 Dec 2026')).dy,
            lessThan(tester.getTopLeft(find.textContaining('03 Dec 2026')).dy),
          );
        } else {
          await tester.scrollUntilVisible(
            find.textContaining('03 Dec 2026'),
            120,
            scrollable: listScroll37,
          );
          expect(find.textContaining('03 Dec 2026'), findsOneWidget);
        }
      },
    );

    testWidgets(
      '38. AdminMaterialOutwardScreen History tab groups outwards date-wise with item preview & sort toggle',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final o1 = SubVendorMaterialOutward(
          id: 'adm-o1',
          outwardNumber: 'OUT-38-A',
          vendorId: 'v-38',
          vendorName: 'Omkar Solar',
          outwardDate: DateTime(2026, 12, 4),
          totalItems: 1,
          totalQuantity: 5,
          subtotal: 25000,
          totalGst: 1250,
          totalValue: 26250,
          status: 'Active',
          items: [
            SubVendorMaterialOutwardItem(
              id: 'adm-oi1',
              outwardId: 'adm-o1',
              materialName: 'ACDB Box',
              unit: 'NOS',
              quantity: 5,
              unitRate: 5000,
              baseAmount: 25000,
              gstPercentage: 5,
              gstAmount: 1250,
              totalPrice: 26250,
            ),
          ],
        );
        final o2 = SubVendorMaterialOutward(
          id: 'adm-o2',
          outwardNumber: 'OUT-38-B',
          vendorId: 'v-38',
          vendorName: 'Omkar Solar',
          outwardDate: DateTime(2026, 12, 2),
          totalItems: 1,
          totalQuantity: 2,
          subtotal: 10000,
          totalGst: 1800,
          totalValue: 11800,
          status: 'Active',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AdminMaterialOutwardScreen(
              skipRoleGateForTest: true,
              preloadedVendors: [
                SubVendor(
                  id: 'v-38',
                  vendorCode: 'V38',
                  name: 'Omkar Solar',
                  mobile: '9999900038',
                  email: 'v38@vendor.siyasolar.com',
                  status: 'Active',
                ),
              ],
              preloadedOutwards: [o2, o1],
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('History (2)'));
        await tester.pumpAndSettle();

        expect(find.textContaining('04 Dec 2026'), findsOneWidget);
        expect(find.textContaining('02 Dec 2026'), findsOneWidget);
        expect(find.textContaining('ACDB Box (5 NOS)'), findsOneWidget);
        expect(
          tester.getTopLeft(find.textContaining('04 Dec 2026')).dy,
          lessThan(tester.getTopLeft(find.textContaining('02 Dec 2026')).dy),
        );
      },
    );

    test(
      '39. SubVendorRealtimeConfig & SubVendorRealtimeSyncManager match INSERT/UPDATE/DELETE/Reassignment cleanly without overlap',
      () async {
        // 1. Canonical table coverage
        expect(
          SubVendorRealtimeConfig.allTables,
          containsAll([
            'sub_vendors',
            'vendor_site_assignments',
            'vendor_material_transactions',
            'sub_vendor_material_outwards',
            'sub_vendor_material_outward_items',
            'vendor_payouts',
            'vendor_gst_recoveries',
            'sub_vendor_account_ledger',
            'sub_vendor_notifications',
            'sub_vendor_queries',
            'sub_vendor_query_messages',
            'vendor_customer_payments',
            'sub_vendor_transaction_audit',
            'customer_payment_transactions',
            'consumer_records',
            'customer_quotations',
            'customer_documents',
            'company_bank_accounts',
          ]),
        );

        // 2. Vendor-scoped matching (INSERT, reassignment away from vendor, other vendor exclusion, PK-only DELETE)
        expect(
          SubVendorRealtimeConfig.shouldReloadForPayload(
            table: 'sub_vendor_material_outwards',
            newRecord: {'id': 'o-1', 'vendor_id': 'vnd-a'},
            oldRecord: {},
            vendorId: 'vnd-a',
          ),
          isTrue,
        );
        expect(
          SubVendorRealtimeConfig.shouldReloadForPayload(
            table: 'vendor_site_assignments',
            newRecord: {'id': 'asg-1', 'vendor_id': 'vnd-b'},
            oldRecord: {'id': 'asg-1', 'vendor_id': 'vnd-a'},
            vendorId: 'vnd-a',
          ),
          isTrue,
        );
        expect(
          SubVendorRealtimeConfig.shouldReloadForPayload(
            table: 'sub_vendor_account_ledger',
            newRecord: {'id': 'l-1', 'vendor_id': 'vnd-b'},
            oldRecord: {'id': 'l-1', 'vendor_id': 'vnd-b'},
            vendorId: 'vnd-a',
          ),
          isFalse,
        );
        expect(
          SubVendorRealtimeConfig.shouldReloadForPayload(
            table: 'sub_vendor_material_outwards',
            newRecord: {},
            oldRecord: {'id': 'o-deleted'},
            vendorId: 'vnd-a',
          ),
          isTrue,
        );

        // 3. Sequential non-overlapping sync lock + queued rerun
        var calls = 0;
        var active = 0;
        var maxConcurrent = 0;
        final gate = Completer<void>();

        final syncMgr = SubVendorRealtimeSyncManager(
          onSyncRequested: () async {
            calls++;
            active++;
            if (active > maxConcurrent) maxConcurrent = active;
            if (calls == 1) {
              await gate.future;
            }
            active--;
          },
        );

        syncMgr.triggerSync(immediate: true);
        syncMgr.triggerSync(immediate: true);
        syncMgr.triggerSync(immediate: true);
        expect(calls, 1);

        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(maxConcurrent, 1);
        expect(calls, 2); // First run + one coalesced follow-up run
        await syncMgr.dispose();
      },
    );

    testWidgets(
      '9. SubVendorMobileDashboardScreen shows cumulative 6-category issued material counts (Individual + Bulk net of returns) isolated per vendor',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final vendorA = SubVendor(
          id: 'vnd-mat-a',
          vendorCode: 'SIYA-VND-MA',
          name: 'Dhanshree Solar',
          mobile: '9822111111',
          email: 'ma@siyasolar.com',
          defaultRatePerKw: 1000.0,
        );

        final outwards = [
          SubVendorMaterialOutward(
            id: 'out-m1',
            outwardNumber: 'OUT-M1',
            vendorId: vendorA.id,
            vendorName: vendorA.name,
            outwardDate: DateTime(2026, 11, 10),
            status: 'Active',
            items: const [
              SubVendorMaterialOutwardItem(
                id: 'oi-m1',
                outwardId: 'out-m1',
                materialName: 'Solar PV Modules (550Wp TopCon)',
                unit: 'NOS',
                quantity: 14,
              ),
              SubVendorMaterialOutwardItem(
                id: 'oi-m2',
                outwardId: 'out-m1',
                materialName: 'Solar Inverter 5 kW 3-Phase',
                unit: 'NOS',
                quantity: 3,
              ),
              SubVendorMaterialOutwardItem(
                id: 'oi-m3',
                outwardId: 'out-m1',
                materialName: 'ACDB & DCDB Distribution Box Set',
                unit: 'SETS',
                quantity: 4,
              ),
              SubVendorMaterialOutwardItem(
                id: 'oi-m4',
                outwardId: 'out-m1',
                materialName: 'Solar DC Cable 4 sq.mm',
                unit: 'METER',
                quantity: 210,
              ),
              SubVendorMaterialOutwardItem(
                id: 'oi-m5',
                outwardId: 'out-m1',
                materialName: 'GI Mounting Structure',
                unit: 'SETS',
                quantity: 5,
              ),
              SubVendorMaterialOutwardItem(
                id: 'oi-m6',
                outwardId: 'out-m1',
                materialName: 'Chemical Earthing Kit',
                unit: 'SETS',
                quantity: 7,
              ),
            ],
          ),
          // Vendor B outward (must not be included for Vendor A)
          SubVendorMaterialOutward(
            id: 'out-mb',
            outwardNumber: 'OUT-MB',
            vendorId: 'vnd-mat-b',
            vendorName: 'Other Vendor',
            outwardDate: DateTime(2026, 11, 12),
            status: 'Active',
            items: const [
              SubVendorMaterialOutwardItem(
                id: 'oi-mb1',
                outwardId: 'out-mb',
                materialName: 'Solar PV Modules (550Wp)',
                unit: 'NOS',
                quantity: 99,
              ),
            ],
          ),
        ];

        final materials = [
          // Individual issue (+6 panels)
          VendorMaterialTransaction(
            id: 'vmt-m1',
            assignmentId: 'asg-m1',
            vendorId: vendorA.id,
            customerId: 'cust-m1',
            transactionType: 'ISSUE',
            entryKind: 'ISSUE',
            transactionDate: DateTime(2026, 12, 1),
            itemName: '550Wp Solar Panel',
            itemCategory: 'SOLAR_PANEL',
            quantity: 6,
            unit: 'Nos',
            unitRate: 12000,
            taxableAmount: 72000,
            gstAmount: 3600,
            totalAmount: 75600,
          ),
          // Confirmed return (-1 panel -> net 19)
          VendorMaterialTransaction(
            id: 'vmt-m-ret',
            assignmentId: 'asg-m1',
            vendorId: vendorA.id,
            customerId: 'cust-m1',
            transactionType: 'RETURN',
            entryKind: 'PHYSICAL_RETURN',
            transactionDate: DateTime(2026, 12, 2),
            itemName: '550Wp Solar Panel',
            itemCategory: 'SOLAR_PANEL',
            quantity: 1,
            unit: 'Nos',
            unitRate: 12000,
            taxableAmount: 12000,
            gstAmount: 600,
            totalAmount: 12600,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: SubVendorMobileDashboardScreen(
              preloadedVendor: vendorA,
              preloadedAssignments: const [],
              preloadedMaterials: materials,
              preloadedOutwards: outwards,
              preloadedLedgerEntries: const [],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Total Material Issued (Till Today)'), findsOneWidget);
        expect(find.text('Solar Panels'), findsOneWidget);
        expect(find.text('Inverters'), findsOneWidget);
        expect(find.text('ACDB / DCDB'), findsOneWidget);
        expect(find.text('Cables'), findsOneWidget);
        expect(find.text('GI Structure'), findsOneWidget);
        expect(find.text('Other Materials'), findsOneWidget);

        expect(find.text('19'), findsOneWidget); // 14 + 6 - 1
        expect(find.text('3'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(find.text('210'), findsOneWidget);
        expect(find.text('5'), findsOneWidget);
        expect(find.text('7'), findsOneWidget);
        expect(find.text('99'), findsNothing);
      },
    );
  });
}
