import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('Phase 3 Math, Invoice Split & Quotation Edge-Case Tests', () {
    test('Invoice.generateTwoLineItems preserves exact CGST + SGST sum on odd-paisa totals', () {
      // Total where 70%/30% splits produce odd paise in GST components
      const grandTotal = 185432.0;
      final gst = SolarQuotationGstBreakdown.calculate(grandTotal);
      final items = Invoice.generateTwoLineItems(
        systemCapacity: '3 kW',
        grandTotal: grandTotal,
      );

      final cgst5 = double.parse(items[0]['cgst_amt']!);
      final sgst5 = double.parse(items[0]['sgst_amt']!);
      final cgst18 = double.parse(items[1]['cgst_amt']!);
      final sgst18 = double.parse(items[1]['sgst_amt']!);

      expect(((cgst5 + sgst5) * 100).round(), equals((gst.gst5 * 100).round()));
      expect(((cgst18 + sgst18) * 100).round(), equals((gst.gst18 * 100).round()));
      expect((cgst5 - sgst5).abs(), lessThanOrEqualTo(0.011));
      expect((cgst18 - sgst18).abs(), lessThanOrEqualTo(0.011));
    });

    test('SolarQuotationCalculations.calculateRoiAndPayback rolls 12 months cleanly into next year', () {
      // Choose netInvestment / netAnnualSavings = 3.98 years -> previously "3 Years 12 Months"
      final roi = SolarQuotationCalculations.calculateRoiAndPayback(
        totalSystemCost: 139300.0 + 78000.0,
        eligibleSubsidy: 78000.0,
        deductSubsidyFromNetInvestment: true,
        annualGenerationUnits: 4562.5,
        electricityTariff: 8.0,
        annualMaintenanceCost: 1500.0,
      );

      final formatted = roi['paybackFormatted'] as String;
      expect(formatted, isNot(contains('12 Months')));
      expect(formatted, equals('4 Years'));
    });

    test('SolarQuotation.create caps omitted default Loan at grandTotal for sub-2L systems while keeping 2L for 2L+', () {
      final smallQuote = SolarQuotation.create(
        consumerNo: '1112223334',
        customerName: 'Small System Customer',
        systemCapacity: '2 kW',
        grandTotal: 145000.0,
        paymentMode: 'Bank Loan',
      );
      expect(smallQuote.bankLoanAmount, equals(145000.0));
      expect(smallQuote.bankLoanAmount, lessThanOrEqualTo(smallQuote.grandTotal));

      final standardQuote = SolarQuotation.create(
        consumerNo: '1112223335',
        customerName: 'Standard 3kW Customer',
        systemCapacity: '3 kW',
        grandTotal: 200000.0,
        paymentMode: 'Bank Loan',
      );
      expect(standardQuote.bankLoanAmount, equals(200000.0));
    });

    test('CommissionRecord pendingAmount and status flags use paise precision', () {
      final record = CommissionRecord(
        id: 'comm-1',
        entryNumber: 'COM-001',
        agentName: 'Agent A',
        customerName: 'Cust A',
        commissionDate: DateTime(2026, 12, 1),
        commissionAmount: 1000.30,
        approvedAmount: 1000.30,
        paidAmount: 1000.29,
        status: CommissionStatus.approved,
      );
      expect(record.pendingAmount, equals(0.01));
      expect(record.isFullyPaid, isTrue);

      final partiallyPaid = record.copyWith(paidAmount: 900.00);
      expect(partiallyPaid.pendingAmount, equals(100.30));
      expect(partiallyPaid.isPartiallyPaid, isTrue);
    });
  });
}
