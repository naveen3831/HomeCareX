import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/constants/api_constants.dart';
import 'core/constants/app_colors.dart';
import 'core/services/api_service.dart';
import 'core/services/realtime_sync_coordinator.dart';
import 'core/services/socket_service.dart';
import 'core/services/storage_service.dart';
import 'providers/auth_provider.dart';
import 'providers/catalog_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/booking_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/address_provider.dart';
import 'providers/partner_provider.dart';
import 'providers/referral_provider.dart';
import 'providers/review_provider.dart';
import 'providers/support_provider.dart';
import 'providers/wallet_provider.dart';
import 'screens/auth/login_screen.dart';
import 'screens/splash/splash_screen.dart';
import 'core/services/push_notification_service.dart';
import 'widgets/smooth_page_transitions.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final savedBaseUrl = await StorageService.getCustomBaseUrl();
  if (savedBaseUrl != null && savedBaseUrl.isNotEmpty) {
    ApiConstants.setCustomBaseUrl(savedBaseUrl);
  }

  await PushNotificationService.instance.initialize(
    navigatorKey: HomeCareXApp.navigatorKey,
  );

  // 1. Catch all synchronous Flutter framework widget / render errors
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('[HomeCareX FlutterError] ${details.exception}');
  };

  // 2. Catch all asynchronous zone, microtask, timer, and channel errors
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('[HomeCareX AsyncError] $error');
    return true; // Marked as handled - permanently prevents app termination/crash
  };

  // 3. Graceful fallback widget instead of gray/red crash screen
  ErrorWidget.builder = (FlutterErrorDetails details) {
    debugPrint('[HomeCareX ErrorWidget] ${details.exceptionAsString()}');
    return Material(
      color: AppColors.canvas,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.refresh_rounded, size: 40, color: AppColors.brand),
              const SizedBox(height: 12),
              const Text(
                'HomeCareX',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.text),
              ),
              const SizedBox(height: 6),
              const Text(
                'Something went wrong while loading this view.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  final nav = HomeCareXApp.navigatorKey.currentState;
                  if (nav == null) return;
                  if (nav.canPop()) {
                    nav.pop();
                  } else {
                    nav.pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const SplashScreen()),
                      (route) => false,
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Reload'),
              ),
            ],
          ),
        ),
      ),
    );
  };

  runApp(const HomeCareXApp());
}

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }
}

class HomeCareXApp extends StatelessWidget {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static bool _handlingUnauthorized = false;
  static bool isShowingNoNetwork = false;

  const HomeCareXApp({super.key});

  static DateTime? _lastNetworkToastAt;

  static void _handleNetworkError() {
    final now = DateTime.now();
    if (_lastNetworkToastAt != null &&
        now.difference(_lastNetworkToastAt!) < const Duration(seconds: 6)) {
      return;
    }
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    if (messenger == null) return;
    _lastNetworkToastAt = now;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Connection issue. Please check your network and try again.'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
  }

  static Future<void> _handleUnauthorized() async {
    if (_handlingUnauthorized) return;
    _handlingUnauthorized = true;
    try {
      final ctx = navigatorKey.currentContext;
      if (ctx != null) {
        await ctx.read<AuthProvider>().logout(revokeOnServer: false);
      }
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    } finally {
      Future.delayed(const Duration(seconds: 2), () {
        _handlingUnauthorized = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ApiService.onUnauthorized = _handleUnauthorized;
    ApiService.onNetworkError = _handleNetworkError;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => CatalogProvider()..fetchCatalog(),
        ),
        ChangeNotifierProvider(
          create: (_) => CartProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => BookingProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => NotificationProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => AddressProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => WalletProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => SupportProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => ReviewProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => ReferralProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => PartnerProvider(),
        ),
      ],
      child: _RealtimeSyncHost(
        child: MaterialApp(
        navigatorKey: navigatorKey,
        title: 'HomeCareX',
        debugShowCheckedModeBanner: false,
        scrollBehavior: const AppScrollBehavior(),
        theme: ThemeData(
          useMaterial3: true,
          splashFactory: InkRipple.splashFactory,
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: SmoothPageTransitionsBuilder(),
              TargetPlatform.iOS: SmoothPageTransitionsBuilder(),
              TargetPlatform.macOS: SmoothPageTransitionsBuilder(),
              TargetPlatform.windows: SmoothPageTransitionsBuilder(),
              TargetPlatform.linux: SmoothPageTransitionsBuilder(),
            },
          ),
          scaffoldBackgroundColor: AppColors.canvas,
          primaryColor: AppColors.brand,
          colorScheme: ColorScheme.fromSeed(
            seedColor: AppColors.brand,
            primary: AppColors.brand,
            secondary: AppColors.accent,
            surface: AppColors.panel,
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: AppColors.panel,
            foregroundColor: AppColors.text,
            elevation: 0,
            centerTitle: false,
            titleTextStyle: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppColors.text,
            ),
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          cardTheme: const CardThemeData(
            color: AppColors.panel,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(16)),
              side: BorderSide(color: AppColors.line),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: AppColors.panel,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.brand, width: 2),
            ),
          ),
        ),
        home: const SplashScreen(),
        ),
      ),
    );
  }
}

class _RealtimeSyncHost extends StatefulWidget {
  final Widget child;

  const _RealtimeSyncHost({required this.child});

  @override
  State<_RealtimeSyncHost> createState() => _RealtimeSyncHostState();
}

class _RealtimeSyncHostState extends State<_RealtimeSyncHost> {
  late final RealtimeSyncCoordinator _coordinator;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _coordinator = RealtimeSyncCoordinator(
      auth: auth,
      bookings: context.read<BookingProvider>(),
      notifications: context.read<NotificationProvider>(),
      addresses: context.read<AddressProvider>(),
      wallet: context.read<WalletProvider>(),
      support: context.read<SupportProvider>(),
      reviews: context.read<ReviewProvider>(),
      referrals: context.read<ReferralProvider>(),
      partner: context.read<PartnerProvider>(),
    );
    ApiService.onSessionRefreshed = (accessToken, _, userJson) {
      if (userJson != null) {
        auth.syncUserFromJson(userJson);
      }
      unawaited(RealtimeSocketService.instance.updateAuthToken(accessToken));
    };
  }

  @override
  void dispose() {
    if (ApiService.onSessionRefreshed != null) {
      ApiService.onSessionRefreshed = null;
    }
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

