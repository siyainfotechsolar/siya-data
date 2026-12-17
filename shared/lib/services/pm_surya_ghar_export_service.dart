import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/pm_surya_ghar.dart';
import 'pm_surya_ghar_engine.dart';

class PmSuryaGharExportService {
  static final DateFormat _df = DateFormat('dd/MM/yyyy');
  static final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');

  static String _fmtDate(DateTime? d) => d == null ? '-' : _df.format(d.toLocal());

  static String _fmtAmount(double? amt) {
    if (amt == null) return '-';
    return 'Rs. ${amt.toStringAsFixed(0)}';
  }

  /// Build Excel (.xlsx) bytes for any of the 13 PM Surya Ghar reports.
  static Uint8List buildReportExcel({
    required PmReportType reportType,
    required List<PmSuryaGharRegistration> records,
    required PmSearchFilters filters,
  }) {
    final rows = PmSuryaGharEngine.filterForReport(reportType, records, filters);
    final excel = Excel.createExcel();
    const sheetName = 'PM Surya Ghar Report';
    final sheet = excel[sheetName];
    excel.setDefaultSheet(sheetName);

    sheet.appendRow([TextCellValue('SIYA ONE - PM Surya Ghar: ${reportType.title}')]);
    sheet.appendRow([TextCellValue('Generated: ${_dtf.format(DateTime.now())}')]);
    sheet.appendRow([TextCellValue('Applied Filters: ${PmSuryaGharEngine.describeFilters(filters)}')]);
    sheet.appendRow([TextCellValue('Total Records: ${rows.length}')]);
    sheet.appendRow([TextCellValue('')]);

    final headers = <String>[
      'Sr.',
      'Customer Name',
      'Mobile',
      'Consumer No',
      'DISCOM',
      'Branch',
      'Village',
      'Capacity',
      'Doc Received Date',
      'Assigned Staff',
      'Doc Status',
      'Registration Status',
      'Payment Type',
      'Quotation / Applied (Rs.)',
      'Received / Disbursed (Rs.)',
      'Balance / Pending (Rs.)',
      'Portal Reg ID',
      'Registration Date',
      'Remarks',
    ];
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());

    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final isCash = r.paymentType == PmPaymentType.cash;
      final isLoan = r.paymentType == PmPaymentType.loan;
      final baseAmt = isCash
          ? (r.quotationAmount ?? 0)
          : (isLoan ? (r.sanctionedAmount ?? r.appliedLoanAmount ?? 0) : 0);
      final recAmt = isCash
          ? r.totalAmountReceived
          : (isLoan ? (r.disbursedAmount ?? 0) : 0);
      final pendAmt = isCash ? r.cashBalanceAmount : (isLoan ? r.pendingLoanAmount : 0);

