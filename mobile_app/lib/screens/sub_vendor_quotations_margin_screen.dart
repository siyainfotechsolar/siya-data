import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';

import '../services/bank_loan_quotation_service.dart';
import '../services/margin_money_receipt_service.dart';
import '../services/sub_vendor_service.dart';

/// Read-only Customer Quotation & Margin Receipt Viewer for Sub Vendors on Android.
/// - Sub Vendors can View, Download PDF, Print, and Share via WhatsApp.
/// - Sub Vendors CANNOT edit quotation amounts, margin amounts, or official receipts.
class SubVendorQuotationsMarginScreen extends StatefulWidget {
  final SubVendor vendor;
  final List<SolarQuotation> initialQuotations;
  final List<CustomerMarginReceipt> initialMarginReceipts;
  final SubVendorCustomerReceivablesSummary receivables;
  final List<VendorSiteAssignment> assignments;
  final int initialTabIndex;

  const SubVendorQuotationsMarginScreen({
    super.key,
    required this.vendor,
    required this.initialQuotations,
    required this.initialMarginReceipts,
    required this.receivables,
    required this.assignments,
    this.initialTabIndex = 0,
  });

  @override
  State<SubVendorQuotationsMarginScreen> createState() =>
      _SubVendorQuotationsMarginScreenState();
}

