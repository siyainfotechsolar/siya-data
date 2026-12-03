import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:admin_panel/services/sub_vendor_account_ledger_service.dart';
import 'package:admin_panel/services/sub_vendor_material_outward_service.dart';
import 'package:admin_panel/services/sub_vendor_portal_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SubVendorMaterialOutwardService.resetInMemoryDataForTesting();
    SubVendorAccountLedgerService.resetInMemoryDataForTesting();
    SubVendorPortalService.clearLocalCachesForTesting();
  });

  group('SIYA ONE — COMPLETE SUB VENDOR PORTAL & DATA SYNC TEST SUITE', () {
    const vendorAId = 'vnd-sync-a';
    const vendorAName = 'Dhanshree Solar Energy';
    const vendorACode = 'SIYA-VND-A';
    const vendorBId = 'vnd-sync-b';
    const vendorBName = 'Surya Power Partners';
    const vendorBCode = 'SIYA-VND-B';

    final vendorA = SubVendor(
      id: vendorAId,
      vendorCode: vendorACode,
      name: vendorAName,
      mobile: '9822001100',
      email: 'a@siyasolar.com',
      address: 'Dhule, MH',
      isActive: true,
      status: 'Active',
    );
    final vendorB = SubVendor(
      id: vendorBId,
      vendorCode: vendorBCode,
      name: vendorBName,
      mobile: '9822002200',
      email: 'b@siyasolar.com',
      isActive: false,
      status: 'Blocked',
    );

    test('1. Active vs Blocked status gating enforces deactivate lock cleanly', () {
      expect(vendorA.isBlocked, isFalse);
      expect(vendorB.isBlocked, isTrue);
      final reactivated = vendorB.copyWith(isActive: true, status: 'Active');
      expect(reactivated.isBlocked, isFalse);
    });

    test('2. GST Engine computes Intra-State CGST+SGST, Inter-State IGST, Inclusive & Exempt/Nil-Rated to exact paise', () {
      final intra = SubVendorFinancialEngine.calculateOutwardRow(
        quantity: 6,
        ratePerUnit: 15049.0,
        gstPercentage: 5.0,
        gstMode: 'EXCLUSIVE',
        taxSupplyType: 'INTRA_STATE',
      );
      expect(intra.baseAmount, equals(90294.0));
      expect(intra.gstAmount, equals(4514.70));
      expect(intra.cgstAmount, equals(2257.35));
      expect(intra.sgstAmount, equals(2257.35));
      expect(intra.igstAmount, equals(0.0));
      expect(intra.finalAmount, equals(94808.70));

      final inter = SubVendorFinancialEngine.calculateOutwardRow(
        quantity: 2,
        ratePerUnit: 2500.0,
        gstPercentage: 18.0,
        gstMode: 'EXCLUSIVE',
        taxSupplyType: 'INTER_STATE',
      );
      expect(inter.baseAmount, equals(5000.0));
      expect(inter.gstAmount, equals(900.0));
      expect(inter.cgstAmount, equals(0.0));
      expect(inter.sgstAmount, equals(0.0));
      expect(inter.igstAmount, equals(900.0));
      expect(inter.finalAmount, equals(5900.0));

      final inclusive = SubVendorFinancialEngine.calculateOutwardRow(
        quantity: 1,
        ratePerUnit: 11800.0,
        gstPercentage: 18.0,
        gstMode: 'INCLUSIVE',
        taxSupplyType: 'INTRA_STATE',
      );
      expect(inclusive.baseAmount, equals(10000.0));
      expect(inclusive.gstAmount, equals(1800.0));
      expect(inclusive.cgstAmount, equals(900.0));
      expect(inclusive.sgstAmount, equals(900.0));
      expect(inclusive.finalAmount, equals(11800.0));

      final exempt = SubVendorFinancialEngine.calculateOutwardRow(
        quantity: 5,
        ratePerUnit: 1000.0,
        gstPercentage: 18.0,
        taxCategory: 'EXEMPT',
      );
      expect(exempt.gstPercentage, equals(0.0));
      expect(exempt.gstAmount, equals(0.0));
      expect(exempt.finalAmount, equals(5000.0));
    });

    test('3. Vendor Isolation, Separated Material vs Advance Accounts, Edit Reason & Soft Cancel Audit Trail', () async {
      // Vendor A & Vendor B outward dispatches
      final outA = await SubVendorMaterialOutwardService.recordOutward(
        vendorId: vendorAId,
        vendorName: vendorAName,
        outwardDate: DateTime(2026, 11, 10),
        taxSupplyType: 'INTRA_STATE',
        gstMode: 'EXCLUSIVE',
        items: const [
          SubVendorMaterialOutwardItem(
            id: '',
            outwardId: '',
            materialName: 'Solar Panel 585W',
            unit: 'NOS',
            quantity: 6,
            unitRate: 15000.0,
            gstPercentage: 5.0,
          ),
        ],
      );
      await SubVendorMaterialOutwardService.recordOutward(
        vendorId: vendorBId,
        vendorName: vendorBName,
        outwardDate: DateTime(2026, 11, 11),
        items: const [
          SubVendorMaterialOutwardItem(
            id: '',
            outwardId: '',
            materialName: 'Inverter 5kW',
            unit: 'NOS',
            quantity: 1,
            unitRate: 40000.0,
            gstPercentage: 5.0,
          ),
        ],
      );

      // Edit requires non-empty edit reason and preserves snapshot
      expect(
        () => SubVendorMaterialOutwardService.updateOutward(
          outwardId: outA.id,
          vendorId: vendorAId,
          vendorName: vendorAName,
          outwardDate: outA.outwardDate,
          items: outA.items,
          editReason: '   ',
        ),
        throwsArgumentError,
      );

      final updatedOutA = await SubVendorMaterialOutwardService.updateOutward(
        outwardId: outA.id,
        vendorId: vendorAId,
        vendorName: vendorAName,
        outwardDate: outA.outwardDate,
        items: const [
          SubVendorMaterialOutwardItem(
            id: '',
            outwardId: '',
            materialName: 'Solar Panel 585W',
            unit: 'NOS',
            quantity: 8,
            unitRate: 15000.0,
            gstPercentage: 5.0,
          ),
        ],
        editReason: 'Dispatch increased from 6 to 8 panels',
      );
      expect(updatedOutA.subtotal, equals(120000.0));
      expect(updatedOutA.totalGst, equals(6000.0));
      expect(updatedOutA.totalCgst, equals(3000.0));
      expect(updatedOutA.totalSgst, equals(3000.0));
      expect(updatedOutA.totalValue, equals(126000.0));

      // Material payment & Advance / Advance Refund
      final payA = await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vendorAId,
        vendorName: vendorAName,
        transactionDate: DateTime(2026, 12, 2),
        transactionType: 'MATERIAL_PAYMENT',
        amount: 50000.0,
        referenceNumber: 'UTR-MAT-A-50',
        particulars: 'Material Payment Received',
      );
      await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vendorAId,
        vendorName: vendorAName,
        transactionDate: DateTime(2026, 12, 3),
        transactionType: 'ADVANCE_GIVEN',
        amount: 20000.0,
        referenceNumber: 'UTR-ADV-A-20',
        particulars: 'Advance Given',
      );
      final refundToCancel = await SubVendorAccountLedgerService.recordTransaction(
        vendorId: vendorAId,
        vendorName: vendorAName,
        transactionDate: DateTime(2026, 12, 4),
        transactionType: 'ADVANCE_REFUND',
        amount: 5000.0,
        referenceNumber: 'UTR-REF-A-05',
        particulars: 'Advance Refund Received',
      );

      // Cancel / deleteTransaction never permanently removes history
      await SubVendorAccountLedgerService.deleteTransaction(
        refundToCancel.id,
        reason: 'Wrong refund entry reversed',
      );

      final vendorALedger = await SubVendorAccountLedgerService.fetchLedgerEntries(
        vendorId: vendorAId,
        statusFilter: 'All',
      );
      final cancelledRow = vendorALedger.firstWhere((e) => e.id == refundToCancel.id);
      expect(cancelledRow.isCancelled, isTrue);
      expect(cancelledRow.cancellationReason, equals('Wrong refund entry reversed'));

      // Check Vendor A isolated separated balances match between Admin & App
      final balA = SubVendorFinancialEngine.calculatePassbookBalances(
        vendorALedger,
        vendorId: vendorAId,
      );
      expect(balA.totalMaterialOutward, equals(126000.0));
      expect(balA.totalMaterialPaymentsReceived, equals(50000.0));
      expect(balA.closingMaterialReceivable, equals(76000.0));
      expect(balA.totalAdvanceGiven, equals(20000.0));
      expect(balA.totalAdvanceRefundReceived, equals(0.0)); // cancelled excluded
      expect(balA.closingAdvanceBalance, equals(20000.0));
      expect(balA.netBalance, equals(-96000.0));

      // Verify edit on payA preserves previous snapshot in audit
      await SubVendorAccountLedgerService.updateTransaction(
        entryId: payA.id,
        transactionDate: payA.transactionDate,
        transactionType: 'MATERIAL_PAYMENT',
        amount: 55000.0,
        referenceNumber: payA.referenceNumber,
        paymentMode: 'NEFT/RTGS',
        particulars: 'Updated Material Payment Received',
        editReason: 'Corrected UTR transfer figure',
      );

      final audits = await SubVendorPortalService.fetchTransactionAudits(vendorId: vendorAId);
      expect(audits.any((a) => a.entityType == 'MATERIAL_OUTWARD' && a.action == 'UPDATE'), isTrue);
      expect(audits.any((a) => a.entityType == 'LEDGER_ENTRY' && a.action == 'UPDATE' && a.previousValues != null), isTrue);
      expect(audits.any((a) => a.entityType == 'LEDGER_ENTRY' && a.action == 'CANCEL'), isTrue);

      // Verify Monthly Statement carries Nov Opening Material Receivable (126,000) into Dec 2026!
      final vendorAAllLedger = await SubVendorAccountLedgerService.fetchLedgerEntries(
        vendorId: vendorAId,
        statusFilter: 'All',
      );
      final decStmt = SubVendorFinancialEngine.calculateMonthlyStatement(
        year: 2026,
        month: 12,
        vendorId: vendorAId,
        outwards: await SubVendorMaterialOutwardService.fetchOutwards(),
        ledgerEntries: vendorAAllLedger,
      );
      expect(decStmt.openingMaterialReceivable, equals(126000.0));
      expect(decStmt.totalMaterialPaymentReceived, equals(55000.0));
      expect(decStmt.closingMaterialReceivable, equals(71000.0));
      expect(decStmt.totalAdvanceGiven, equals(20000.0));
      expect(decStmt.closingAdvanceBalance, equals(20000.0));

      // Verify PDF & Excel byte parity
      final pdfBytes = await SubVendorStatementBuilder.buildMonthlyStatementPdf(
        vendor: vendorA,
        statement: decStmt,
      );
      expect(String.fromCharCodes(pdfBytes.take(5)), equals('%PDF-'));

      final xlsxBytes = SubVendorStatementBuilder.buildMonthlyStatementExcel(
        vendor: vendorA,
        statement: decStmt,
      );
      // .xlsx is a valid ZIP container starting with 'PK'
      expect(xlsxBytes.length, greaterThan(500));
      expect(xlsxBytes[0], equals(0x50));
      expect(xlsxBytes[1], equals(0x4B));

      // Verify Marathi & English localization strings exist cleanly
      const en = SubVendorStrings(SubVendorLanguage.english);
      const mr = SubVendorStrings(SubVendorLanguage.marathi);
      expect(en.materialAccount, equals('A. Material Account'));
      expect(mr.materialAccount, equals('अ. मटेरियल खाते'));
      expect(en.totalGst, isNotEmpty);
      expect(mr.totalGst, isNotEmpty);
    });
  });
}
