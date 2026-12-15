import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../screens/notification_center_screen.dart';
import '../services/app_notification_service.dart';

/// Live AppBar Notification Bell with real-time unread count badge.
class NotificationBellButton extends StatefulWidget {
  final String? vendorId;
  final String userRole;
  final Map<String, dynamic>? permissions;
  final Color? iconColor;
  final VoidCallback? onOpened;
  final int? preloadedUnreadCount;

  const NotificationBellButton({
    super.key,
    this.vendorId,
    this.userRole = 'staff',
    this.permissions,
    this.iconColor,
    this.onOpened,
    this.preloadedUnreadCount,
  });

  @override
  State<NotificationBellButton> createState() => _NotificationBellButtonState();
}

class _NotificationBellButtonState extends State<NotificationBellButton> {
  int _unreadCount = 0;
  RealtimeChannel? _channel;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    if (widget.preloadedUnreadCount != null) {
      _unreadCount = widget.preloadedUnreadCount!;
    } else {
      _refreshCount();
      _channel = AppNotificationService.subscribeMyNotifications(
        vendorId: widget.vendorId,
        onChanged: _refreshCount,
      );
      _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) => _refreshCount());
    }
  }

  @override
  void didUpdateWidget(covariant NotificationBellButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.preloadedUnreadCount != null &&
        widget.preloadedUnreadCount != oldWidget.preloadedUnreadCount) {
      setState(() => _unreadCount = widget.preloadedUnreadCount!);
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }

  Future<void> _refreshCount() async {
    try {
      final list = await AppNotificationService.fetchMyNotifications(vendorId: widget.vendorId);
      if (mounted) {
        setState(() => _unreadCount = list.where((n) => !n.isRead).length);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Notification Centre',
      icon: Badge(
        isLabelVisible: _unreadCount > 0,
        label: Text(_unreadCount > 99 ? '99+' : '$_unreadCount'),
        child: Icon(
          _unreadCount > 0 ? Icons.notifications_active_rounded : Icons.notifications_outlined,
          size: 22,
          color: widget.iconColor,
        ),
      ),
      onPressed: () async {
        if (widget.onOpened != null) {
          widget.onOpened!();
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MobileNotificationCenterScreen(
              userRole: widget.userRole,
              vendorId: widget.vendorId,
              permissions: widget.permissions,
            ),
          ),
        );
        if (widget.preloadedUnreadCount == null) {
          _refreshCount();
        }
      },
    );
  }
}
