import 'package:flutter/material.dart';
import '../services/admin_sub_vendor_service.dart';
import '../widgets/admin_sub_vendor_form_widgets.dart';
import 'admin_advance_deposit_entry_screen.dart';
import 'admin_customer_payment_entry_screen.dart';
import 'admin_material_outward_screen.dart';
import 'admin_material_receipt_return_screen.dart';
import 'admin_site_assignment_entry_screen.dart';
import 'admin_vendor_payout_entry_screen.dart';

/// Admin Sub-Vendor 6 Entry Workflows Hub screen.
class AdminSubVendorHubScreen extends StatefulWidget {
  final String? roleOverrideForTest;
  const AdminSubVendorHubScreen({super.key, this.roleOverrideForTest});

  @override
  State<AdminSubVendorHubScreen> createState() => _AdminSubVendorHubScreenState();
}

class _AdminSubVendorHubScreenState extends State<AdminSubVendorHubScreen> {
  bool _checking = true;
  String? _authError;

  @override
  void initState() {
    super.initState();
    _verifyRole();
  }

  @override
  void didUpdateWidget(covariant AdminSubVendorHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roleOverrideForTest != widget.roleOverrideForTest) {
      setState(() {
        _checking = true;
        _authError = null;
      });
      _verifyRole();
    }
  }

  Future<void> _verifyRole() async {
    try {
      await AdminSubVendorService.requireAdminRole(
        explicitRole: widget.roleOverrideForTest,
      );
      if (!mounted) return;
      setState(() => _checking = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _authError = e.toString();
        _checking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skipGate = widget.roleOverrideForTest != null;
    final modules = [
      (
        title: '1. Material Outward Entry',
        subtitle: 'Multi-item dispatch, item codes, stock validation, CGST/SGST/IGST',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF0D2B6F),
        builder: (_) => AdminMaterialOutwardScreen(skipRoleGateForTest: skipGate),
      ),
      (
        title: '2. Material Received / Return',
        subtitle: 'Receipt acknowledgement vs physical return, condition & outstanding check',
        icon: Icons.assignment_return_outlined,
        color: const Color(0xFF047857),
        builder: (_) => AdminMaterialReceiptReturnScreen(skipRoleGateForTest: skipGate),
      ),
      (
        title: '3. Customer Payment Entry',
        subtitle: 'Customer cash/loan receipts linked to site & Customer Master',
        icon: Icons.payments_outlined,
        color: const Color(0xFF0284C7),
        builder: (_) => AdminCustomerPaymentEntryScreen(skipRoleGateForTest: skipGate),
      ),
      (
        title: '4. Sub-Vendor Payment Entry',
        subtitle: 'Site work / settlement payouts separate from customer & advance',
        icon: Icons.account_balance_wallet_outlined,
        color: const Color(0xFF7C3AED),
        builder: (_) => AdminVendorPayoutEntryScreen(skipRoleGateForTest: skipGate),
      ),
      (
        title: '5. Site Assignment Entry',
        subtitle: 'Assign or reassign customer sites to Sub-Vendors with history',
        icon: Icons.home_work_outlined,
        color: const Color(0xFFD97706),
        builder: (_) => AdminSiteAssignmentEntryScreen(skipRoleGateForTest: skipGate),
      ),
      (
        title: '6. Advance / Deposit Entry',
        subtitle: 'Advance Given & Refunds in isolated Advance Ledger',
        icon: Icons.savings_outlined,
        color: const Color(0xFF0F766E),
        builder: (_) => AdminAdvanceDepositEntryScreen(skipRoleGateForTest: skipGate),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: kAdminNavy,
        foregroundColor: Colors.white,
        title: const Text('Admin — Sub-Vendor Entry Hub', style: TextStyle(fontSize: 16.5)),
      ),
      body: _checking
          ? const Center(child: CircularProgressIndicator())
          : _authError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Card(
                      color: Colors.red.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _authError!,
                          style: TextStyle(color: Colors.red.shade800, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: modules.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, idx) {
                    final m = modules[idx];
                    return Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: m.color.withValues(alpha: 0.25)),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        leading: CircleAvatar(
                          backgroundColor: m.color.withValues(alpha: 0.12),
                          child: Icon(m.icon, color: m.color),
                        ),
                        title: Text(m.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                        subtitle: Text(m.subtitle, style: const TextStyle(fontSize: 12)),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(ctx).push(MaterialPageRoute(builder: m.builder)),
                      ),
                    );
                  },
                ),
    );
  }
}
