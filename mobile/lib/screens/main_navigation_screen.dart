import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/constants/app_colors.dart';
import '../core/services/socket_service.dart';
import '../core/services/storage_service.dart';
import '../core/utils/provider_lookup.dart';
import '../providers/cart_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/booking_provider.dart';
import '../providers/notification_provider.dart';
import 'home/home_screen.dart';
import 'catalog/categories_screen.dart';
import 'catalog/services_screen.dart';
import 'bookings/bookings_screen.dart';
import 'profile/profile_screen.dart';
import 'cart/cart_screen.dart';
import 'auth/login_screen.dart';
import 'partner/partner_onboarding_screen.dart';
import '../widgets/smooth_page_transitions.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;

  const MainNavigationScreen({
    super.key,
    this.initialIndex = 2,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  late final ValueNotifier<int> _currentIndexNotifier;
  late final VoidCallback _goHomeCallback;
  late final List<Widget> _tabPages;
  Timer? _pollTimer;
  String? _lastSeenNotificationId;
  bool _initializedNotificationTracker = false;
  NotificationProvider? _notifProvider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndexNotifier = ValueNotifier<int>(widget.initialIndex);
    _goHomeCallback = () => _onTabSelected(2);
    _tabPages = [
      CategoriesScreen(onBackToHome: _goHomeCallback),
      ServicesScreen(onBackToHome: _goHomeCallback),
      const HomeScreen(),
      _AuthAwareTab(
        returnUrl: '/customer/bookings',
        onBackToHome: _goHomeCallback,
        authenticatedChild: BookingsScreen(onBackToHome: _goHomeCallback),
      ),
      _AuthAwareTab(
        returnUrl: '/customer/profile',
        onBackToHome: _goHomeCallback,
        authenticatedChild: ProfileScreen(onBackToHome: _goHomeCallback),
      ),
    ];
    _pollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (!RealtimeSocketService.instance.isConnected) {
          _refreshCustomerUpdates();
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notifProvider = context.maybeRead<NotificationProvider>();
      _notifProvider?.addListener(_checkLatestNotificationSnack);
      _seedNotificationTracker();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _notifProvider?.removeListener(_checkLatestNotificationSnack);
    _currentIndexNotifier.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(RealtimeSocketService.instance.connect());
      _refreshCustomerUpdates();
    }
  }

  void _seedNotificationTracker() {
    final notifications = _notifProvider?.notifications ?? const [];
    if (notifications.isNotEmpty) {
      _lastSeenNotificationId = notifications.first.id;
    }
    _initializedNotificationTracker = true;
  }

  void _checkLatestNotificationSnack() {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated || auth.isPartner) return;
    final notifications = _notifProvider?.notifications ?? const [];
    if (notifications.isEmpty) {
      _initializedNotificationTracker = true;
      return;
    }
    final latest = notifications.first;
    if (!_initializedNotificationTracker) {
      _lastSeenNotificationId = latest.id;
      _initializedNotificationTracker = true;
      return;
    }
    if (latest.id != _lastSeenNotificationId && !latest.isRead) {
      _lastSeenNotificationId = latest.id;
      final msg = latest.message.isNotEmpty ? latest.message : latest.title;
      if (msg.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: const Color(0xFF4338CA),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _refreshCustomerUpdates() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated || auth.isPartner) return;
    final token = await StorageService.getToken();
    if (token == null || token.trim().isEmpty || !mounted) return;

    final bookingProvider = context.maybeRead<BookingProvider>();
    final notifProvider = context.maybeRead<NotificationProvider>();
    await Future.wait([
      if (bookingProvider != null) bookingProvider.fetchBookings(silent: true),
      if (notifProvider != null) notifProvider.fetchNotifications(silent: true),
    ]);
    _checkLatestNotificationSnack();
  }

  void _onTabSelected(int index) {
    if (_currentIndexNotifier.value != index) {
      _currentIndexNotifier.value = index;
    }
  }

  void _onTabSettled(int index) {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (index == 3 && auth.isAuthenticated && !auth.isPartner) {
      context.read<BookingProvider>().fetchBookings(silent: true);
    }
  }

  Widget _buildScreen(BuildContext context, int index) {
    if (index < 0 || index >= _tabPages.length) {
      return const SizedBox.shrink();
    }
    return _tabPages[index];
  }

  @override
  Widget build(BuildContext context) {
    final isPartner = context.select<AuthProvider, bool>((a) => a.isPartner);
    if (isPartner) {
      return const PartnerOnboardingScreen();
    }
    final cartCount = context.maybeRead<CartProvider>() != null
        ? context.select<CartProvider, int>((c) => c.itemCount)
        : 0;

    return Scaffold(
      body: SwipeableTabView(
        currentIndex: _currentIndexNotifier.value,
        indexListenable: _currentIndexNotifier,
        itemCount: _tabPages.length,
        onIndexChanged: _onTabSelected,
        onPageSettled: _onTabSettled,
        itemBuilder: _buildScreen,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.panel,
          border: const Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              offset: const Offset(0, -3),
              blurRadius: 12,
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: ValueListenableBuilder<int>(
              valueListenable: _currentIndexNotifier,
              builder: (context, activeIndex, _) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildNavItem(activeIndex, 0, 'Categories', Icons.grid_view_outlined, Icons.grid_view_rounded),
                    _buildNavItem(activeIndex, 1, 'Services', Icons.handyman_outlined, Icons.handyman_rounded),
                    _buildNavItem(activeIndex, 2, 'Home', Icons.home_outlined, Icons.home_rounded),
                    _buildNavItem(activeIndex, 3, 'My Bookings', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
                    _buildNavItem(activeIndex, 4, 'Profile', Icons.person_outline_rounded, Icons.person_rounded),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      floatingActionButton: cartCount > 0
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.shopping_bag_outlined),
              label: Text('$cartCount item${cartCount > 1 ? 's' : ''} • View Cart'),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CartScreen()),
                );
              },
            )
          : null,
    );
  }

  Widget _buildNavItem(
    int activeIndex,
    int index,
    String label,
    IconData icon,
    IconData activeIcon,
  ) {
    final isActive = activeIndex == index;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _onTabSelected(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: isActive ? 48 : 36,
              height: 28,
              decoration: BoxDecoration(
                color: isActive ? const Color(0xFFEEECFB) : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Center(
                child: Icon(
                  isActive ? activeIcon : icon,
                  size: 20,
                  color: isActive ? AppColors.brand : AppColors.muted,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? AppColors.brand : AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthAwareTab extends StatelessWidget {
  final String returnUrl;
  final VoidCallback onBackToHome;
  final Widget authenticatedChild;

  const _AuthAwareTab({
    required this.returnUrl,
    required this.onBackToHome,
    required this.authenticatedChild,
  });

  @override
  Widget build(BuildContext context) {
    final isAuthenticated = context.select<AuthProvider, bool>(
      (auth) => auth.isAuthenticated,
    );
    if (!isAuthenticated) {
      return LoginScreen(
        returnUrl: returnUrl,
        onBackToHome: onBackToHome,
        onLoginSuccess: onBackToHome,
      );
    }
    return authenticatedChild;
  }
}
