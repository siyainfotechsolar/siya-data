import 'package:flutter/material.dart';

/// Prevents duplicate rapid taps, double-pushes, and concurrent async actions
/// across the Android app.
class TapGuard {
  TapGuard._();

  static const Duration defaultCooldown = Duration(milliseconds: 500);
  static final Map<String, DateTime> _lastTapTimes = <String, DateTime>{};
  static final Set<String> _inFlightKeys = <String>{};

  /// Returns `true` if [key] has not been triggered within [cooldown].
  static bool canProceed(
    String key, {
    Duration cooldown = defaultCooldown,
  }) {
    final now = DateTime.now();
    final last = _lastTapTimes[key];
    if (last != null && now.difference(last) < cooldown) {
      return false;
    }
    _lastTapTimes[key] = now;
    return true;
  }

  /// Returns `true` if an async action under [key] is currently running.
  static bool isBusy(String key) => _inFlightKeys.contains(key);

  /// Runs [action] only if [key] is not already in flight and outside [cooldown].
  /// Returns `null` if the duplicate tap was suppressed.
  static Future<T?> runGuarded<T>(
    String key,
    Future<T> Function() action, {
    Duration cooldown = defaultCooldown,
  }) async {
    if (_inFlightKeys.contains(key)) return null;
    if (!canProceed(key, cooldown: cooldown)) return null;
    _inFlightKeys.add(key);
    try {
      return await action();
    } finally {
      _inFlightKeys.remove(key);
    }
  }

  /// Clears cooldown and in-flight state (for widget/unit tests).
  @visibleForTesting
  static void resetForTesting() {
    _lastTapTimes.clear();
    _inFlightKeys.clear();
  }
}

/// Safe route navigation helper that dismisses any active keyboard and
/// prevents duplicate stacked screens on rapid multi-taps.
class SafeNav {
  SafeNav._();

  static DateTime? _lastPushAt;

  static void dismissKeyboard([BuildContext? context]) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (context != null) {
      final scope = FocusScope.of(context);
      if (!scope.hasPrimaryFocus && scope.focusedChild != null) {
        scope.unfocus();
      }
    }
  }

  /// Pushes [route] once, suppressing accidental rapid double-taps without
  /// spawning background timers.
  static Future<T?> push<T>(
    BuildContext context,
    Route<T> route, {
    String cooldownKey = '_nav_push',
  }) async {
    final now = DateTime.now();
    if (_lastPushAt != null &&
        now.difference(_lastPushAt!) < const Duration(milliseconds: 450)) {
      return null;
    }
    if (!TapGuard.canProceed(
      cooldownKey,
      cooldown: const Duration(milliseconds: 450),
    )) {
      return null;
    }
    final nav = Navigator.maybeOf(context);
    if (nav == null) return null;

    dismissKeyboard(context);
    _lastPushAt = now;
    return nav.push<T>(route);
  }

  /// Replaces the current route with [route], guarding against rapid double-taps.
  static Future<T?> pushReplacement<T, TO>(
    BuildContext context,
    Route<T> route, {
    TO? result,
  }) async {
    final now = DateTime.now();
    if (_lastPushAt != null &&
        now.difference(_lastPushAt!) < const Duration(milliseconds: 450)) {
      return null;
    }
    final nav = Navigator.maybeOf(context);
    if (nav == null) return null;

    dismissKeyboard(context);
    _lastPushAt = now;
    return nav.pushReplacement<T, TO>(route, result: result);
  }

  @visibleForTesting
  static void resetForTesting() {
    _lastPushAt = null;
    TapGuard.resetForTesting();
  }
}

/// Automatically dismisses any open soft keyboard when navigating between routes
/// or opening dialogs/bottom sheets on Android.
class KeyboardDismissNavigatorObserver extends NavigatorObserver {
  void _unfocus() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _unfocus();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _unfocus();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _unfocus();
  }
}

/// Standardized error + retry state widget for Android list/detail screens.
class MobileErrorRetryView extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;
  final IconData icon;

  const MobileErrorRetryView({
    super.key,
    this.title = 'Unable to load data',
    required this.message,
    required this.onRetry,
    this.icon = Icons.error_outline_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
