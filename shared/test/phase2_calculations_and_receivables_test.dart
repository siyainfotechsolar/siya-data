import 'package:flutter_test/flutter_test.dart';
import 'package:siya_shared/siya_shared.dart';

void main() {
  group('Phase 2 Financial Calculations & Receivables Regression Tests', () {
    test('CustomerHishobEntry excludes Rejected/Void verification and separates Additional payments', () {
      final invoice = Invoice.fromJson({
        'id': 'inv-1',
        'invoice_number': 'INV-001',
        'customer_id': 'cust-1',
        'consumer_no': '1234567890',
        'customer_name': 'Test Customer',
        'invoice_date': '2026-12-01',
        'taxable_amount': 100000.0,
        'grand_total': 100000.0,
        'total_paid': 0.0,
        'total_pending': 100000.0,
      });

      final payments = [
        PaymentTransaction(
          id: 'p-1',
          customerId: 'cust-1',
          consumerNo: '1234567890',
          amount: 40000.0,
          paymentDate: DateTime(2026, 12, 2),
          paymentType: PaymentType.contract,
          paymentMode: 'UPI',
          status: 'Valid',
          verificationStatus: 'Verified',
        ),
        PaymentTransaction(
          id: 'p-2',
          customerId: 'cust-1',
          consumerNo: '1234567890',
          amount: 15000.0,
          paymentDate: DateTime(2026, 12, 3),
          paymentType: PaymentType.contract,
          paymentMode: 'UPI',
          status: 'Valid',
          verificationStatus: 'Rejected',
        ),
        PaymentTransaction(
          id: 'p-3',
          customerId: 'cust-1',
          consumerNo: '1234567890',
          amount: 10000.0,
          paymentDate: DateTime(2026, 12, 4),
          paymentType: PaymentType.additional,
          paymentMode: 'Cash',
          status: 'Valid',
          verificationStatus: 'Verified',
        ),
      ];

      final hishob = CustomerHishobEntry.build(
        customerId: 'cust-1',
        consumerNo: '1234567890',
        customerName: 'Test Customer',
        invoices: [invoice],
        payments: payments,
      );

      expect(hishob.totalPaid, 40000.0);
      expect(hishob.totalPending, 60000.0);
      expect(hishob.additionalPaid, 10000.0);
    });

    test('VendorCustomerPayment.isCancelled and SubVendorCustomerReceivables handle Void, Cancelled sites & Loan remarks', () {
      final voidPay = VendorCustomerPayment(
        id: 'p-void',
        assignmentId: 'asg-active',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        paymentType: 'OTHER',
        paymentStage: 'FINAL_PAYMENT',
        amount: 5000.0,
        paymentDate: DateTime(2026, 12, 5),
        status: 'Void',
      );
      expect(voidPay.isCancelled, isTrue);

      final cancelledSite = VendorSiteAssignment(
        id: 'asg-cancelled',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        assignedDate: DateTime(2026, 11, 1),
        status: 'Cancelled',
        paymentType: 'Cash Customer',
        totalCustomerSiteAmount: 180000.0,
      );
      final activeSite = VendorSiteAssignment(
        id: 'asg-active',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        assignedDate: DateTime(2026, 12, 1),
        status: 'Assigned',
        paymentType: 'Bank Loan Customer',
        totalCustomerSiteAmount: 200000.0,
      );

      final cancelledSitePayment = VendorCustomerPayment(
        id: 'p-cancel-site',
        assignmentId: 'asg-cancelled',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        paymentType: 'CASH',
        paymentStage: 'ADVANCE',
        amount: 50000.0,
        paymentDate: DateTime(2026, 11, 10),
        status: 'Approved',
      );

      final loanWithMarginRemark = VendorCustomerPayment(
        id: 'p-loan',
        assignmentId: 'asg-active',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        paymentType: 'BANK_LOAN',
        paymentStage: 'LOAN_CREDIT',
        amount: 150000.0,
        paymentDate: DateTime(2026, 12, 6),
        remarks: 'Bank loan disbursed excluding 10% margin',
        status: 'Approved',
      );

      final summary = SubVendorCustomerReceivablesSummary.compute(
        assignments: [cancelledSite, activeSite],
        customerPayments: [voidPay, cancelledSitePayment, loanWithMarginRemark],
        marginReceipts: const [],
      );

      expect(summary.otherReceivables.pendingAmount, 0.0);
      expect(summary.customerCash.receivedAmount, 0.0);
      expect(summary.loanAccount.receivedAmount, 150000.0);
      expect(summary.flaggedForAdminReviewCount, 0);
    });

    test('CustomerMarginReceipt.fromJson defaults missing amounts to 0 and VendorSiteAssignment recovers totalReceived', () {
      final emptyMr = CustomerMarginReceipt.fromJson(const {'id': 'mr-1'});
      expect(emptyMr.marginAmount, 0.0);
      expect(emptyMr.totalSystemCost, 0.0);
      expect(emptyMr.bankLoanAmount, 0.0);

      final vsa = VendorSiteAssignment.fromJson({
        'id': 'asg-1',
        'vendor_id': 'vnd-1',
        'customer_id': 'cust-1',
        'payment_type': 'Cash Customer',
        'total_customer_site_amount': 190000.0,
        'total_cash_received': 100000.0,
        'total_loan_credited': 0.0,
        'total_customer_received': 0.0,
      });
      expect(vsa.totalCustomerReceived, 100000.0);
    });

    test('SubVendorSettlement treats Cash Customer sites without 90:10 loan defaults', () {
      final cashSite = VendorSiteAssignment(
        id: 'asg-cash',
        vendorId: 'vnd-1',
        customerId: 'cust-1',
        assignedDate: DateTime(2026, 12, 1),
        siteCapacityKw: 3.0,
        ratePerKw: 1000.0,
        vendorCharges: 3000.0,
        paymentType: 'Cash Customer',
        totalCustomerSiteAmount: 180000.0,
        totalCashReceived: 100000.0,
        totalCustomerReceived: 100000.0,
      );

      final settlement = SubVendorSettlement.compute(
        assignment: cashSite,
        materials: const [],
        previousPayouts: const [],
      );

      expect(settlement.expectedLoanPercent, 0.0);
      expect(settlement.isMarginReceiptOnly, isFalse);
      expect(settlement.pendingLoanDisbursement, 0.0);
      expect(settlement.pendingCustomerReceivable, 80000.0);
    });
  });
}
