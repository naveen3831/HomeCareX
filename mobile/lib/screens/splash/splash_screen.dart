import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/api_service.dart';
import '../../core/services/storage_service.dart';
import '../../providers/auth_provider.dart';
import '../main_navigation_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../partner/partner_onboarding_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _scaleAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutBack),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeIn),
    );

    _animController.forward();
    _bootstrap();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _prewarmCoreImages() async {
    if (!mounted) return;
    const assetsToWarm = <({String path, int width})>[
      (path: 'assets/images/logo.png', width: 240),
      (path: 'assets/images/quality-service.jpg', width: 720),
      (path: 'assets/images/home-cleaning.jpg', width: 400),
      (path: 'assets/images/Home-spa-women.webp', width: 400),
      (path: 'assets/images/electrical.jpg', width: 400),
      (path: 'assets/images/appliance-repair.webp', width: 400),
      (path: 'assets/images/home-cleaning.webp', width: 400),
    ];
    await Future.wait(
      assetsToWarm.map((entry) async {
        if (!mounted) return;
        try {
          await precacheImage(
            ResizeImage(AssetImage(entry.path), width: entry.width),
            context,
          );
        } catch (_) {}
      }),
    );
  }

  Future<void> _bootstrap() async {
    try {
      // Pre-resolve a reachable backend (and heal stale saved custom URLs)
      // and warm core home/category images while the branded splash delay runs
      // so initial screens and tab swipes don't hitch.
      await Future.wait([
        Future.delayed(const Duration(milliseconds: 1200)),
        ApiService.ensureReachableBaseUrl(),
        _prewarmCoreImages()
            .timeout(const Duration(milliseconds: 900), onTimeout: () {}),
      ]);

      if (!mounted) return;

      final auth = context.read<AuthProvider>();
      final token = await StorageService.getToken();
      final refreshToken = await StorageService.getRefreshToken();
      final isLoggedOut = await StorageService.isLoggedOut();
      final cachedUser = await StorageService.getUser();

      if (!mounted) return;

      final hasCredentials = (token != null && token.isNotEmpty) ||
          (refreshToken != null && refreshToken.isNotEmpty);

      if (hasCredentials && !isLoggedOut && cachedUser != null) {
        if ((token == null ||
                token.isEmpty ||
                ApiService.isTokenExpiringSoon(token)) &&
            refreshToken != null &&
            refreshToken.isNotEmpty) {
          await ApiService.refreshSession();
          if (!mounted) return;
        }

        final latestLoggedOut = await StorageService.isLoggedOut();
        final latestToken = await StorageService.getToken();
        final latestRefresh = await StorageService.getRefreshToken();
        final stillHasCredentials =
            (latestToken != null && latestToken.isNotEmpty) ||
            (latestRefresh != null && latestRefresh.isNotEmpty);
        final latestUser = await StorageService.getUser() ?? cachedUser;
        if (!mounted) return;

        if (!latestLoggedOut && stillHasCredentials) {
          auth.setUser(latestUser);
          auth.checkAuth(); // Non-blocking background refresh
          final isPartner = latestUser.role.toLowerCase() == 'partner';
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => isPartner
                  ? const PartnerOnboardingScreen()
                  : const MainNavigationScreen(),
            ),
          );
          return;
        }
      }

      auth.checkAuth(); // Non-blocking background call
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const OnboardingScreen(),
        ),
      );
    } catch (e) {
      debugPrint('[SplashScreen] Bootstrap error: $e');
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const OnboardingScreen()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF312E81), Color(0xFF4338CA), Color(0xFF6366F1)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(flex: 2),

              // Animated Brand Logo
              ScaleTransition(
                scale: _scaleAnimation,
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/images/logo.png',
                      height: 48,
                      fit: BoxFit.contain,
                      semanticLabel: 'HomeCareX Logo',
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.home_repair_service_rounded,
                        color: AppColors.brand,
                        size: 52,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Brand Title
              FadeTransition(
                opacity: _fadeAnimation,
                child: const Text(
                  'HomeCareX',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 1.2,
                  ),
                ),
              ),

              const SizedBox(height: 8),

              // Tagline
              FadeTransition(
                opacity: _fadeAnimation,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Verified On-Demand Home Services',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),

              const Spacer(flex: 2),

              // Subtle bottom loader
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                ),
              ),

              const SizedBox(height: 20),

              const Text(
                'v1.0.0 • Customer Edition',
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: 12,
                  letterSpacing: 0.5,
                ),
              ),

              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

