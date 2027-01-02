import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siya_shared/siya_shared.dart';
import 'app_update_service.dart';
import 'supabase_service.dart';

/// Background / terminated message entrypoint required by `firebase_messaging`.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  debugPrint('FCM Background message received: ${message.messageId}');
}

/// Manages Firebase Cloud Messaging (FCM) + Android Local Notifications:
/// - Permissions & device token registration/refresh (`public.register_push_token`)
/// - Foreground heads-up notifications with duplicate suppression (`notification_id`)
/// - Background & App-Closed notification tap routing
/// - Safe graceful no-op in headless unit/widget test environments
class PushNotificationService {
  PushNotificationService._();

  static const String _channelId = 'siya_one_alerts';
  static const String _channelName = 'SIYA ONE Alerts';
  static const String _channelDesc = 'Important updates for Customers, Payments, Materials & Tasks';

  static final FlutterLocalNotificationsPlugin _localNotifs =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;
  static StreamSubscription<String>? _tokenRefreshSub;
  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<RemoteMessage>? _onOpenedAppSub;
  static final Set<String> _recentDisplayedKeys = <String>{};

  static Map<String, dynamic>? _pendingTapPayload;
  static void Function(Map<String, dynamic> data)? _onTapCallback;

  /// Registers a UI navigation callback for notification taps (foreground, background, or cold launch).
  static void setOnNotificationTap(void Function(Map<String, dynamic> data) callback) {
    _onTapCallback = callback;
    if (_pendingTapPayload != null) {
      final pending = _pendingTapPayload!;
      _pendingTapPayload = null;
      callback(pending);
    }
  }

  /// Stores or dispatches a tap payload safely until the app UI mounts.
  static void dispatchTapPayload(Map<String, dynamic> data) {
    if (_onTapCallback != null) {
      _onTapCallback!(data);
    } else {
      _pendingTapPayload = data;
    }
  }

  /// Initializes Firebase, notification channels, permissions, and message listeners.
  static Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('PushNotificationService Firebase init notice: $e');
      return;
    }

    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      const androidInit = AndroidInitializationSettings('@drawable/ic_stat_siya_one');
      await _localNotifs.initialize(
        const InitializationSettings(android: androidInit),
        onDidReceiveNotificationResponse: (NotificationResponse details) {
          if (details.payload != null && details.payload!.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(details.payload!);
              if (decoded is Map) {
                dispatchTapPayload(Map<String, dynamic>.from(decoded));
              }
            } catch (_) {}
          }
        },
      );

      final androidPlugin = _localNotifs
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDesc,
          importance: Importance.high,
        ),
      );
      await androidPlugin?.requestNotificationsPermission();

      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      _onMessageSub = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      _onOpenedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        if (msg.data.isNotEmpty) {
          dispatchTapPayload(Map<String, dynamic>.from(msg.data));
        }
      });

      final initialMsg = await messaging.getInitialMessage();
      if (initialMsg != null && initialMsg.data.isNotEmpty) {
        _pendingTapPayload = Map<String, dynamic>.from(initialMsg.data);
      }

      _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) {
        syncDeviceToken(explicitToken: newToken);
      });

      _initialized = true;
      await syncDeviceToken();
    } catch (e) {
      debugPrint('PushNotificationService setup notice: $e');
    }
  }

  static Future<bool> _shouldShowForegroundCategory(Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawType = '${data['type'] ?? ''} ${data['module'] ?? ''} ${data['category'] ?? ''}'
          .toLowerCase();
      if (rawType.contains('force_update') || data['is_mandatory'] == true) {
        return true;
      }
      if (rawType.contains('update') || rawType.contains('release') || rawType.contains('apk')) {
        return prefs.getBool('pref_notify_updates') ?? true;
      }
      if (rawType.contains('payment') ||
          rawType.contains('margin') ||
          rawType.contains('followup') ||
          rawType.contains('follow_up')) {
        return prefs.getBool('pref_notify_payment') ?? true;
      }
      if (rawType.contains('stage') ||
          rawType.contains('feasibility') ||
          rawType.contains('installation') ||
          rawType.contains('rts') ||
          rawType.contains('subsidy') ||
          rawType.contains('pm_surya_ghar') ||
          rawType.contains('task')) {
        return prefs.getBool('pref_notify_stage') ?? true;
      }
    } catch (_) {}
    return true;
  }

  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    if (!await _shouldShowForegroundCategory(message.data)) return;

    final notifId = message.data['notification_id']?.toString() ??
        message.messageId ??
        '${message.notification?.title ?? ''}_${message.sentTime?.millisecondsSinceEpoch ?? 0}';

    // Prevent duplicate foreground alerts for the same notification_id
    if (!_recentDisplayedKeys.add(notifId)) return;
    if (_recentDisplayedKeys.length > 200) {
      _recentDisplayedKeys.remove(_recentDisplayedKeys.first);
    }

    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'SIYA ONE';
    final rawBody = message.notification?.body ??
        message.data['push_preview']?.toString() ??
        'New update available in SIYA ONE.';
    final safeBody = NotificationPrivacyHelper.sanitizeTextForLockScreen(rawBody);

    try {
      await _localNotifs.show(
        notifId.hashCode,
        title,
        safeBody,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDesc,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@drawable/ic_stat_siya_one',
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (e) {
      debugPrint('Local notification show error: $e');
    }
  }

  static Future<String> _resolveLiveAppVersion() async {
    final cached = AppUpdateService.instance.state.installedInfo?.versionName.trim() ?? '';
    if (cached.isNotEmpty) return cached;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final info = await const MethodChannelAppUpdateBridge().getInstalledAppInfo();
        if (info.versionName.trim().isNotEmpty) return info.versionName.trim();
      }
    } catch (_) {}
    return '1.0.78';
  }

  /// Registers or refreshes the signed-in user's FCM token in Supabase `user_push_tokens`.
  static Future<void> syncDeviceToken({
    String? explicitToken,
    String? appVersion,
  }) async {
    if (kIsWeb) return;
    try {
      if (!SupabaseService.isAuthenticated) return;
      final token = explicitToken ?? await FirebaseMessaging.instance.getToken();
      if (token == null || token.trim().length < 16) return;
      final resolvedVersion = (appVersion != null && appVersion.trim().isNotEmpty)
          ? appVersion.trim()
          : await _resolveLiveAppVersion();

      await SupabaseService.client.rpc(
        'register_push_token',
        params: {
          'p_device_token': token.trim(),
          'p_platform': 'android',
          'p_app_version': resolvedVersion,
        },
      );
    } catch (e) {
      debugPrint('PushNotificationService syncDeviceToken notice: $e');
    }
  }

  /// Deactivates current token cleanly on sign-out so a previous user stops receiving alerts.
  static Future<void> deactivateOnLogout() async {
    if (kIsWeb) return;
    try {
      String? token;
      try {
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {}
      if (SupabaseService.isAuthenticated) {
        await SupabaseService.client.rpc(
          'deactivate_push_token',
          params: {'p_device_token': token},
        );
      }
    } catch (_) {}
  }

  static Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    await _onMessageSub?.cancel();
    await _onOpenedAppSub?.cancel();
  }
}
