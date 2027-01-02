import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:siya_shared/siya_shared.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/data_collector_dashboard_screen.dart';
import 'screens/sales_person_dashboard_screen.dart';
import 'screens/sub_vendor_dashboard_screen.dart';
import 'screens/create_task_screen.dart';
import 'screens/force_update_screen.dart';
import 'widgets/optional_update_dialog.dart';
import 'services/app_update_service.dart';
import 'utils/tap_guard.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'services/record_service.dart';
import 'services/sub_vendor_service.dart';
import 'services/supabase_service.dart';
import 'services/share_intent_service.dart';
import 'services/offline_task_sync_service.dart';
import 'services/app_database.dart';
import 'services/connectivity_service.dart';
import 'services/push_notification_service.dart';
import 'services/sync_engine.dart';
import 'utils/notification_router.dart';
import 'package:sqflite/sqflite.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Initialize SQLite local database
  try {
    await AppDatabase.database;
  } catch (e) {
    debugPrint('AppDatabase init error: $e');
  }

  // 2. Initialize network & connectivity monitor
  try {
    await ConnectivityService.initialize();
  } catch (e) {
    debugPrint('ConnectivityService init error: $e');
  }

  // 3. Initialize sync engine
  try {
    SyncEngine.initialize();
  } catch (e) {
    debugPrint('SyncEngine init error: $e');
  }

  // 4. Initialize Supabase
  try {
    await SupabaseService.initialize();
  } catch (e) {
    debugPrint('Supabase init error: $e');
  }

  // 5. Load offline task queue
  try {
    await OfflineTaskSyncService.loadQueue();
  } catch (e) {
    debugPrint('Offline queue init error: $e');
  }

  // 6. Initialize Android Native Share Intent Service
  try {
    await ShareIntentService.initialize();
  } catch (e) {
    debugPrint('ShareIntentService init error: $e');
  }

  // 6b. Initialize Firebase FCM + Local Notifications cleanly (non-blocking if unavailable)
  try {
    await PushNotificationService.initialize();
  } catch (e) {
    debugPrint('PushNotificationService init error: $e');
  }

  // 7. Clean up stale WhatsApp shared docs from disk (files older than 30 days)
  // NOTE: onDirectNavigate callback is registered later in _SiyaMobileAppState.initState()
  // AFTER the widget tree is built and navigatorKey.currentState is ready.
  _cleanupStaleSharedDocs();

  runApp(const SiyaMobileApp());
}

/// Delete WhatsApp-shared files from local storage that are older than 30 days.
/// Prevents unbounded disk growth from accumulated shared PDFs/images.
void _cleanupStaleSharedDocs() {
  try {
    // Run fully asynchronous — do not await to avoid blocking app startup.
    Future.microtask(() async {
      try {
        // Resolve the app's filesDir equivalent on Flutter (path_provider not
        // available here; use the known subdirectory path derived from the
        // SQLite DB path which shares the same documents root).
        final dbPath = await getDatabasesPath();
        // filesDir is typically the parent of the databases directory.
        final filesDir = Directory(dbPath).parent;
        final sharedDocsDir = Directory('${filesDir.path}/whatsapp_shared_docs');

        if (!sharedDocsDir.existsSync()) return;

        final cutoff = DateTime.now().subtract(const Duration(days: 30));
        int deletedCount = 0;
        await for (final entity in sharedDocsDir.list()) {
          if (entity is File) {
            try {
              final stat = await entity.stat();
              if (stat.modified.isBefore(cutoff)) {
                await entity.delete();
                deletedCount++;
              }
            } catch (_) {}
          }
        }
        if (deletedCount > 0) {
          debugPrint('[Cleanup] Deleted $deletedCount stale WhatsApp shared docs (>30 days old).');
        }
      } catch (e) {
        debugPrint('[Cleanup] WhatsApp shared docs cleanup error: $e');
      }
    });
  } catch (e) {
    debugPrint('[Cleanup] Could not schedule cleanup: $e');
  }
}


