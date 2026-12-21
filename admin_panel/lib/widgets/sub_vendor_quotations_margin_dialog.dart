import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/bank_loan_quotation_service.dart';
import '../services/margin_money_receipt_service.dart';

/// Read-only Customer Quotation & Margin Receipt Portal Dialog for Web Sub Vendors.
class SubVendorQuotationsMarginDialog extends StatefulWidget {
  final List<SolarQuotation> quotations;
  final List<CustomerMarginReceipt> marginReceipts;
  final SubVendorCustomerReceivablesSummary receivables;
  final List<VendorSiteAssignment> assignments;
  final int initialTab;

  const SubVendorQuotationsMarginDialog({
    super.key,
    required this.quotations,
    required this.marginReceipts,
    required this.receivables,
    required this.assignments,
    this.initialTab = 0,
  });

  @override
  State<SubVendorQuotationsMarginDialog> createState() =>
      _SubVendorQuotationsMarginDialogState();
}

class _SubVendorQuotationsMarginDialogState
    extends State<SubVendorQuotationsMarginDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  String _search = '';
  bool _busy = false;
  final _currency =
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final _dateFmt = DateFormat('dd-MM-yyyy');

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _previewQuotation(SolarQuotation q) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await BankLoanQuotationService.generateQuotationPdfBytes(q);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => Dialog(
          child: SizedBox(
            width: 820,
            height: 680,
            child: Column(
              children: [
                AppBar(
                  backgroundColor: const Color(0xFF0D2B6F),
                  foregroundColor: Colors.white,
                  title: Text('Quotation • ${q.quotationNo}'),
                  automaticallyImplyLeading: false,
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.print),
                      tooltip: 'Print',
                      onPressed: () => BankLoanQuotationService.printQuotationPdf(q),
                    ),
                    IconButton(
                      icon: const Icon(Icons.download),
                      tooltip: 'Download PDF',
                      onPressed: () =>
                          BankLoanQuotationService.downloadQuotationPdf(context, q),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Expanded(
                  child: PdfPreview(
                    build: (_) async => bytes,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    pdfFileName: q.pdfFileName,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewMarginReceipt(CustomerMarginReceipt r) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await MarginMoneyReceiptService.generateReceiptPdfBytes(r);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => Dialog(
          child: SizedBox(
            width: 820,
            height: 680,
            child: Column(
              children: [
                AppBar(
                  backgroundColor: const Color(0xFF047857),
                  foregroundColor: Colors.white,
                  title: Text('Margin Receipt • ${r.receiptNo}'),
                  automaticallyImplyLeading: false,
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.print),
                      tooltip: 'Print',
                      onPressed: () => MarginMoneyReceiptService.printReceipt(r),
                    ),
                    IconButton(
                      icon: const Icon(Icons.download),
                      tooltip: 'Download PDF',
                      onPressed: () => MarginMoneyReceiptService.downloadPdf(r),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Expanded(
                  child: PdfPreview(
                    build: (_) async => bytes,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    pdfFileName: r.pdfFileName,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareQuotationWhatsAppPdf(SolarQuotation q) async {
    if (q.fileUrl != null && q.fileUrl!.trim().isNotEmpty) {
      final cleanPhone = q.mobileNo.replaceAll(RegExp(r'\D'), '');
      final target = cleanPhone.length == 10 ? '91$cleanPhone' : cleanPhone;
      final text = Uri.encodeComponent(
        'SIYA ONE Solar Quotation\n'
        'Customer: ${q.customerName}\n'
        'Quotation No: ${q.quotationNo}\n'
        'Capacity: ${q.systemCapacity}\n'
        'Total Amount: ${_currency.format(q.grandTotal)}\n'
        'PDF: ${q.fileUrl}',
      );
      final uri = Uri.parse(
        target.isNotEmpty
            ? 'https://wa.me/$target?text=$text'
            : 'https://wa.me/?text=$text',
      );
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }
    await BankLoanQuotationService.shareViaWhatsApp(q);
  }

  @override
  Widget build(BuildContext context) {
    final qLower = _search.trim().toLowerCase();
    final filteredQuotes = widget.quotations.where((q) {
      if (qLower.isEmpty) return true;
      return '${q.customerName} ${q.consumerNo} ${q.quotationNo} ${q.systemCapacity}'
          .toLowerCase()
          .contains(qLower);
    }).toList();

    final marginItems = SubVendorCustomerReceivablesSummary.buildMarginReceiptViewItems(
      receipts: widget.marginReceipts,
      receivables: widget.receivables,
      assignments: widget.assignments,
    ).where((item) {
      if (qLower.isEmpty) return true;
      final r = item.receipt;
      return '${r.customerName} ${r.consumerNo} ${r.receiptNo} ${r.paymentMode}'
          .toLowerCase()
          .contains(qLower);
    }).toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 960,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFF0D2B6F),
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.description_outlined, color: Colors.white),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SIYA ONE — Quotations & Margin Receipts',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'Read-only customer documents • View, Print, Download & Share',
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Material(
              color: const Color(0xFFF1F5F9),
              child: TabBar(
                controller: _tabs,
                labelColor: const Color(0xFF0D2B6F),
                indicatorColor: const Color(0xFF0D2B6F),
                tabs: [
                  Tab(text: 'Customer Quotations (${filteredQuotes.length})'),
                  Tab(text: 'Margin Receipts (${marginItems.length})'),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 18),
                  hintText: 'Search by customer name, consumer no, quotation/receipt no...',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  // Tab 1: Customer Quotations
                  filteredQuotes.isEmpty
                      ? const Center(
                          child: Text(
                            'No quotations available for your assigned customers yet.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          itemCount: filteredQuotes.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final q = filteredQuotes[i];
                            return Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: const BorderSide(color: Color(0xFFE2E8F0)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            q.customerName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: Color(0xFF0D2B6F),
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFECFDF5),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            _currency.format(q.grandTotal),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF047857),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 16,
                                      runSpacing: 4,
                                      children: [
                                        Text('Quotation No: ${q.quotationNo}'),
                                        Text('Date: ${_dateFmt.format(q.quotationDate)}'),
                                        Text('Consumer No: ${q.consumerNo}'),
                                        Text('Capacity: ${q.systemCapacity}'),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: () => _previewQuotation(q),
                                          icon: const Icon(Icons.visibility, size: 15),
                                          label: const Text('View'),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              BankLoanQuotationService.downloadQuotationPdf(
                                            context,
                                            q,
                                          ),
                                          icon: const Icon(Icons.download, size: 15),
                                          label: const Text('Download PDF'),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              BankLoanQuotationService.printQuotationPdf(q),
                                          icon: const Icon(Icons.print, size: 15),
                                          label: const Text('Print'),
                                        ),
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(0xFF16A34A),
                                          ),
                                          onPressed: () => _shareQuotationWhatsAppPdf(q),
                                          icon: const Icon(Icons.share, size: 15),
                                          label: const Text('WhatsApp'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                  // Tab 2: Margin Receipts
                  marginItems.isEmpty
                      ? const Center(
                          child: Text(
                            'No margin receipts available for your assigned customers yet.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          itemCount: marginItems.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final item = marginItems[i];
                            final r = item.receipt;
                            return Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: const BorderSide(color: Color(0xFFE2E8F0)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${r.customerName} (${r.consumerNo})',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: Color(0xFF0D2B6F),
                                            ),
                                          ),
                                        ),
                                        Text(
                                          r.receiptNo,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 14,
                                      runSpacing: 4,
                                      children: [
                                        Text('Total Margin: ${_currency.format(item.totalMarginAmount)}'),
                                        Text(
                                          'Received: ${_currency.format(item.amountReceived)}',
                                          style: const TextStyle(
                                            color: Color(0xFF059669),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          'Pending: ${_currency.format(item.pendingAmount)}',
                                          style: TextStyle(
                                            color: item.pendingAmount > 0.01
                                                ? const Color(0xFFDC2626)
                                                : const Color(0xFF059669),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text('Date: ${_dateFmt.format(r.paymentDate)}'),
                                        Text('Mode: ${r.paymentMode}'),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: () => _previewMarginReceipt(r),
                                          icon: const Icon(Icons.visibility, size: 15),
                                          label: const Text('View'),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              MarginMoneyReceiptService.downloadPdf(r),
                                          icon: const Icon(Icons.download, size: 15),
                                          label: const Text('Download PDF'),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              MarginMoneyReceiptService.printReceipt(r),
                                          icon: const Icon(Icons.print, size: 15),
                                          label: const Text('Print'),
                                        ),
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(0xFF16A34A),
                                          ),
                                          onPressed: () =>
                                              MarginMoneyReceiptService.shareViaWhatsApp(
                                            receipt: r,
                                          ),
                                          icon: const Icon(Icons.share, size: 15),
                                          label: const Text('WhatsApp'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
