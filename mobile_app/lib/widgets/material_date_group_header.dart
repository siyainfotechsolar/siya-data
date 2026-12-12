import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:siya_shared/siya_shared.dart';

/// Shared summary + chronological sort toggle bar for Android Material Outward lists.
class MaterialDateTimelineBar extends StatelessWidget {
  final String summaryText;
  final String? secondaryText;
  final bool descending;
  final VoidCallback onToggleOrder;
  final Color accentColor;
  final String newestLabel;
  final String oldestLabel;

  const MaterialDateTimelineBar({
    super.key,
    required this.summaryText,
    this.secondaryText,
    required this.descending,
    required this.onToggleOrder,
    this.accentColor = const Color(0xFF0D2B6F),
    this.newestLabel = 'Newest First',
    this.oldestLabel = 'Oldest First',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summaryText,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: accentColor),
                ),
                if (secondaryText != null && secondaryText!.isNotEmpty)
                  Text(
                    secondaryText!,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                  ),
              ],
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
            icon: Icon(
              descending ? Icons.arrow_downward : Icons.arrow_upward,
              size: 14,
              color: accentColor,
            ),
            label: Text(
              descending ? newestLabel : oldestLabel,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: accentColor),
            ),
            onPressed: onToggleOrder,
          ),
        ],
      ),
    );
  }
}

/// Shared Date Section Header displaying calendar day, entry breakdown, and active day total.
class MaterialDateGroupHeader extends StatelessWidget {
  final MaterialDateGroup group;
  final NumberFormat currency;
  final Color accentColor;

  const MaterialDateGroupHeader({
    super.key,
    required this.group,
    required this.currency,
    this.accentColor = const Color(0xFF0D2B6F),
  });

  @override
  Widget build(BuildContext context) {
    final now = SubVendorFinancialEngine.normalizeDate(DateTime.now());
    final yesterday = now.subtract(const Duration(days: 1));
    String? relTag;
    if (group.date == now) {
      relTag = 'Today';
    } else if (group.date == yesterday) {
      relTag = 'Yesterday';
    }

    final parts = <String>[];
    if (group.outwardCount > 0) parts.add('${group.outwardCount} Outward');
    if (group.siteIssueCount > 0) parts.add('${group.siteIssueCount} Site Issue');
    if (group.cancelledCount > 0) parts.add('${group.cancelledCount} Cancelled');

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: accentColor, width: 3.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.calendar_today, size: 14, color: accentColor),
          const SizedBox(width: 6),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  DateFormat('dd MMM yyyy • EEE').format(group.date),
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: accentColor),
                ),
                if (relTag != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      relTag,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
                Text(
                  '(${parts.join(' • ')})',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF475569), fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          Text(
            currency.format(group.activeTotalAmount),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: accentColor),
          ),
        ],
      ),
    );
  }
}
