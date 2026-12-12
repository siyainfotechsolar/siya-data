import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:siya_shared/siya_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_service.dart';

/// Shared Realtime + lifecycle/fallback sync manager for Sub-Vendor data on Android.
///
/// Combines:
/// 1. Supabase Postgres Changes across all Sub-Vendor & linked tables (`INSERT`, `UPDATE`, `DELETE`)
/// 2. Auth token sync (`client.realtime.setAuth`) on session refresh
/// 3. Automatic reconnect on `channelError` / `timedOut` / `closed`
/// 4. Sequential in-flight lock + debouncing to prevent concurrent race reloads
/// 5. Foreground periodic safety sync (20s) so updates never stall on mobile networks
class SubVendorRealtimeSyncManager {
  final Future<void> Function() onSyncRequested;
  final void Function(bool isLive, RealtimeSubscribeStatus? status)? onStatusChanged;
  final Duration debounceDuration;
  final Duration fallbackPollInterval;

  RealtimeChannel? _channel;
  StreamSubscription<AuthState>? _authSub;
  Timer? _debounceTimer;
  Timer? _reconnectTimer;
  Timer? _pollTimer;

  String? _channelName;
  String? _vendorId;
  bool _disposed = false;
  bool _appActive = true;
  bool _isLive = false;
  RealtimeSubscribeStatus? _status;

  bool _isSyncing = false;
  bool _pendingSync = false;

  SubVendorRealtimeSyncManager({
    required this.onSyncRequested,
    this.onStatusChanged,
    this.debounceDuration = const Duration(milliseconds: 500),
    this.fallbackPollInterval = const Duration(seconds: 20),
  });

  bool get isLive => _isLive;
  RealtimeSubscribeStatus? get status => _status;

  /// Starts Realtime subscription & foreground periodic sync for [vendorId]
  /// (or `null` for Admin monitoring all Sub-Vendors).
  void start({required String channelPrefix, String? vendorId}) {
    if (_disposed) return;
    final targetName = vendorId == null || vendorId.isEmpty
        ? channelPrefix
        : '${channelPrefix}_$vendorId';
    if (_channel != null && _channelName == targetName && _vendorId == vendorId) {
      return;
    }

    _channelName = targetName;
    _vendorId = vendorId;

    _subscribeAuthListener();
    _createAndSubscribeChannel();
    _startFallbackPollTimer();
  }

  /// Notifies manager when Android app moves foreground/background.
  void setAppActive(bool active) {
    if (_disposed || _appActive == active) return;
    _appActive = active;
    if (active) {
      _syncRealtimeAuth();
      if (_channel == null || !_isLive) {
        _createAndSubscribeChannel();
      }
      _startFallbackPollTimer();
      triggerSync(immediate: true);
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  /// Requests a reload safely through the in-flight queue.
  void triggerSync({bool immediate = false}) {
    if (_disposed) return;
    _debounceTimer?.cancel();
    if (immediate) {
      _runSequentialSync();
      return;
    }
    _debounceTimer = Timer(debounceDuration, () {
      if (!_disposed) _runSequentialSync();
    });
  }

  Future<void> _runSequentialSync() async {
    if (_disposed) return;
    if (_isSyncing) {
      _pendingSync = true;
      return;
    }
    _isSyncing = true;
    try {
      await onSyncRequested();
    } catch (e) {
      debugPrint('SubVendorRealtimeSyncManager reload error: $e');
    } finally {
      _isSyncing = false;
      if (_pendingSync && !_disposed) {
        _pendingSync = false;
        scheduleMicrotask(_runSequentialSync);
      }
    }
  }

  void _subscribeAuthListener() {
    if (_authSub != null) return;
    try {
      _authSub = SupabaseService.client.auth.onAuthStateChange.listen((data) {
        if (_disposed) return;
        final token = data.session?.accessToken;
        if (token != null && token.isNotEmpty) {
          _syncRealtimeAuth(token: token);
          if (data.event == AuthChangeEvent.tokenRefreshed ||
              data.event == AuthChangeEvent.signedIn) {
            if (!_isLive) _createAndSubscribeChannel();
          }
        }
      });
    } catch (_) {}
  }

  void _syncRealtimeAuth({String? token}) {
    try {
      final client = SupabaseService.client;
      final accessToken = token ?? client.auth.currentSession?.accessToken;
      if (accessToken != null && accessToken.isNotEmpty) {
        client.realtime.setAuth(accessToken);
      }
    } catch (_) {}
  }

  void _createAndSubscribeChannel() {
    if (_disposed || _channelName == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _teardownChannelOnly();

    try {
      final client = SupabaseService.client;
      _syncRealtimeAuth();
      final channel = client.channel(_channelName!);

      for (final tbl in SubVendorRealtimeConfig.allTables) {
        channel.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: tbl,
          callback: (payload) {
            if (_disposed) return;
            final shouldReload = SubVendorRealtimeConfig.shouldReloadForPayload(
              table: tbl,
              newRecord: payload.newRecord,
              oldRecord: payload.oldRecord,
              vendorId: _vendorId,
            );
            if (shouldReload) {
              triggerSync();
            }
          },
        );
      }

      channel.subscribe((status, [error]) {
        if (_disposed) return;
        _status = status;
        final nowLive = status == RealtimeSubscribeStatus.subscribed;
        if (_isLive != nowLive || status != RealtimeSubscribeStatus.subscribed) {
          _isLive = nowLive;
          onStatusChanged?.call(nowLive, status);
        }
        if (nowLive) {
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
        } else if ((status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut ||
                status == RealtimeSubscribeStatus.closed) &&
            _appActive &&
            _reconnectTimer == null) {
          _reconnectTimer = Timer(const Duration(seconds: 5), () {
            _reconnectTimer = null;
            if (!_disposed && _appActive) {
              _createAndSubscribeChannel();
              triggerSync(immediate: true);
            }
          });
        }
      });

      _channel = channel;
    } catch (e) {
      debugPrint('SubVendorRealtimeSyncManager subscribe error: $e');
    }
  }

  void _startFallbackPollTimer() {
    _pollTimer?.cancel();
    if (_disposed || !_appActive) return;
    _pollTimer = Timer.periodic(fallbackPollInterval, (_) {
      if (!_disposed && _appActive) {
        triggerSync(immediate: true);
      }
    });
  }

  void _teardownChannelOnly() {
    final existing = _channel;
    _channel = null;
    _isLive = false;
    if (existing != null) {
      try {
        existing.unsubscribe();
      } catch (_) {}
      try {
        SupabaseService.client.removeChannel(existing);
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _debounceTimer?.cancel();
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    await _authSub?.cancel();
    _authSub = null;
    _teardownChannelOnly();
  }
}