      sheet.appendRow([
        IntCellValue(i + 1),
        TextCellValue(r.customerName),
        TextCellValue(r.mobile),
        TextCellValue(r.consumerNo),
        TextCellValue(r.discomName),
        TextCellValue(r.branchName),
        TextCellValue(r.villageName),
        TextCellValue(r.systemCapacity),
        TextCellValue(_fmtDate(r.documentReceivedDate)),
        TextCellValue(r.assignedStaffName ?? 'Unassigned'),
        TextCellValue(r.documentCompletionStatus),
        TextCellValue(r.registrationStatus),
        TextCellValue(r.paymentType),
        DoubleCellValue(baseAmt.toDouble()),
        DoubleCellValue(recAmt.toDouble()),
        DoubleCellValue(pendAmt.toDouble()),
        TextCellValue(r.portalRegistrationId ?? '-'),
        TextCellValue(_fmtDate(r.registrationDate)),
        TextCellValue(r.remarks ?? ''),
      ]);
    }

    final saved = excel.save();
    return Uint8List.fromList(saved ?? []);
  }

  /// Build PDF bytes for any of the 13 PM Surya Ghar reports.
  static Future<Uint8List> buildReportPdf({
    required PmReportType reportType,
    required List<PmSuryaGharRegistration> records,
    required PmSearchFilters filters,
  }) async {
    final rows = PmSuryaGharEngine.filterForReport(reportType, records, filters);
    final summary = PmSuryaGharEngine.computeDashboardSummary(rows);
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(20),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'SIYA ONE - PM Surya Ghar: ${reportType.title}',
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.deepOrange800,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Filters: ${PmSuryaGharEngine.describeFilters(filters)}',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('Generated: ${_dtf.format(DateTime.now())}', style: const pw.TextStyle(fontSize: 8.5)),
                  pw.Text(
                    'Total: ${rows.length} | Registered: ${summary.registeredSuccessfully} | Ready: ${summary.readyForRegistration}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                  ),
                ],
              ),
            ],
          ),
          pw.Divider(height: 14),
          if (rows.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 24),
              child: pw.Center(child: pw.Text('No matching records for the applied filters.')),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.deepOrange700),
              cellStyle: const pw.TextStyle(fontSize: 7.2),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              headers: const [
                '#',
                'Customer',
                'Mobile',
                'Consumer No',
                'Branch',
                'Village',
                'kW',
                'Staff',
                'Docs',
                'Reg Status',
                'Payment',
                'Pending',
                'Portal ID',
              ],
              data: List.generate(rows.length, (i) {
                final r = rows[i];
                final pend = r.paymentType == PmPaymentType.cash
                    ? _fmtAmount(r.cashBalanceAmount)
                    : (r.paymentType == PmPaymentType.loan ? _fmtAmount(r.pendingLoanAmount) : '-');
                return [
                  '${i + 1}',
                  r.customerName,
                  r.mobile,
                  r.consumerNo,
                  r.branchName,
                  r.villageName,
                  r.systemCapacity,
                  r.assignedStaffName ?? '-',
                  r.documentCompletionStatus,
                  r.registrationStatus,
                  r.paymentType,
                  pend,
                  r.portalRegistrationId ?? '-',
                ];
              }),
            ),
        ],
      ),
    );

    return pdf.save();
  }

  /// Build Village-wise Summary Excel (.xlsx) with all 14 required columns.
  static Uint8List buildVillageSummaryExcel({
    required List<PmVillageSummaryRow> rows,
    String filterDescription = 'All Records',
  }) {
    final excel = Excel.createExcel();
    const sheetName = 'Village Summary';
    final sheet = excel[sheetName];
    excel.setDefaultSheet(sheetName);

    sheet.appendRow([TextCellValue('SIYA ONE - PM Surya Ghar Village-Wise Summary Report')]);
    sheet.appendRow([TextCellValue('Generated: ${_dtf.format(DateTime.now())}')]);
    sheet.appendRow([TextCellValue('Filters: $filterDescription')]);
    sheet.appendRow([TextCellValue('')]);

    sheet.appendRow([
      TextCellValue('Village Name'),
      TextCellValue('Branch'),
      TextCellValue('Total Customers'),
      TextCellValue('Documents Pending'),
      TextCellValue('Documents Complete'),
      TextCellValue('Waiting for Portal'),
      TextCellValue('Ready for Registration'),
      TextCellValue('Registration Pending'),
      TextCellValue('Registration Completed'),
      TextCellValue('Registration Failed'),
      TextCellValue('Correction Required'),
      TextCellValue('Cash Customers'),
      TextCellValue('Loan Customers'),
      TextCellValue('Not Decided Customers'),
      TextCellValue('Cash Payment Pending'),
      TextCellValue('Loan Application Pending'),
      TextCellValue('Loan Disbursement Pending'),
    ]);

    for (final v in rows) {
      sheet.appendRow([
        TextCellValue(v.villageName),
        TextCellValue(v.branchName),
        IntCellValue(v.totalCustomers),
        IntCellValue(v.documentsPending),
        IntCellValue(v.documentsComplete),
        IntCellValue(v.waitingForPortal),
        IntCellValue(v.readyForRegistration),
        IntCellValue(v.registrationPending),
        IntCellValue(v.registeredSuccessfully),
        IntCellValue(v.registrationFailed),
        IntCellValue(v.correctionRequired),
        IntCellValue(v.cashCustomers),
        IntCellValue(v.loanCustomers),
        IntCellValue(v.notDecidedCustomers),
        IntCellValue(v.cashPaymentPending),
        IntCellValue(v.loanApplicationPending),
        IntCellValue(v.loanDisbursementPending),
      ]);
    }

    final saved = excel.save();
    return Uint8List.fromList(saved ?? []);
  }

  /// Build Village-wise Summary PDF with all 14 required columns.
  static Future<Uint8List> buildVillageSummaryPdf({
    required List<PmVillageSummaryRow> rows,
    String filterDescription = 'All Records',
  }) async {
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(18),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'SIYA ONE - PM Surya Ghar Village-Wise Summary Report',
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.deepOrange800,
                    ),
                  ),
                  pw.Text('Filters: $filterDescription', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                ],
              ),
              pw.Text('Generated: ${_dtf.format(DateTime.now())}', style: const pw.TextStyle(fontSize: 8.5)),
            ],
          ),
          pw.Divider(height: 12),
          if (rows.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 20),
              child: pw.Center(child: pw.Text('No village data available.')),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.deepOrange700),
              cellStyle: const pw.TextStyle(fontSize: 6.8),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
              headers: const [
                'Village',
                'Total',
                'Docs Pend',
                'Docs Done',
                'Wait Portal',
                'Ready Reg',
                'Reg Pend',
                'Completed',
                'Failed',
                'Correction',
                'Cash',
                'Loan',
                'Not Dec.',
                'Cash Pend',
                'Loan App Pend',
                'Loan Disb Pend',
              ],
              data: rows
                  .map((v) => [
                        v.villageName,
                        '${v.totalCustomers}',
                        '${v.documentsPending}',
                        '${v.documentsComplete}',
                        '${v.waitingForPortal}',
                        '${v.readyForRegistration}',
                        '${v.registrationPending}',
                        '${v.registeredSuccessfully}',
                        '${v.registrationFailed}',
                        '${v.correctionRequired}',
                        '${v.cashCustomers}',
                        '${v.loanCustomers}',
                        '${v.notDecidedCustomers}',
                        '${v.cashPaymentPending}',
                        '${v.loanApplicationPending}',
                        '${v.loanDisbursementPending}',
                      ])
                  .toList(),
            ),
        ],
      ),
    );
    return pdf.save();
  }
}
