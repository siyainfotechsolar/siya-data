import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/sub_vendor.dart';
import '../models/sub_vendor_customer_receivables.dart';
import 'sub_vendor_financial_engine.dart';

/// Shared, byte-identical PDF & Excel (.xlsx) generator used by both Admin Panel
/// and Android Mobile App for Monthly Statements, Account Ledgers, and Material Outwards.
class SubVendorStatementBuilder {
  static const PdfColor _navy = PdfColor.fromInt(0xFF0D2B6F);
  static const PdfColor _green = PdfColor.fromInt(0xFF059669);
  static const PdfColor _amber = PdfColor.fromInt(0xFFD97706);
  static const PdfColor _red = PdfColor.fromInt(0xFFDC2626);
  static const PdfColor _slateDark = PdfColor.fromInt(0xFF0F172A);
  static const PdfColor _slateBody = PdfColor.fromInt(0xFF334155);
  static const PdfColor _slateLight = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5E1);

  static final NumberFormat _rs = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 2);
  static final DateFormat _df = DateFormat('dd-MM-yyyy');

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.left,
    PdfColor? color,
    double fontSize = 8,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? (bold ? _slateDark : _slateBody),
        ),
      ),
    );
  }

  static pw.Widget _summaryBox(String label, String value, PdfColor accent) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(7),
        decoration: pw.BoxDecoration(
          color: _slateLight,
          border: pw.Border.all(color: _border, width: 0.6),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
            pw.SizedBox(height: 2),
            pw.Text(value, style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: accent)),
          ],
        ),
      ),
    );
  }

  /// Generates a certified A4 PDF for the Monthly Account Statement (Section 10)
  /// showing Opening Material & Advance balances, GST Breakup (CGST/SGST/IGST),
  /// Material Outwards, Payments Received, Advance/Refunds, and Closing Balances.
  static Future<Uint8List> buildMonthlyStatementPdf({
    required SubVendor vendor,
    required SubVendorMonthlyStatement statement,
    SubVendorCustomerReceivablesSummary? receivablesSummary,
    pw.ThemeData? pdfTheme,
  }) async {
    final doc = pw.Document(theme: pdfTheme);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        header: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: _border, width: 1.2)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('SIYA INFOTECH & SOLAR ENERGY',
                      style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _navy)),
                  pw.Text('Sub Vendor Monthly Account Statement - ${statement.monthLabel}',
                      style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: _green)),
                  pw.Text('Sub Vendor: ${vendor.name} (${vendor.vendorCode}) | Mob: ${vendor.mobile}',
                      style: const pw.TextStyle(fontSize: 8.5, color: _slateDark)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('Generated: ${_df.format(DateTime.now())}',
                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                  pw.Text('GST Breakdown Record', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                ],
              ),
            ],
          ),
        ),
        footer: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 8),
          padding: const pw.EdgeInsets.only(top: 4),
          decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _border, width: 0.5))),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Note: Recording GST breakdown does not by itself imply issuance of a GST tax invoice.',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
              ),
              pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                  style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600)),
            ],
          ),
        ),
        build: (ctx) => [
          pw.SizedBox(height: 10),
          // Section A & B Opening / Closing KPI Cards
          pw.Row(
            children: [
              _summaryBox('Opening Material Rec.', _rs.format(statement.openingMaterialReceivable), _navy),
              pw.SizedBox(width: 6),
              _summaryBox('Month Outward (Incl. GST)', _rs.format(statement.totalMaterialValue), _amber),
              pw.SizedBox(width: 6),
              _summaryBox('Material Payment Recd', _rs.format(statement.totalMaterialPaymentReceived), _green),
              pw.SizedBox(width: 6),
              _summaryBox('Closing Material Rec.', _rs.format(statement.closingMaterialReceivable),
                  statement.closingMaterialReceivable > 0.01 ? _red : _green),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Row(
            children: [
              _summaryBox('Opening Advance Bal.', _rs.format(statement.openingAdvanceBalance), _navy),
              pw.SizedBox(width: 6),
              _summaryBox('Advance Given', _rs.format(statement.totalAdvanceGiven), _amber),
              pw.SizedBox(width: 6),
              _summaryBox('Advance Refund Recd', _rs.format(statement.totalAdvanceRefundReceived), _green),
              pw.SizedBox(width: 6),
              _summaryBox('Closing Advance Bal.', _rs.format(statement.closingAdvanceBalance),
                  statement.closingAdvanceBalance > 0.01 ? _red : _green),
            ],
          ),
          pw.SizedBox(height: 10),
          // GST Summary Bar
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: _slateLight,
              border: pw.Border.all(color: _border, width: 0.6),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Taxable Value: ${_rs.format(statement.totalTaxableAmount)}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _slateDark)),
                pw.Text('CGST: ${_rs.format(statement.totalCgst)}', style: const pw.TextStyle(fontSize: 8.5)),
                pw.Text('SGST: ${_rs.format(statement.totalSgst)}', style: const pw.TextStyle(fontSize: 8.5)),
                pw.Text('IGST: ${_rs.format(statement.totalIgst)}', style: const pw.TextStyle(fontSize: 8.5)),
                pw.Text('Total GST: ${_rs.format(statement.totalGst)}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _navy)),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Text('Material Outwards (${statement.monthLabel})',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy)),
          pw.SizedBox(height: 4),
          if (statement.outwards.isEmpty)
            pw.Text('No active material outwards in this month.', style: const pw.TextStyle(fontSize: 8.5))
          else
            pw.Table(
              border: pw.TableBorder.all(color: _border, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.2),
                1: const pw.FlexColumnWidth(1.6),
                2: const pw.FlexColumnWidth(1.8),
                3: const pw.FlexColumnWidth(1.3),
                4: const pw.FlexColumnWidth(1.2),
                5: const pw.FlexColumnWidth(1.3),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _navy),
                  children: [
                    _cell('Date', bold: true, color: PdfColors.white),
                    _cell('Outward No', bold: true, color: PdfColors.white),
                    _cell('Site / Supply', bold: true, color: PdfColors.white),
                    _cell('Taxable', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                    _cell('GST', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                    _cell('Total', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                  ],
                ),
                ...statement.outwards.map((o) => pw.TableRow(
                      children: [
                        _cell(_df.format(o.outwardDate)),
                        _cell(o.outwardNumber, bold: true),
                        _cell('${o.customerName ?? 'General'} (${o.isInterState ? 'IGST' : 'CGST+SGST'})'),
                        _cell(_rs.format(o.subtotal), align: pw.TextAlign.right),
                        _cell(_rs.format(o.totalGst), align: pw.TextAlign.right),
                        _cell(_rs.format(o.totalValue), bold: true, align: pw.TextAlign.right),
                      ],
                    )),
              ],
            ),
          pw.SizedBox(height: 12),
          pw.Text('Ledger & Payment Transactions (${statement.monthLabel})',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy)),
          pw.SizedBox(height: 4),
          if (statement.ledgerEntries.isEmpty)
            pw.Text('No ledger or payment entries in this month.', style: const pw.TextStyle(fontSize: 8.5))
          else
            pw.Table(
              border: pw.TableBorder.all(color: _border, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.1),
                1: const pw.FlexColumnWidth(1.4),
                2: const pw.FlexColumnWidth(2.6),
                3: const pw.FlexColumnWidth(1.0),
                4: const pw.FlexColumnWidth(1.2),
                5: const pw.FlexColumnWidth(1.2),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _navy),
                  children: [
                    _cell('Date', bold: true, color: PdfColors.white),
                    _cell('Ref No', bold: true, color: PdfColors.white),
                    _cell('Particulars / Status', bold: true, color: PdfColors.white),
                    _cell('Mode', bold: true, color: PdfColors.white),
                    _cell('Credit', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                    _cell('Debit', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                  ],
                ),
                ...statement.ledgerEntries.map((e) => pw.TableRow(
                      decoration: e.isCancelled ? const pw.BoxDecoration(color: PdfColors.red50) : null,
                      children: [
                        _cell(_df.format(e.transactionDate)),
                        _cell(e.referenceNumber, bold: true),
                        _cell(e.isCancelled
                            ? '[CANCELLED: ${e.cancellationReason ?? ''}] ${e.particulars}'
                            : e.particulars),
                        _cell(e.paymentMode),
                        _cell(
                          !e.isCancelled && e.creditAmount > 0 ? _rs.format(e.creditAmount) : '-',
                          color: _green,
                          align: pw.TextAlign.right,
                        ),
                        _cell(
                          !e.isCancelled && e.debitAmount > 0 ? _rs.format(e.debitAmount) : '-',
                          color: _amber,
                          align: pw.TextAlign.right,
                        ),
                      ],
                    )),
              ],
            ),
          if (receivablesSummary != null) ...[
            pw.SizedBox(height: 12),
            pw.Text('Customer Receivables (Separate Accounts Summary)',
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy)),
            pw.SizedBox(height: 4),
            pw.Table(
              border: pw.TableBorder.all(color: _border, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(2.2),
                1: const pw.FlexColumnWidth(1.3),
                2: const pw.FlexColumnWidth(1.3),
                3: const pw.FlexColumnWidth(1.3),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _navy),
                  children: [
                    _cell('Receivable Account', bold: true, color: PdfColors.white),
                    _cell('Total', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                    _cell('Received / Disb.', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                    _cell('Pending', bold: true, color: PdfColors.white, align: pw.TextAlign.right),
                  ],
                ),
                for (final cat in [
                  receivablesSummary.marginReceipt,
                  receivablesSummary.customerCash,
                  receivablesSummary.loanAccount,
                  receivablesSummary.otherReceivables,
                ])
                  pw.TableRow(
                    children: [
                      _cell(cat.category.label, bold: true),
                      _cell(_rs.format(cat.totalAmount), align: pw.TextAlign.right),
                      _cell(_rs.format(cat.receivedAmount), color: _green, align: pw.TextAlign.right),
                      _cell(_rs.format(cat.pendingAmount), color: _amber, align: pw.TextAlign.right),
                    ],
                  ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _slateLight),
                  children: [
                    _cell('Total Customer Receivables', bold: true),
                    _cell(_rs.format(receivablesSummary.totalReceivablesContractValue), bold: true, align: pw.TextAlign.right),
                    _cell(_rs.format(receivablesSummary.totalAmountReceived), bold: true, color: _green, align: pw.TextAlign.right),
                    _cell(_rs.format(receivablesSummary.totalPendingAmount), bold: true, color: _red, align: pw.TextAlign.right),
                  ],
                ),
                pw.TableRow(
                  children: [
                    _cell('Overdue Amount (Separate)', bold: true, color: _red),
                    _cell('-', align: pw.TextAlign.right),
                    _cell('-', align: pw.TextAlign.right),
                    _cell(_rs.format(receivablesSummary.totalOverdueAmount), bold: true, color: _red, align: pw.TextAlign.right),
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  /// Generates a complete multi-sheet `.xlsx` Excel workbook for the Monthly Statement
  /// using `package:excel` (used identically on both Admin Panel and Android App).
  static Uint8List buildMonthlyStatementExcel({
    required SubVendor vendor,
    required SubVendorMonthlyStatement statement,
    SubVendorCustomerReceivablesSummary? receivablesSummary,
  }) {
    final excel = Excel.createExcel();
    final sheetSummary = excel['Monthly Summary'];
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    sheetSummary.appendRow([TextCellValue('SIYA ONE — SUB VENDOR MONTHLY ACCOUNT STATEMENT')]);
    sheetSummary.appendRow([TextCellValue('Sub Vendor'), TextCellValue('${vendor.name} (${vendor.vendorCode})')]);
    sheetSummary.appendRow([TextCellValue('Mobile'), TextCellValue(vendor.mobile)]);
    sheetSummary.appendRow([TextCellValue('Month'), TextCellValue(statement.monthLabel)]);
    sheetSummary.appendRow([]);

    sheetSummary.appendRow([TextCellValue('SECTION'), TextCellValue('PARTICULAR'), TextCellValue('AMOUNT (INR)')]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('Opening Material Receivable'), DoubleCellValue(statement.openingMaterialReceivable)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('Taxable Material Outward'), DoubleCellValue(statement.totalTaxableAmount)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('CGST'), DoubleCellValue(statement.totalCgst)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('SGST'), DoubleCellValue(statement.totalSgst)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('IGST'), DoubleCellValue(statement.totalIgst)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('Total GST'), DoubleCellValue(statement.totalGst)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('Total Material Value (Incl. GST)'), DoubleCellValue(statement.totalMaterialValue)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('Material Payment Received'), DoubleCellValue(statement.totalMaterialPaymentReceived)]);
    sheetSummary.appendRow([TextCellValue('A. Material Account'), TextCellValue('Closing Material Receivable'), DoubleCellValue(statement.closingMaterialReceivable)]);
    sheetSummary.appendRow([]);
    sheetSummary.appendRow([TextCellValue('B. Advance / Deposit Account'), TextCellValue('Opening Advance Balance'), DoubleCellValue(statement.openingAdvanceBalance)]);
    sheetSummary.appendRow([TextCellValue('B. Advance / Deposit Account'), TextCellValue('Advance Given'), DoubleCellValue(statement.totalAdvanceGiven)]);
    sheetSummary.appendRow([TextCellValue('B. Advance / Deposit Account'), TextCellValue('Advance / Deposit Refund Received'), DoubleCellValue(statement.totalAdvanceRefundReceived)]);
    sheetSummary.appendRow([TextCellValue('B. Advance / Deposit Account'), TextCellValue('Closing Advance Balance'), DoubleCellValue(statement.closingAdvanceBalance)]);
    sheetSummary.appendRow([]);
    sheetSummary.appendRow([
      TextCellValue('C. Net Outstanding'),
      TextCellValue(statement.isNetPayable ? 'Net Payable to Sub-Vendor (Cr)' : 'Net Receivable from Sub-Vendor (Dr)'),
      DoubleCellValue(statement.closingNetBalance.abs()),
    ]);
    if (receivablesSummary != null) {
      sheetSummary.appendRow([]);
      sheetSummary.appendRow([
        TextCellValue('D. Customer Receivables (Separate)'),
        TextCellValue('Total Contract'),
        DoubleCellValue(receivablesSummary.totalReceivablesContractValue),
      ]);
      sheetSummary.appendRow([
        TextCellValue('D. Customer Receivables (Separate)'),
        TextCellValue('Total Amount Received'),
        DoubleCellValue(receivablesSummary.totalAmountReceived),
      ]);
      sheetSummary.appendRow([
        TextCellValue('D. Customer Receivables (Separate)'),
        TextCellValue('Total Pending Receivables'),
        DoubleCellValue(receivablesSummary.totalPendingAmount),
      ]);
      sheetSummary.appendRow([
        TextCellValue('D. Customer Receivables (Separate)'),
        TextCellValue('Total Overdue (Separate)'),
        DoubleCellValue(receivablesSummary.totalOverdueAmount),
      ]);
      for (final cat in [
        receivablesSummary.marginReceipt,
        receivablesSummary.customerCash,
        receivablesSummary.loanAccount,
        receivablesSummary.otherReceivables,
      ]) {
        sheetSummary.appendRow([
          TextCellValue(cat.category.label),
          TextCellValue('Total / Received / Pending'),
          DoubleCellValue(cat.totalAmount),
          DoubleCellValue(cat.receivedAmount),
          DoubleCellValue(cat.pendingAmount),
        ]);
      }
    }

    final sheetOutward = excel['Material Outwards'];
    sheetOutward.appendRow([
      TextCellValue('Date'),
      TextCellValue('Transaction ID'),
      TextCellValue('Site'),
      TextCellValue('Material'),
      TextCellValue('Qty'),
      TextCellValue('Unit'),
      TextCellValue('Rate'),
      TextCellValue('GST Mode'),
      TextCellValue('Supply Type'),
      TextCellValue('Basic Amount'),
      TextCellValue('GST %'),
      TextCellValue('CGST'),
      TextCellValue('SGST'),
      TextCellValue('IGST'),
      TextCellValue('Total GST'),
      TextCellValue('Final Amount'),
      TextCellValue('Status'),
      TextCellValue('Remarks'),
    ]);
    for (final o in statement.outwards) {
      if (o.items.isEmpty) {
        sheetOutward.appendRow([
          TextCellValue(_df.format(o.outwardDate)),
          TextCellValue(o.outwardNumber),
          TextCellValue(o.customerName ?? 'General'),
          TextCellValue('Material Outward (${o.totalItems > 0 ? o.totalItems : 1} items)'),
          DoubleCellValue(o.totalQuantity),
          TextCellValue('LOT'),
          DoubleCellValue(o.subtotal > 0 ? o.subtotal : o.totalValue),
          TextCellValue(o.gstMode),
          TextCellValue(o.taxSupplyType),
          DoubleCellValue(o.subtotal > 0 ? o.subtotal : o.totalValue),
          DoubleCellValue(SubVendorFinancialEngine.inferGstRateFromHeader(
            taxable: o.subtotal > 0 ? o.subtotal : o.totalValue,
            gstAmount: o.totalGst,
          )),
          DoubleCellValue(o.totalCgst),
          DoubleCellValue(o.totalSgst),
          DoubleCellValue(o.totalIgst),
          DoubleCellValue(o.totalGst),
          DoubleCellValue(o.totalValue),
          TextCellValue(o.status),
          TextCellValue(o.remarks ?? ''),
        ]);
        continue;
      }
      for (final item in o.items) {
        sheetOutward.appendRow([
          TextCellValue(_df.format(o.outwardDate)),
          TextCellValue(o.outwardNumber),
          TextCellValue(o.customerName ?? 'General'),
          TextCellValue(item.materialName),
          DoubleCellValue(item.quantity),
          TextCellValue(item.unit),
          DoubleCellValue(item.unitRate),
          TextCellValue(item.gstMode),
          TextCellValue(item.taxSupplyType),
          DoubleCellValue(item.baseAmount),
          DoubleCellValue(item.gstPercentage),
          DoubleCellValue(item.cgstAmount),
          DoubleCellValue(item.sgstAmount),
          DoubleCellValue(item.igstAmount),
          DoubleCellValue(item.gstAmount),
          DoubleCellValue(item.totalPrice),
          TextCellValue(o.status),
          TextCellValue(o.remarks ?? ''),
        ]);
      }
    }

    final sheetLedger = excel['Ledger Transactions'];
    sheetLedger.appendRow([
      TextCellValue('Date'),
      TextCellValue('Reference ID'),
      TextCellValue('Type'),
      TextCellValue('Account'),
      TextCellValue('Particulars'),
      TextCellValue('Mode'),
      TextCellValue('Credit (INR)'),
      TextCellValue('Debit (INR)'),
      TextCellValue('Status'),
      TextCellValue('Remarks / Cancel Reason'),
    ]);
    for (final e in statement.ledgerEntries) {
      sheetLedger.appendRow([
        TextCellValue(_df.format(e.transactionDate)),
        TextCellValue(e.referenceNumber),
        TextCellValue(e.typeLabel),
        TextCellValue(e.category),
        TextCellValue(e.particulars),
        TextCellValue(e.paymentMode),
        DoubleCellValue(e.isCancelled ? 0.0 : e.creditAmount),
        DoubleCellValue(e.isCancelled ? 0.0 : e.debitAmount),
        TextCellValue(e.status),
        TextCellValue(e.isCancelled ? (e.cancellationReason ?? 'Cancelled') : (e.remarks ?? '')),
      ]);
    }

    final bytes = excel.encode();
    return Uint8List.fromList(bytes ?? []);
  }
}