class SiyaMobileApp extends StatefulWidget {
  const SiyaMobileApp({super.key});

  @override
  State<SiyaMobileApp> createState() => _SiyaMobileAppState();
}

class _SiyaMobileAppState extends State<SiyaMobileApp>
    with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppUpdateService.instance.addListener(_onUpdateStateChanged);

    try {
      _authSub = SupabaseService.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.initialSession) {
          AppUpdateService.instance.checkForUpdates(force: true);
          PushNotificationService.syncDeviceToken();
        }
      });
    } catch (_) {
      // Uninitialized Supabase in widget tests
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService.instance.checkForUpdates(force: true);
      PushNotificationService.setOnNotificationTap((payload) {
        final nav = navigatorKey.currentState;
        if (nav != null) {
          MobileNotificationRouter.openFromPayload(nav, payload);
        }
      });
    });

    // Register onDirectNavigate HERE — after the widget tree is built and
    // navigatorKey.currentState is guaranteed to be non-null.
    // Enforce authentication before navigating to CreateTaskScreen.
    ShareIntentService.onDirectNavigate = (sharedDoc) {
      if (!SupabaseService.isAuthenticated) {
        return;
      }
      final nav = navigatorKey.currentState;
      if (nav != null) {
        nav.push(
          MaterialPageRoute(
            builder: (_) => CreateTaskScreen(document: sharedDoc),
          ),
        );
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!SupabaseService.isAuthenticated) return;
          navigatorKey.currentState?.push(
            MaterialPageRoute(
              builder: (_) => CreateTaskScreen(document: sharedDoc),
            ),
          );
        });
      }
    };

    // Check if a document was received during cold launch and deliver it
    // only after verifying the user is authenticated.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!SupabaseService.isAuthenticated) return;
      final pendingDoc = ShareIntentService.consumePendingDocument();
      if (pendingDoc != null && navigatorKey.currentState != null) {
        navigatorKey.currentState!.push(
          MaterialPageRoute(
            builder: (_) => CreateTaskScreen(document: pendingDoc),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [KeyboardDismissNavigatorObserver()],
      title: 'SIYA ONE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF059669), // Emerald Solar Green
          brightness: Brightness.light,
        ),
        textTheme: GoogleFonts.interTextTheme(),
        cardTheme: const CardThemeData(elevation: 0),
        appBarTheme: const AppBarTheme(centerTitle: false),
        navigationBarTheme: const NavigationBarThemeData(labelBehavior: NavigationDestinationLabelBehavior.alwaysShow),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF059669), width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.red),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.red, width: 2),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF059669),
          brightness: Brightness.dark,
        ),
        textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme),
        cardTheme: const CardThemeData(elevation: 0),
        appBarTheme: const AppBarTheme(centerTitle: false),
        navigationBarTheme: const NavigationBarThemeData(labelBehavior: NavigationDestinationLabelBehavior.alwaysShow),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF404040)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF059669), width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.redAccent),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.redAccent, width: 2),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      themeMode: ThemeMode.system,
      builder: (context, child) {
        return AnimatedBuilder(
          animation: AppUpdateService.instance,
          builder: (context, _) {
            final updateState = AppUpdateService.instance.state;
            return Stack(
              children: [
                ?child,
                if (updateState.checkFailedDueToNetwork &&
                    !updateState.isMandatoryActive)
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 8,
                    left: 16,
                    right: 16,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(12),
                      color: const Color(0xFF0F294A),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            const Icon(Icons.wifi_off_rounded,
                                color: Color(0xFFF59E0B), size: 18),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Could not check app updates (offline).',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 12),
                              ),
                            ),
                            TextButton(
                              onPressed: () => AppUpdateService.instance
                                  .checkForUpdates(force: true),
                              child: const Text('RETRY',
                                  style: TextStyle(
                                      color: Color(0xFFF59E0B),
                                      fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (updateState.isMandatoryActive)
                  Positioned.fill(
                    child: ForceUpdateScreen(
                      controller: AppUpdateService.instance,
                    ),
                  ),
              ],
            );
          },
        );
      },
      home: SupabaseService.isAuthenticated
          ? const _AuthenticatedRoleRouter()
          : const MobileLoginScreen(),
    );
  }

  @override
  Future<bool> didPopRoute() async {
    // Prevent Android hardware Back button from bypassing Mandatory Force Update
    // even when ForceUpdateScreen is mounted as an overlay in MaterialApp.builder.
    if (AppUpdateService.instance.state.isMandatoryActive) {
      return true;
    }
    return super.didPopRoute();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppUpdateService.instance.onAppResumed();
    }
  }

  void _onUpdateStateChanged() {
    if (!mounted) return;
    final s = AppUpdateService.instance.state;
    if (s.shouldShowOptionalDialog && !s.isMandatoryActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navCtx = navigatorKey.currentContext;
        if (navCtx != null && mounted) {
          OptionalUpdateDialog.showIfNeeded(navCtx, AppUpdateService.instance);
        }
      });
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    AppUpdateService.instance.removeListener(_onUpdateStateChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class _AuthenticatedRoleRouter extends StatefulWidget {
  const _AuthenticatedRoleRouter();

  @override
  State<_AuthenticatedRoleRouter> createState() => _AuthenticatedRoleRouterState();
}

class _AuthenticatedRoleRouterState extends State<_AuthenticatedRoleRouter> {
  String? _resolvedRole;
  Map<String, dynamic>? _resolvedProfile;
  bool _accessBlocked = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    try {
      final profile = await MobileRecordService.getCurrentStaffProfile();
      if (profile != null) {
        final st = (profile['status'] as String? ?? 'Active').toLowerCase();
        final isActive = profile['is_active'] as bool? ?? true;
        if (!isActive || st == 'inactive' || st == 'suspended' || st == 'blocked') {
          await SupabaseService.signOut();
          if (mounted) setState(() { _accessBlocked = true; _resolvedRole = 'login'; });
          return;
        }
      }
      var role = (profile?['role'] ?? SupabaseService.currentUser?.userMetadata?['role'])
          ?.toString()
          .toLowerCase();
      if (role == null || role.isEmpty || role == 'sub_vendor' || role == 'vendor') {
        final sv = await SubVendorService.fetchCurrentVendorProfile();
        if (sv != null) {
          if (sv.isBlocked) {
            await SupabaseService.signOut();
            if (mounted) setState(() { _accessBlocked = true; _resolvedRole = 'login'; });
            return;
          }
          role = 'sub_vendor';
        }
      }
      if (mounted) {
        setState(() {
          _resolvedProfile = profile;
          _resolvedRole = role ?? (profile == null ? 'login' : 'staff');
        });
      }
    } catch (_) {
      final metaRole = SupabaseService.currentUser?.userMetadata?['role']?.toString().toLowerCase();
      if (mounted) {
        if (metaRole == 'sub_vendor' ||
            metaRole == 'vendor' ||
            metaRole == 'sales' ||
            metaRole == 'sales_person' ||
            UserRole.isInverterCollector(metaRole ?? '')) {
          setState(() => _resolvedRole = metaRole);
        } else {
          // Fail closed to login when profile check cannot confirm active non-restricted user
          setState(() => _resolvedRole = 'login');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_resolvedRole == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_accessBlocked || _resolvedRole == 'login') {
      return const MobileLoginScreen();
    }
    if (_resolvedRole == 'sub_vendor' || _resolvedRole == 'vendor') {
      return const SubVendorMobileDashboardScreen();
    }
    if (_resolvedRole == 'sales' || _resolvedRole == 'sales_person') {
      return const SalesPersonDashboardScreen();
    }
    if (UserRole.isInverterCollector(_resolvedRole!)) {
      return DataCollectorDashboardScreen(
        userRole: _resolvedRole!,
        userProfile: _resolvedProfile,
      );
    }
    return const MobileHomeScreen();
  }
}