class _SubVendorQuotationsMarginScreenState
    extends State<SubVendorQuotationsMarginScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0D2B6F);
  static const Color _green = Color(0xFF059669);
  static const Color _red = Color(0xFFDC2626);

  late TabController _tabs;
  late List<SolarQuotation> _quotations;
  late List<CustomerMarginReceipt> _marginReceipts;
  String _search = '';
  bool _busy = false;
  bool _refreshing = false;
  final _currency =
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final _dateFmt = DateFormat('dd-MM-yyyy');

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _quotations = List<SolarQuotation>.from(widget.initialQuotations);
    _marginReceipts =
        List<CustomerMarginReceipt>.from(widget.initialMarginReceipts);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      final results = await Future.wait([
        SubVendorService.fetchQuotationsForSites(
          assignments: widget.assignments,
          subVendorId: widget.vendor.id,
        ),
        SubVendorService.fetchMarginReceiptsForSites(
          assignments: widget.assignments,
          subVendorId: widget.vendor.id,
        ),
      ]);
      if (mounted) {
        setState(() {
          _quotations = results[0] as List<SolarQuotation>;
          _marginReceipts = results[1] as List<CustomerMarginReceipt>;
          _refreshing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _refreshing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Refresh failed: $e')),
        );
      }
    }
  }

  Future<void> _handleQuotationAction(SolarQuotation q, String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (action == 'print') {
        await BankLoanQuotationService.printQuotationPdf(q);
      } else {
        final file = await BankLoanQuotationService.generateQuotationPdf(
          quotation: q,
        );
        if (!mounted) return;
        if (action == 'view') {
          await BankLoanQuotationService.previewQuotation(file);
        } else if (action == 'download') {
          final saved =
              await BankLoanQuotationService.downloadQuotation(file, q);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Saved: ${saved.path}'),
                backgroundColor: _green,
              ),
            );
          }
        } else if (action == 'whatsapp_pdf') {
          await BankLoanQuotationService.shareQuotation(file, q);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleMarginAction(
    CustomerMarginReceipt r,
    String action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (action == 'print') {
        await MarginMoneyReceiptService.printReceiptPdf(r);
      } else {
        final file = await MarginMoneyReceiptService.generateReceiptPdf(
          receipt: r,
        );
        if (!mounted) return;
        if (action == 'view') {
          await MarginMoneyReceiptService.previewReceipt(file);
        } else if (action == 'download') {
          final saved = await MarginMoneyReceiptService.downloadReceipt(file, r);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Saved: ${saved.path}'),
                backgroundColor: _green,
              ),
            );
          }
        } else if (action == 'whatsapp_pdf') {
          await MarginMoneyReceiptService.shareReceipt(file, r);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e'), backgroundColor: _red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qLower = _search.trim().toLowerCase();
    final filteredQuotes = _quotations.where((q) {
      if (qLower.isEmpty) return true;
      return '${q.customerName} ${q.consumerNo} ${q.quotationNo} ${q.systemCapacity}'
          .toLowerCase()
          .contains(qLower);
    }).toList();

    final marginItems =
        SubVendorCustomerReceivablesSummary.buildMarginReceiptViewItems(
      receipts: _marginReceipts,
      receivables: widget.receivables,
      assignments: widget.assignments,
    ).where((item) {
      if (qLower.isEmpty) return true;
      final r = item.receipt;
      return '${r.customerName} ${r.consumerNo} ${r.receiptNo} ${r.paymentMode}'
          .toLowerCase()
          .contains(qLower);
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SIYA ONE — Quotations & Receipts',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
            ),
            Text(
              'Read-only customer documents • View, Print & Share',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshing ? null : _refresh,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: const Color(0xFFF59E0B),
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(text: 'Quotations (${filteredQuotes.length})'),
            Tab(text: 'Margin Receipts (${marginItems.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_busy || _refreshing) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, size: 18),
                hintText: 'Search customer name, consumer no, quote/receipt no...',
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                // 1. Customer Quotations Tab
                RefreshIndicator(
                  onRefresh: _refresh,
                  child: filteredQuotes.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 90),
                            Icon(Icons.description_outlined,
                                size: 46, color: Colors.grey),
                            SizedBox(height: 10),
                            Center(
                              child: Text(
                                'No customer quotations available yet.',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: filteredQuotes.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final q = filteredQuotes[i];
                            return Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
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
                                              fontSize: 14.5,
                                              color: _navy,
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
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            _currency.format(q.grandTotal),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: _green,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Quotation No: ${q.quotationNo} • Date: ${_dateFmt.format(q.quotationDate)}',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Consumer No: ${q.consumerNo} • Capacity: ${q.systemCapacity}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade700),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        _actionBtn(
                                          icon: Icons.visibility,
                                          label: 'View',
                                          onTap: () =>
                                              _handleQuotationAction(q, 'view'),
                                        ),
                                        _actionBtn(
                                          icon: Icons.download,
                                          label: 'Download',
                                          onTap: () => _handleQuotationAction(
                                              q, 'download'),
                                        ),
                                        _actionBtn(
                                          icon: Icons.print,
                                          label: 'Print',
                                          onTap: () => _handleQuotationAction(
                                              q, 'print'),
                                        ),
                                        _whatsappBtn(
                                          onTap: () => _handleQuotationAction(
                                              q, 'whatsapp_pdf'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                // 2. Margin Receipts Tab
                RefreshIndicator(
                  onRefresh: _refresh,
                  child: marginItems.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 90),
                            Icon(Icons.receipt_long_outlined,
                                size: 46, color: Colors.grey),
                            SizedBox(height: 10),
                            Center(
                              child: Text(
                                'No margin receipts available yet.',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: marginItems.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            final item = marginItems[i];
                            final r = item.receipt;
                            return Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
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
                                            r.customerName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14.5,
                                              color: _navy,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          r.receiptNo,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Consumer No: ${r.consumerNo} • Date: ${_dateFmt.format(r.paymentDate)} • Mode: ${r.paymentMode}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade700),
                                    ),
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          _amountCol(
                                            'Total Margin',
                                            _currency
                                                .format(item.totalMarginAmount),
                                            _navy,
                                          ),
                                          _amountCol(
                                            'Received',
                                            _currency
                                                .format(item.amountReceived),
                                            _green,
                                          ),
                                          _amountCol(
                                            'Pending',
                                            _currency
                                                .format(item.pendingAmount),
                                            item.pendingAmount > 0.01
                                                ? _red
                                                : _green,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        _actionBtn(
                                          icon: Icons.visibility,
                                          label: 'View',
                                          onTap: () =>
                                              _handleMarginAction(r, 'view'),
                                        ),
                                        _actionBtn(
                                          icon: Icons.download,
                                          label: 'Download',
                                          onTap: () => _handleMarginAction(
                                              r, 'download'),
                                        ),
                                        _actionBtn(
                                          icon: Icons.print,
                                          label: 'Print',
                                          onTap: () =>
                                              _handleMarginAction(r, 'print'),
                                        ),
                                        _whatsappBtn(
                                          onTap: () => _handleMarginAction(
                                              r, 'whatsapp_pdf'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _amountCol(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: _busy ? null : onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }

  Widget _whatsappBtn({required VoidCallback onTap}) {
    return FilledButton.icon(
      onPressed: _busy ? null : onTap,
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF16A34A),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.share, size: 15),
      label: const Text('WhatsApp PDF', style: TextStyle(fontSize: 12)),
    );
  }
}
