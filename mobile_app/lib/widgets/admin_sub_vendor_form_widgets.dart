import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';

const Color kAdminNavy = Color(0xFF0D2B6F);
const Color kAdminGreen = Color(0xFF047857);
const Color kAdminAmber = Color(0xFFD97706);

/// Opens a bottom modal sheet with instant text search over typed domain records.
Future<T?> showSearchablePickerSheet<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) labelOf,
  String Function(T)? subtitleOf,
  String? selectedKey,
  String? Function(T)? keyOf,
  String searchHint = 'Search by name, code, CA no...',
}) async {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      String query = '';
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = query.trim().toLowerCase();
          final filtered = q.isEmpty
              ? items
              : items.where((item) {
                  final label = labelOf(item).toLowerCase();
                  final sub = (subtitleOf?.call(item) ?? '').toLowerCase();
                  return label.contains(q) || sub.contains(q);
                }).toList();

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            builder: (_, scrollCtrl) => Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: kAdminNavy,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: searchHint,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () => setModalState(() => query = ''),
                            ),
                    ),
                    onChanged: (val) => setModalState(() => query = val),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            'No matching records found.',
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final item = filtered[idx];
                            final isSelected = selectedKey != null &&
                                keyOf != null &&
                                keyOf(item) == selectedKey;
                            final sub = subtitleOf?.call(item);
                            return ListTile(
                              selected: isSelected,
                              selectedTileColor: const Color(0xFFEFF6FF),
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: isSelected
                                    ? kAdminNavy
                                    : const Color(0xFFE2E8F0),
                                child: Icon(
                                  isSelected ? Icons.check : Icons.arrow_right,
                                  size: 16,
                                  color: isSelected ? Colors.white : kAdminNavy,
                                ),
                              ),
                              title: Text(
                                labelOf(item),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: sub == null || sub.isEmpty
                                  ? null
                                  : Text(
                                      sub,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                              onTap: () => Navigator.of(ctx).pop(item),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// Interactive selector field that displays selected value cleanly and opens searchable modal.
class SearchableSelectorField extends StatelessWidget {
  final String label;
  final String? valueText;
  final String? subtitleText;
  final String placeholder;
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final bool enabled;

  const SearchableSelectorField({
    super.key,
    required this.label,
    required this.valueText,
    this.subtitleText,
    this.placeholder = 'Tap to select',
    this.icon = Icons.search_rounded,
    this.onTap,
    this.onClear,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = valueText != null && valueText!.trim().isNotEmpty;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          filled: !enabled,
          fillColor: enabled ? null : Colors.grey.shade100,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          prefixIcon: Icon(icon, size: 19, color: kAdminNavy),
          suffixIcon: hasValue && onClear != null && enabled
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: onClear,
                )
              : const Icon(Icons.arrow_drop_down),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              hasValue ? valueText! : placeholder,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: hasValue ? FontWeight.w600 : FontWeight.normal,
                color: hasValue ? Colors.black87 : Colors.grey.shade600,
              ),
            ),
            if (subtitleText != null && subtitleText!.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitleText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Reusable Date Picker field for forms.
class AdminDateField extends StatelessWidget {
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onPicked;
  final bool enabled;

  const AdminDateField({
    super.key,
    required this.label,
    required this.date,
    required this.onPicked,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd MMM yyyy');
    return InkWell(
      onTap: !enabled
          ? null
          : () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2020),
                lastDate: DateTime(2035),
              );
              if (picked != null) onPicked(picked);
            },
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          prefixIcon: const Icon(Icons.calendar_today, size: 17, color: kAdminNavy),
        ),
        child: Text(
          fmt.format(date),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// Filter bar for all 6 entry history screens (search text + date range + clear).
class AdminHistoryFilterBar extends StatelessWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final DateTime? fromDate;
  final DateTime? toDate;
  final ValueChanged<DateTime?> onFromDateChanged;
  final ValueChanged<DateTime?> onToDateChanged;
  final VoidCallback onClearFilters;

  const AdminHistoryFilterBar({
    super.key,
    required this.searchController,
    required this.onSearchChanged,
    required this.fromDate,
    required this.toDate,
    required this.onFromDateChanged,
    required this.onToDateChanged,
    required this.onClearFilters,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd MMM yy');
    return Container(
      color: const Color(0xFFF8FAFC),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        children: [
          TextField(
            controller: searchController,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: 'Search history by name, ref/UTR, ID, remarks...',
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              suffixIcon: searchController.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 17),
                      onPressed: () {
                        searchController.clear();
                        onSearchChanged('');
                      },
                    ),
            ),
            onChanged: onSearchChanged,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.date_range, size: 15),
                  label: Text(
                    fromDate != null ? 'From: ${fmt.format(fromDate!)}' : 'From Date',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: fromDate ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (d != null) onFromDateChanged(d);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 15),
                  label: Text(
                    toDate != null ? 'To: ${fmt.format(toDate!)}' : 'To Date',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: toDate ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (d != null) onToDateChanged(d);
                  },
                ),
              ),
              if (fromDate != null || toDate != null || searchController.text.isNotEmpty) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Clear Filters',
                  icon: const Icon(Icons.filter_alt_off, color: Colors.red),
                  onPressed: onClearFilters,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Confirmation dialog requiring a reason before soft-cancelling or confirming consequential actions.
Future<String?> showReasonConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String reasonLabel = 'Reason (Required for Audit Trail) *',
  Color confirmColor = Colors.red,
  bool requireReason = true,
}) async {
  final ctrl = TextEditingController();
  final formKey = GlobalKey<FormState>();
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      content: Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message, style: const TextStyle(fontSize: 13.5)),
            if (requireReason) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: ctrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: reasonLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Please enter a reason' : null,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(null),
          child: const Text('Back'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: confirmColor,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            if (requireReason && !formKey.currentState!.validate()) return;
            Navigator.of(ctx).pop(requireReason ? ctrl.text.trim() : 'CONFIRMED');
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return res;
}

/// Simple key-value summary row.
Widget adminSummaryRow(
  String label,
  String value, {
  bool bold = false,
  Color? color,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            color: color ?? Colors.black87,
          ),
        ),
      ],
    ),
  );
}

/// Shows permanent Edit / Cancel Audit History bottom sheet for a vendor or specific entity.
Future<void> showAdminEntityAuditSheet(
  BuildContext context, {
  required String title,
  required List<SubVendorTransactionAudit> audits,
}) async {
  final fmt = DateFormat('dd MMM yyyy, hh:mm a');
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      maxChildSize: 0.9,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.history_edu_rounded, color: kAdminNavy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: kAdminNavy),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: audits.isEmpty
                ? const Center(child: Text('No audit history recorded yet.'))
                : ListView.builder(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(12),
                    itemCount: audits.length,
                    itemBuilder: (_, idx) {
                      final a = audits[idx];
                      final badgeColor = a.action == 'CANCEL'
                          ? Colors.red
                          : (a.action == 'UPDATE' ? kAdminAmber : kAdminGreen);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      a.action,
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: badgeColor),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      a.referenceNumber ?? a.entityType,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  ),
                                  Text(
                                    fmt.format(a.createdAt.toLocal()),
                                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                              if (a.reason != null && a.reason!.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text('Reason: ${a.reason}', style: const TextStyle(fontSize: 12.5)),
                              ],
                              if (a.previousValues != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Old: ${a.previousValues}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                ),
                              ],
                              if (a.newValues.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  'New: ${a.newValues}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11, color: Colors.grey.shade800),
                                ),
                              ],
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
  );
}
