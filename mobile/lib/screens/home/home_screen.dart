import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/models/booking_model.dart';
import '../../core/models/category_model.dart';
import '../../core/models/service_model.dart';
import '../../core/utils/bell_3d_icon.dart';
import '../../core/utils/service_image_resolver.dart';
import '../../providers/auth_provider.dart';
import '../../providers/catalog_provider.dart';
import '../../providers/booking_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/address_provider.dart';
import '../bookings/active_bookings_screen.dart';
import '../catalog/categories_screen.dart';
import '../catalog/service_details_screen.dart';
import '../catalog/services_screen.dart';
import '../bookings/bookings_screen.dart';
import '../bookings/booking_tracking_screen.dart';
import '../notifications/notifications_screen.dart';
import '../profile/saved_addresses_screen.dart';
import '../referrals/referrals_screen.dart';
import '../support/my_tickets_screen.dart';

class _CustomerHeroSlide {
  final String title;
  final String imagePath;
  final String? networkImageUrl;
  final String slug;

  const _CustomerHeroSlide({
    required this.title,
    required this.imagePath,
    this.networkImageUrl,
    required this.slug,
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _copiedCoupon = false;
  bool _isCityPickerOpen = false;
  String _selectedCity = 'Hyderabad';

  late final PageController _customerHeroPageController;
  late final TextEditingController _searchController;
  Timer? _customerHeroTimer;
  Timer? _typingTimer;
  Timer? _typingPauseTimer;
  int _customerHeroIndex = 0;
  String _animatedHint = 'Search AC repair|';
  int _phraseIndex = 0;
  int _charIndex = 0;
  bool _isTypingForward = true;

  static const List<_CustomerHeroSlide> _customerHeroSlides = [
    _CustomerHeroSlide(
      title: 'Appliance Repair & Service',
      imagePath: 'assets/images/quality-service.jpg',
      slug: 'appliance-repair-service',
    ),
    _CustomerHeroSlide(
      title: 'Home Cleaning',
      imagePath: 'assets/images/home-cleaning.jpg',
      slug: 'home-cleaning',
    ),
    _CustomerHeroSlide(
      title: 'Salon & Spa',
      imagePath: 'assets/images/Home-spa-women.webp',
      slug: 'salon-spa',
    ),
    _CustomerHeroSlide(
      title: 'Electrical & Plumbing',
      imagePath: 'assets/images/electrical.jpg',
      slug: 'electrical-plumbing',
    ),
    _CustomerHeroSlide(
      title: 'Painting & Waterproofing',
      imagePath: 'assets/images/painting-category.webp',
      slug: 'painting-waterproofing',
    ),
    _CustomerHeroSlide(
      title: 'Pest Control',
      imagePath: 'assets/images/pest-control-clean.webp',
      slug: 'pest-control',
    ),
  ];

  static const List<String> _typingPhrases = [
    'AC repair',
    'Deep home cleaning',
    'Painting',
    'Plumber near me',
    'Pest control',
    'Haircut at home',
  ];

  @override
  void initState() {
    super.initState();
    _customerHeroPageController = PageController();
    _searchController = TextEditingController();

    _customerHeroTimer = Timer.periodic(const Duration(milliseconds: 5000), (timer) {
      if (!mounted) return;
      if (_customerHeroPageController.hasClients) {
        final count = _resolvedHeroSlides(context.read<CatalogProvider>()).length;
        if (count < 2) return;
        final next = (_customerHeroIndex + 1) % count;
        _customerHeroPageController.animateToPage(
          next,
          duration: const Duration(milliseconds: 550),
          curve: Curves.easeInOutCubic,
        );
      }
    });

    _startTypingAnimation();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<BookingProvider>().fetchBookings();
        try {
          context.read<NotificationProvider>().fetchNotifications();
          context.read<AddressProvider>().fetchAddresses();
        } catch (_) {}
      }
    });
  }

  @override
  void dispose() {
    _customerHeroTimer?.cancel();
    _typingTimer?.cancel();
    _typingPauseTimer?.cancel();
    _customerHeroPageController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _startTypingAnimation() {
    _typingTimer?.cancel();
    _typingTimer = Timer.periodic(const Duration(milliseconds: 110), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_searchController.text.isNotEmpty) return;

      final currentPhrase = _typingPhrases[_phraseIndex];
      if (_isTypingForward) {
        if (_charIndex < currentPhrase.length) {
          _charIndex++;
          setState(() {
            _animatedHint = 'Search ${currentPhrase.substring(0, _charIndex)}|';
          });
        } else {
          _isTypingForward = false;
          _typingTimer?.cancel();
          _typingPauseTimer?.cancel();
          _typingPauseTimer = Timer(const Duration(milliseconds: 1600), () {
            if (mounted) _startTypingAnimation();
          });
        }
      } else {
        if (_charIndex > 0) {
          _charIndex--;
          setState(() {
            _animatedHint = 'Search ${currentPhrase.substring(0, _charIndex)}|';
          });
        } else {
          _isTypingForward = true;
          _phraseIndex = (_phraseIndex + 1) % _typingPhrases.length;
          _typingTimer?.cancel();
          _typingPauseTimer?.cancel();
          _typingPauseTimer = Timer(const Duration(milliseconds: 300), () {
            if (mounted) _startTypingAnimation();
          });
        }
      }
    });
  }

  List<_CustomerHeroSlide> _resolvedHeroSlides(CatalogProvider catalog) {
    if (!catalog.hasRemoteCategories || catalog.categories.isEmpty) {
      return _customerHeroSlides;
    }
    return catalog.categories.take(8).map((c) {
      final localImg = _categoryAssetFor(c.slug, c.name);
      final netImg = (c.imageUrl != null &&
              c.imageUrl!.startsWith('http') &&
              !c.imageUrl!.contains('/icons/'))
          ? c.imageUrl
          : null;
      return _CustomerHeroSlide(
        title: c.name,
        imagePath: localImg,
        networkImageUrl: netImg,
        slug: c.slug,
      );
    }).toList();
  }

  static String _categoryAssetFor(String slug, String name) {
    final s = slug.toLowerCase();
    final n = name.toLowerCase();
    if (s.contains('appliance') || n.contains('appliance')) {
      return 'assets/images/quality-service.jpg';
    }
    if (s.contains('salon') || s.contains('spa') || n.contains('salon') || n.contains('spa')) {
      return 'assets/images/Home-spa-women.webp';
    }
    if (s.contains('clean') || n.contains('clean')) {
      return 'assets/images/home-cleaning.jpg';
    }
    if (s.contains('electr') || s.contains('plumb') || n.contains('electr') || n.contains('plumb')) {
      return 'assets/images/electrical.jpg';
    }
    if (s.contains('paint') || n.contains('paint') || s.contains('waterproof')) {
      return 'assets/images/painting-category.webp';
    }
    if (s.contains('pest') || n.contains('pest')) {
      return 'assets/images/pest-control-clean.webp';
    }
    if (s.contains('carpent') || n.contains('carpent') || s.contains('furniture')) {
      return 'assets/images/furniture-assembly.jpg';
    }
    return ServiceImageResolver.resolve(slug, name);
  }

  String _greetingForNow() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _getUserFirstName(BuildContext context) {
    try {
      final auth = Provider.of<AuthProvider>(context, listen: false);
      final name = auth.user?.name.trim();
      if (name != null && name.isNotEmpty) {
        return name.split(' ').first.toUpperCase();
      }
    } catch (_) {}
    return 'TATUKULA';
  }


  void _submitSearch(String query) {
    String q = query.trim();
    if (q.isEmpty) {
      q = _typingPhrases[_phraseIndex];
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServicesScreen(initialQuery: q),
      ),
    );
  }

  void _copyCouponCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    setState(() => _copiedCoupon = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Coupon code "$code" copied to clipboard!'),
        backgroundColor: const Color(0xFFFF8A3D),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedCoupon = false);
    });
  }

  Future<void> tryFetchNotifications(BuildContext context) async {
    try {
      await context.read<NotificationProvider>().fetchNotifications();
    } catch (_) {}
  }

  Future<void> tryFetchAddresses(BuildContext context) async {
    try {
      await context.read<AddressProvider>().fetchAddresses();
    } catch (_) {}
  }

  Widget _buildTopHeader(BuildContext context, {int unreadCount = 0}) {
    final isAuthenticated = context.watch<AuthProvider>().isAuthenticated;
    var locationLabel = _selectedCity;
    try {
      final selectedAddr = context.watch<AddressProvider>().selectedAddress;
      if (isAuthenticated &&
          selectedAddr != null &&
          selectedAddr.city.isNotEmpty) {
        locationLabel = selectedAddr.city;
      }
    } catch (_) {}
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E1B2E).withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left: Brand Logo + Location option under it
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // HomeCareX Brand Logo
              Image.asset(
                'assets/images/logo.png',
                height: 26,
                fit: BoxFit.contain,
                semanticLabel: 'HOMECAREX',
                errorBuilder: (_, __, ___) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF9548), Color(0xFFFF7A1A)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.home_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    RichText(
                      text: const TextSpan(
                        children: [
                          TextSpan(
                            text: 'HOMECARE',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          TextSpan(
                            text: 'X',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 6),

              // Location option directly under the logo
              GestureDetector(
                onTap: () {
                  if (isAuthenticated) {
                    setState(() => _isCityPickerOpen = !_isCityPickerOpen);
                  } else {
                    _showCityPickerSheet(context);
                  }
                },
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.location_on_rounded,
                        size: 13,
                        color: Color(0xFFEF4444),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        locationLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        _isCityPickerOpen
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 15,
                        color: const Color(0xFF64748B),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Bell Icon (badge count: unread notifications count)
          NotificationBellButton(
            count: unreadCount,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const NotificationsScreen()),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showCityPickerSheet(BuildContext context) async {
    const cities = [
      {'name': 'Hyderabad', 'state': 'Telangana'},
      {'name': 'Bengaluru', 'state': 'Karnataka'},
      {'name': 'Mumbai', 'state': 'Maharashtra'},
      {'name': 'Delhi NCR', 'state': 'Delhi'},
      {'name': 'Chennai', 'state': 'Tamil Nadu'},
      {'name': 'Pune', 'state': 'Maharashtra'},
      {'name': 'Kolkata', 'state': 'West Bengal'},
      {'name': 'Ahmedabad', 'state': 'Gujarat'},
    ];

    setState(() => _isCityPickerOpen = true);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 20,
                    color: Color(0xFF4F46E5),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Select Your City',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: () => Navigator.of(ctx).pop(),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 2.35,
                children: cities.map((c) {
                  final isSelected = c['name'] == _selectedCity;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedCity = c['name']!;
                      });
                      Navigator.of(ctx).pop();
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFFEFF6FF) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF3B82F6)
                              : const Color(0xFFE2E8F0),
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  c['name']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? const Color(0xFF2563EB)
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  c['state']!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Color(0xFF2563EB),
                            ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );

    if (mounted) {
      setState(() => _isCityPickerOpen = false);
    }
  }

  Widget _buildSavedAddressesDropdown(BuildContext context) {
    final addressProvider = context.watch<AddressProvider>();
    final addresses = addressProvider.addresses;
    final selectedId = addressProvider.selectedAddress?.id;

    return Material(
      color: Colors.transparent,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () {
                setState(() => _isCityPickerOpen = false);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SavedAddressesScreen()),
                );
              },
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
              child: const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(
                  children: [
                    Icon(Icons.add, size: 18, color: Color(0xFF4338CA)),
                    SizedBox(width: 8),
                    Text(
                      'Add new address',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF4338CA),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Text(
                'Saved addresses',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                ),
              ),
            ),
            if (addresses.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Text(
                  'No saved addresses yet.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                ),
              )
            else
              ...addresses.map((addr) {
                final isSelected = addr.id == selectedId;
                final fullLine = [
                  addr.formattedAddress,
                  addr.city,
                  addr.pincode,
                ].where((s) => s.trim().isNotEmpty).join(', ');
                final labelLower = addr.label.toLowerCase();
                final icon = labelLower.contains('work') || labelLower.contains('office')
                    ? Icons.work_outline_rounded
                    : (labelLower.contains('home')
                        ? Icons.home_outlined
                        : Icons.location_on_outlined);

                return InkWell(
                  onTap: () {
                    addressProvider.selectAddress(addr.id);
                    setState(() {
                      if (addr.city.isNotEmpty) {
                        _selectedCity = addr.city;
                      }
                      _isCityPickerOpen = false;
                    });
                  },
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            icon,
                            size: 18,
                            color: isSelected
                                ? const Color(0xFF4338CA)
                                : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                addr.label.isNotEmpty ? addr.label : 'Address',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                fullLine,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          const Padding(
                            padding: EdgeInsets.only(left: 8, top: 2),
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Color(0xFF4338CA),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isAuthenticated = auth.isAuthenticated;
    final catalog = context.watch<CatalogProvider>();
    final bookingProvider = context.watch<BookingProvider>();
    final allBookings = bookingProvider.bookings;
    final activeBookings = bookingProvider.activeBookings;

    final liveActiveBookings = activeBookings.where((b) {
      final s = b.status.toLowerCase().trim();
      return s == 'assigned' ||
          s == 'en_route' ||
          s == 'arrived' ||
          s == 'in_progress' ||
          s == 'ongoing';
    }).toList();

    final upcomingBookings = activeBookings.where((b) {
      final s = b.status.toLowerCase().trim();
      return s != 'assigned' &&
          s != 'en_route' &&
          s != 'arrived' &&
          s != 'in_progress' &&
          s != 'ongoing';
    }).toList();

    int unreadNotifications = 0;
    try {
      final notifProvider = context.watch<NotificationProvider>();
      unreadNotifications = notifProvider.unreadCount;
    } catch (_) {}

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFC),
      body: SafeArea(
        child: Column(
          children: [
            // Sticky Top Header (Brand logo + Location option under it + Notification bell)
            _buildTopHeader(
              context,
              unreadCount: unreadNotifications,
            ),
            Expanded(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  RefreshIndicator(
                    onRefresh: () async {
                      try {
                        await Future.wait([
                          catalog.fetchCatalog(),
                          context.read<BookingProvider>().fetchBookings(),
                          tryFetchNotifications(context),
                          tryFetchAddresses(context),
                        ]);
                      } catch (e) {
                        debugPrint('[HomeScreen] Refresh error: $e');
                      }
                    },
                    color: AppColors.brand,
                    child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 12),

                      // 1. GREETING SECTION (Live badge + Welcome, firstName or Welcome to HomeCareX + subtitle)
                      _buildGreetingSection(context, isAuthenticated: isAuthenticated),

                      const SizedBox(height: 16),

                      // 2. CATEGORY HERO BANNER CAROUSEL (photo + dots + title)
                      _buildCustomerHeroBanner(context, catalog),

                      const SizedBox(height: 14),

                      // 3. SEARCH BAR (Search input + Mic + Orange search button)
                      _buildSearchBar(context),

                      const SizedBox(height: 18),

                      // 4. ACTIVE BOOKINGS STEPPER CARD (matches web mobile ActiveBookingCard)
                      if (isAuthenticated && liveActiveBookings.isNotEmpty) ...[
                        _buildActiveBookingsSection(context, liveActiveBookings),
                        const SizedBox(height: 18),
                      ],

                      // 5. QUICK ACTIONS ROW (matches web mobile QuickActions: Book again / Track order / Refer & earn / Get support)
                      if (isAuthenticated) ...[
                        _buildQuickActionsSection(
                          context,
                          activeBookings: activeBookings,
                          hasBookingHistory: allBookings.isNotEmpty,
                        ),
                        const SizedBox(height: 18),
                      ],

                      // 6. UPCOMING BOOKINGS SECTION (matches web mobile UpcomingBookings)
                      if (isAuthenticated && upcomingBookings.isNotEmpty) ...[
                        _buildUpcomingSection(context, upcomingBookings.first),
                        const SizedBox(height: 18),
                      ],

                      // 7. BROWSE CATEGORIES (2x2 Photographic Grid matching web mobile CategoryCard)
                      _buildCustomerBrowseCategoriesSection(context, catalog),

                      const SizedBox(height: 20),

                      // 8. SERVICES FOR YOU (Horizontal Scrolling Service Cards matching web mobile ServiceCard)
                      _buildCustomerServicesForYouSection(context, catalog),

                      const SizedBox(height: 22),

                      // 9. OFFERS FOR YOU (Discount & Referral Carousel Cards matching web mobile OffersCarousel)
                      _buildCustomerOffersSection(context, auth),

                      const SizedBox(height: 36),
              ],
            ),
          ),
        ),
                  if (_isCityPickerOpen && isAuthenticated) ...[
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () => setState(() => _isCityPickerOpen = false),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      left: 16,
                      right: 16,
                      child: _buildSavedAddressesDropdown(context),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }


  String _formatScheduledDate(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final day = dt.day;
    final month = months[(dt.month - 1).clamp(0, 11)];
    final hour = dt.hour;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = hour >= 12 ? 'PM' : 'AM';
    final h12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    return '$day $month, $h12:$minute $period';
  }

  String _formatStatusBadge(String status, String? partnerName) {
    final s = status.toLowerCase().trim();
    if (s == 'in_progress' || s == 'ongoing') return 'In Progress';
    if (s == 'completed') return 'Completed';
    if (s == 'cancelled') return 'Cancelled';
    if (partnerName != null && partnerName.isNotEmpty && partnerName.toLowerCase() != 'unassigned') {
      return 'Partner Assigned';
    }
    if (s == 'confirmed' || s == 'assigned') return 'Partner Assigned';
    return 'Pending';
  }

  Widget _buildActiveBookingsSection(
    BuildContext context,
    List<BookingModel> bookings,
  ) {
    final visible = bookings.take(2).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.calendar_today_rounded,
                    size: 18,
                    color: AppColors.brand,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Active Bookings',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${bookings.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF4F46E5),
                      ),
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ActiveBookingsScreen()),
                  );
                },
                behavior: HitTestBehavior.opaque,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'View all',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.brand,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.brand,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...visible.map((booking) => _buildActiveBookingCard(context, booking)),
        ],
      ),
    );
  }

  Widget _buildActiveBookingCard(BuildContext context, BookingModel booking) {
    final s = booking.status.toLowerCase().trim();
    late final String label;
    late final List<String> steps;
    late final int activeStep;
    late final Color activeColor;
    late final Color pillBg;
    late final Color pillFg;

    switch (s) {
      case 'arrived':
        label = 'Arrived';
        steps = const ['Assigned', 'En Route', 'Arrived', 'In Progress'];
        activeStep = 2;
        activeColor = const Color(0xFF10B981);
        pillBg = const Color(0xFFECFDF5);
        pillFg = const Color(0xFF059669);
        break;
      case 'en_route':
        label = 'En Route';
        steps = const ['Assigned', 'En Route', 'On Site', 'Completed'];
        activeStep = 1;
        activeColor = const Color(0xFFF97316);
        pillBg = const Color(0xFFFFF7ED);
        pillFg = const Color(0xFFEA580C);
        break;
      case 'in_progress':
      case 'ongoing':
        label = 'In Progress';
        steps = const ['Assigned', 'En Route', 'In Progress', 'Completed'];
        activeStep = 2;
        activeColor = const Color(0xFF4F46E5);
        pillBg = const Color(0xFFEEF2FF);
        pillFg = const Color(0xFF4F46E5);
        break;
      case 'assigned':
      default:
        label = 'Assigned';
        steps = const ['Assigned', 'En Route', 'Arrived', 'Completed'];
        activeStep = 0;
        activeColor = const Color(0xFF2563EB);
        pillBg = const Color(0xFFEFF6FF);
        pillFg = const Color(0xFF2563EB);
        break;
    }

    final who = (booking.partnerName != null &&
            booking.partnerName!.trim().isNotEmpty &&
            booking.partnerName!.toLowerCase() != 'unassigned')
        ? booking.partnerName!.trim()
        : 'Partner';
    final partnerStatus = s == 'en_route'
        ? '$who is on the way'
        : s == 'arrived'
            ? '$who has arrived'
            : (s == 'in_progress' || s == 'ongoing')
                ? '$who is working on it'
                : '$who has been assigned';

    final imagePath = ServiceImageResolver.resolve('', booking.serviceTitle);
    final focus = ServiceImageResolver.resolveFocus('', booking.serviceTitle);

    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => BookingTrackingScreen(booking: booking),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFF1F5F9)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E1B2E).withValues(alpha: 0.05),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Image.asset(
                      imagePath,
                      fit: BoxFit.cover,
                      alignment: focus,
                      errorBuilder: (_, __, ___) => Container(
                        color: const Color(0xFFEEECFB),
                        child: const Icon(
                          Icons.handyman_rounded,
                          color: AppColors.brand,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              booking.serviceTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: pillBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: activeColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: pillFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            size: 13,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              _formatScheduledDate(booking.scheduledAt),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: Color(0xFF94A3B8),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 13,
                            color: Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              partnerStatus,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: List.generate(steps.length * 2 - 1, (idx) {
                if (idx.isEven) {
                  final stepIdx = idx ~/ 2;
                  final reached = stepIdx <= activeStep;
                  return Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: reached ? activeColor : const Color(0xFFE2E8F0),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: reached
                          ? const Icon(
                              Icons.check_rounded,
                              size: 12,
                              color: Colors.white,
                            )
                          : Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                            ),
                    ),
                  );
                }
                final leftStep = idx ~/ 2;
                final lineDone = leftStep < activeStep;
                return Expanded(
                  child: Container(
                    height: 2,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: lineDone ? activeColor : const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(steps.length, (idx) {
                final reached = idx <= activeStep;
                return Expanded(
                  child: Text(
                    steps[idx],
                    textAlign: idx == 0
                        ? TextAlign.left
                        : (idx == steps.length - 1
                            ? TextAlign.right
                            : TextAlign.center),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: reached ? FontWeight.w600 : FontWeight.w500,
                      color: reached
                          ? const Color(0xFF334155)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsSection(
    BuildContext context, {
    required List<BookingModel> activeBookings,
    required bool hasBookingHistory,
  }) {
    final hasActive = activeBookings.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFF1F5F9)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E1B2E).withValues(alpha: 0.05),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            _buildQuickActionItem(
              label: 'Book again',
              icon: Icons.replay_rounded,
              colors: const [Color(0xFF6366F1), Color(0xFF4F46E5)],
              shadowColor: const Color(0xFF4F46E5),
              disabled: !hasBookingHistory,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ServicesScreen()),
                );
              },
            ),
            _buildQuickActionItem(
              label: 'Track order',
              icon: Icons.navigation_rounded,
              colors: const [Color(0xFFFB923C), Color(0xFFEA580C)],
              shadowColor: const Color(0xFFEA580C),
              disabled: !hasActive,
              onTap: () {
                if (activeBookings.length == 1) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          BookingTrackingScreen(booking: activeBookings.first),
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ActiveBookingsScreen(),
                    ),
                  );
                }
              },
            ),
            _buildQuickActionItem(
              label: 'Refer & earn',
              icon: Icons.card_giftcard_rounded,
              colors: const [Color(0xFFF472B6), Color(0xFFDB2777)],
              shadowColor: const Color(0xFFDB2777),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ReferralsScreen()),
                );
              },
            ),
            _buildQuickActionItem(
              label: 'Get support',
              icon: Icons.headset_mic_rounded,
              colors: const [Color(0xFF34D399), Color(0xFF059669)],
              shadowColor: const Color(0xFF059669),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MyTicketsScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionItem({
    required String label,
    required IconData icon,
    required List<Color> colors,
    required Color shadowColor,
    bool disabled = false,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: disabled ? null : onTap,
        behavior: HitTestBehavior.opaque,
        child: Opacity(
          opacity: disabled ? 0.42 : 1.0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: colors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: disabled
                      ? null
                      : [
                          BoxShadow(
                            color: shadowColor.withValues(alpha: 0.32),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                ),
                child: Center(
                  child: Icon(icon, size: 20, color: Colors.white),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: disabled
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF1E293B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUpcomingSection(BuildContext context, BookingModel booking) {
    final imagePath = ServiceImageResolver.resolve('', booking.serviceTitle);
    final focus = ServiceImageResolver.resolveFocus('', booking.serviceTitle);
    final formattedDate = _formatScheduledDate(booking.scheduledAt);
    final statusBadge = _formatStatusBadge(booking.status, booking.partnerName);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Upcoming',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E1B2E),
                ),
              ),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const BookingsScreen()),
                  );
                },
                child: const Text(
                  'View all',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => BookingTrackingScreen(booking: booking),
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFF1F5F9)),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1E1B2E).withValues(alpha: 0.05),
                    blurRadius: 18,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Service Image Thumbnail
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 54,
                      height: 54,
                      child: Image.asset(
                        imagePath,
                        fit: BoxFit.cover,
                        alignment: focus,
                        errorBuilder: (_, __, ___) => Container(
                          color: const Color(0xFFEEECFB),
                          child: const Icon(
                            Icons.handyman_rounded,
                            color: AppColors.brand,
                            size: 28,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Title, Schedule Date/Time, Location
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          booking.serviceTitle,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                            height: 1.25,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formattedDate,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on_rounded,
                              size: 13,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 2),
                            Expanded(
                              child: Text(
                                booking.address.isNotEmpty
                                    ? booking.address
                                    : 'Select address',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF94A3B8),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Badge & Price
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEECFB),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          statusBadge,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.brand,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '₹${booking.amount.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // AUTHENTICATED CUSTOMER HOME SECTIONS (matching localhost:3000/customer)
  // ---------------------------------------------------------------------------

  Widget _buildGreetingSection(BuildContext context, {required bool isAuthenticated}) {
    final greeting = _greetingForNow();
    final firstName = _getUserFirstName(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Live greeting badge: • Good afternoon / evening / morning
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFD9DCF7)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E1B2E).withValues(alpha: 0.03),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFF10B981), // Live Emerald
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  greeting,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E1B2E),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Welcome, TATUKULA or Welcome to HomeCareX
          Text(
            isAuthenticated ? 'Welcome, $firstName' : 'Welcome to HomeCareX',
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E1B2E),
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 4),

          // Subtitle
          const Text(
            'Trusted professionals at your door. Transparent prices, no surprises.',
            style: TextStyle(
              fontSize: 13,
              color: Color(0xFF6B7280),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerHeroBanner(BuildContext context, CatalogProvider catalog) {
    final slides = _resolvedHeroSlides(catalog);
    final activeIndex = _customerHeroIndex.clamp(0, slides.length - 1);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Carousel photo box
          SizedBox(
            height: 180,
            child: PageView.builder(
              controller: _customerHeroPageController,
              itemCount: slides.length,
              onPageChanged: (index) {
                setState(() {
                  _customerHeroIndex = index;
                });
              },
              itemBuilder: (context, index) {
                final slide = slides[index];
                return GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ServicesScreen(initialCategory: slide.slug),
                      ),
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF1E1B2E).withValues(alpha: 0.10),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(26),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (slide.networkImageUrl != null)
                            Image.network(
                              slide.networkImageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Image.asset(
                                slide.imagePath,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            Image.asset(
                              slide.imagePath,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: const Color(0xFFEEECFB),
                                child: const Center(
                                  child: Icon(Icons.handyman_rounded, color: AppColors.brand, size: 48),
                                ),
                              ),
                            ),
                          // Subtle dark gradient overlay at bottom
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 60,
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.40),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Indicator dots at bottom right of photo matching web reference
                          Positioned(
                            bottom: 12,
                            right: 14,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(slides.length, (dotIdx) {
                                final isActive = dotIdx == activeIndex;
                                return AnimatedContainer(
                                  duration: const Duration(milliseconds: 250),
                                  margin: const EdgeInsets.only(left: 5),
                                  width: isActive ? 22 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: isActive
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // Category name below photo
          GestureDetector(
            onTap: () {
              final currentSlide = slides[activeIndex];
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ServicesScreen(initialCategory: currentSlide.slug),
                ),
              );
            },
            child: Text(
              slides[activeIndex].title,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1E1B2E),
                letterSpacing: -0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerBrowseCategoriesSection(
    BuildContext context,
    CatalogProvider catalog,
  ) {
    final List<Widget> categoryCards;
    if (catalog.hasRemoteCategories && catalog.categories.isNotEmpty) {
      final list = List<CategoryModel>.from(catalog.categories);
      const preferredOrder = [
        'salon-spa',
        'appliance-repair-service',
        'appliance-repair',
        'home-cleaning',
        'electrical-plumbing',
      ];
      list.sort((a, b) {
        final iA = preferredOrder.indexWhere((p) => a.slug.toLowerCase().contains(p));
        final iB = preferredOrder.indexWhere((p) => b.slug.toLowerCase().contains(p));
        final pA = iA == -1 ? 999 : iA;
        final pB = iB == -1 ? 999 : iB;
        return pA.compareTo(pB);
      });
      categoryCards = list.take(4).map((c) {
        final count = c.servicesCount;
        final netImg = (c.imageUrl != null &&
                c.imageUrl!.startsWith('http') &&
                !c.imageUrl!.contains('/icons/'))
            ? c.imageUrl
            : null;
        return _buildCustomerCategoryCard(
          title: c.name,
          subtitle: '$count ${count == 1 ? 'service' : 'services'}',
          imagePath: _categoryAssetFor(c.slug, c.name),
          networkImageUrl: netImg,
          slug: c.slug,
        );
      }).toList();
    } else {
      categoryCards = [
        _buildCustomerCategoryCard(
          title: 'Salon & Spa',
          subtitle: '6 services',
          imagePath: 'assets/images/Home-spa-women.webp',
          slug: 'salon-spa',
        ),
        _buildCustomerCategoryCard(
          title: 'Appliance Repair &\nService',
          subtitle: '6 services',
          imagePath: 'assets/images/quality-service.jpg',
          slug: 'appliance-repair-service',
        ),
        _buildCustomerCategoryCard(
          title: 'Home Cleaning',
          subtitle: '5 services',
          imagePath: 'assets/images/home-cleaning.jpg',
          slug: 'home-cleaning',
        ),
        _buildCustomerCategoryCard(
          title: 'Electrical & Plumbing',
          subtitle: '6 services',
          imagePath: 'assets/images/electrical.jpg',
          slug: 'electrical-plumbing',
        ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Browse categories',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                ),
              ),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CategoriesScreen()),
                  );
                },
                behavior: HitTestBehavior.opaque,
                child: const Text(
                  'View all',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.brand,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.15,
            children: categoryCards,
          ),
        ),
      ],
    );
  }

  Widget _buildCustomerCategoryCard({
    required String title,
    required String subtitle,
    required String imagePath,
    String? networkImageUrl,
    required String slug,
  }) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ServicesScreen(initialCategory: slug),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white, width: 1),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E1B2E).withValues(alpha: 0.08),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(19),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Photo
              if (networkImageUrl != null)
                Image.network(
                  networkImageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Image.asset(
                    imagePath,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Image.asset(
                  imagePath,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: const Color(0xFFEEECFB),
                    child: const Center(
                      child: Icon(Icons.home_repair_service_rounded, color: AppColors.brand, size: 36),
                    ),
                  ),
                ),

              // Gradient Overlay (dark at bottom for high legibility)
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      const Color(0xFF141224).withValues(alpha: 0.45),
                      const Color(0xFF141224).withValues(alpha: 0.88),
                    ],
                    stops: const [0.35, 0.65, 1.0],
                  ),
                ),
              ),

              // Top right white circle with arrow icon
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: AppColors.brand,
                    ),
                  ),
                ),
              ),

              // Bottom-left title and subtitle
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.2,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDurationText(int minutes) {
    if (minutes < 60) return '$minutes mins';
    final hrs = minutes ~/ 60;
    final rem = minutes % 60;
    if (rem == 0) return '$hrs ${hrs == 1 ? 'hr' : 'hrs'}';
    return '$hrs hr $rem mins';
  }

  Widget _buildCustomerServicesForYouSection(BuildContext context, CatalogProvider catalog) {
    final services = catalog.popularServices;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Services for you',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: services
                .map((s) => _buildCustomerServiceCard(context: context, service: s))
                .toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildCustomerServiceCard({
    required BuildContext context,
    required ServiceModel service,
  }) {
    final localImagePath = ServiceImageResolver.resolve(service.slug, service.name);
    final focus = ServiceImageResolver.resolveFocus(service.slug, service.name);
    final networkImg = (service.imageUrl != null && service.imageUrl!.startsWith('http'))
        ? service.imageUrl
        : null;
    final ratingLabel =
        service.reviewsCount > 0 ? service.rating.toStringAsFixed(1) : 'New';
    final durationLabel = _formatDurationText(service.durationMinutes);
    final priceLabel = service.price.round();

    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ServiceDetailsScreen(service: service),
          ),
        );
      },
      child: Container(
        width: 188,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFF1F5F9)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E1B2E).withValues(alpha: 0.07),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 110,
                width: double.infinity,
                child: networkImg != null
                    ? Image.network(
                        networkImg,
                        fit: BoxFit.cover,
                        alignment: focus,
                        errorBuilder: (_, __, ___) => Image.asset(
                          localImagePath,
                          fit: BoxFit.cover,
                          alignment: focus,
                        ),
                      )
                    : Image.asset(
                        localImagePath,
                        fit: BoxFit.cover,
                        alignment: focus,
                        errorBuilder: (_, __, ___) => Container(
                          color: const Color(0xFFEEECFB),
                          child: const Center(
                            child: Icon(Icons.handyman_rounded, color: AppColors.brand, size: 30),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              service.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(
                  Icons.star_rounded,
                  size: 14,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 3),
                Text(
                  ratingLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const Text(
                  ' · ',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Icon(
                  Icons.access_time_rounded,
                  size: 12,
                  color: AppColors.muted,
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    durationLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '₹$priceLabel',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Book',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomerOffersSection(BuildContext context, AuthProvider auth) {
    final referralCode = (auth.user?.referralCode != null &&
            auth.user!.referralCode!.trim().isNotEmpty)
        ? auth.user!.referralCode!.trim()
        : 'REFERRAL';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Offers for you',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              // Offer 1: Flat 20% OFF (matches web mobile OffersCarousel)
              GestureDetector(
                onTap: () => _copyCouponCode('HOME20'),
                child: Container(
                  width: 300,
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFEEF2FE), Color(0xFFEDF0FB)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFD9E1FA)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E1B2E).withValues(alpha: 0.06),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Flat 20% OFF',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'On Your First Booking',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _copiedCoupon ? 'Copied! ✓' : 'Use Code: HOME20',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brand,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: const Text(
                                'HOME20',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF97316),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _copiedCoupon
                                      ? Icons.check_rounded
                                      : Icons.copy_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _copiedCoupon ? 'Copied' : 'Copy',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Offer 2: Referral Card (matches web mobile OffersCarousel)
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ReferralsScreen()),
                  );
                },
                child: Container(
                  width: 300,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFEEF2FE), Color(0xFFEDF0FB)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFD9E1FA)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.06),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.card_giftcard_rounded,
                            size: 26,
                            color: Color(0xFF16A34A),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Refer a friend, earn ₹50',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Both of you get wallet credit on their first booking.',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Text(
                                referralCode,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => _copyCouponCode(referralCode),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF97316),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.copy_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 5),
                                  Text(
                                    'Copy',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFFD9DCF7)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF4338CA).withValues(alpha: 0.08),
              blurRadius: 18,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            const SizedBox(width: 14),
            const Icon(
              Icons.search_rounded,
              color: Color(0xFF9CA3AF),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (val) => _submitSearch(val),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF1E1B2E),
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  filled: false,
                  fillColor: Colors.transparent,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  hintText: _searchController.text.isEmpty ? _animatedHint : null,
                  hintStyle: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF9CA3AF),
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
            // Voice Mic button
            GestureDetector(
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Voice Search: Speak now (e.g., "AC repair")'),
                    duration: Duration(seconds: 2),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFFEEECFB),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.mic_rounded,
                    color: AppColors.brand,
                    size: 19,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Vibrant Orange Search Button
            GestureDetector(
              onTap: () => _submitSearch(_searchController.text),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF8A3D),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF8A3D).withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(
                    Icons.search_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 7),
          ],
        ),
      ),
    );
  }
}
