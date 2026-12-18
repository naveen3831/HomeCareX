import 'package:flutter/foundation.dart';

class ApiConstants {
  /// Toggle between local development (`false`) and production (`true`).
  static const bool isProduction = bool.fromEnvironment(
    'IS_PRODUCTION',
    defaultValue: true,
  );

  /// Production backend API base URL (used when [isProduction] is `true`).
  static const String productionBaseUrl = String.fromEnvironment(
    'PROD_API_BASE_URL',
    defaultValue: 'https://homecarex.speshway.site/api/v1',
  );

  // Machine Wi-Fi LAN IP for physical device connection on the local network.
  static const String lanHost = '192.168.1.68';
  static const int port = 5000;
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String? _customBaseUrl;
  static String? _resolvedBaseUrl;

  static String? get customBaseUrl => _customBaseUrl;

  static String get localBaseUrl => 'http://127.0.0.1:$port/api/v1';
  static String get defaultLanBaseUrl => 'http://$lanHost:$port/api/v1';
  static String get emulatorBaseUrl => 'http://10.0.2.2:$port/api/v1';

  /// Normalizes an IP address, host:port, origin, or full URL into a `/api/v1` base URL.
  /// Returns `null` if [raw] cannot be parsed into a valid HTTP(S) host.
  static String? tryNormalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final hasScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed);
    if (trimmed.contains('://') && !hasScheme) return null;

    final candidate = hasScheme ? trimmed : 'http://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.trim().isEmpty) return null;

    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;

    // If user typed a bare host/IP without scheme or port (e.g. "192.168.1.38"),
    // default to the local backend port so mobile connects out of the box.
    final effectivePort = uri.hasPort
        ? uri.port
        : (!hasScheme && scheme == 'http' ? port : null);

    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (path.isEmpty) {
      path = '/api/v1';
    } else if (path.toLowerCase() == '/api') {
      path = '/api/v1';
    }

    final normalized = Uri(
      scheme: scheme,
      host: uri.host,
      port: effectivePort,
      path: path,
    ).toString();

    return normalized.replaceAll(RegExp(r'/+$'), '');
  }

  static void setCustomBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      _customBaseUrl = null;
      return;
    }
    _customBaseUrl = tryNormalizeBaseUrl(trimmed) ?? trimmed;
  }

  static void clearCustomBaseUrl() {
    _customBaseUrl = null;
  }

  static void setResolvedBaseUrl(String? url) {
    _resolvedBaseUrl = (url == null || url.trim().isEmpty) ? null : url.trim();
  }

  static bool get _isMobileDevice =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  // Active or default backend API base URL.
  static String get baseUrl {
    if (isProduction) {
      return tryNormalizeBaseUrl(productionBaseUrl) ?? productionBaseUrl;
    }
    if (_customBaseUrl != null && _customBaseUrl!.isNotEmpty) {
      return _customBaseUrl!;
    }
    if (_envBaseUrl.trim().isNotEmpty) {
      return tryNormalizeBaseUrl(_envBaseUrl) ?? _envBaseUrl.trim();
    }
    if (_resolvedBaseUrl != null && _resolvedBaseUrl!.isNotEmpty) {
      return _resolvedBaseUrl!;
    }
    return _isMobileDevice ? defaultLanBaseUrl : localBaseUrl;
  }

  static String get fallbackBaseUrl =>
      isProduction ? productionBaseUrl : defaultLanBaseUrl;

  /// Socket.IO origin derived from the active backend REST base URL.
  static String get socketBaseUrl {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) {
      return 'http://$lanHost:$port';
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
    ).toString();
  }

  /// Ordered, deduplicated list of auto-detected backend base URLs.
  static List<String> get defaultCandidateBaseUrls {
    final candidates = <String>[];
    void addUnique(String? url) {
      if (url != null && url.isNotEmpty && !candidates.contains(url)) {
        candidates.add(url);
      }
    }

    if (_envBaseUrl.trim().isNotEmpty) {
      addUnique(tryNormalizeBaseUrl(_envBaseUrl) ?? _envBaseUrl.trim());
    }

    if (isProduction) {
      addUnique(tryNormalizeBaseUrl(productionBaseUrl) ?? productionBaseUrl);
      return candidates;
    }

    // 127.0.0.1 works immediately for web, desktop, and USB adb reverse,
    // and fails fast (<10ms) with Connection Refused on Wi-Fi devices.
    addUnique(localBaseUrl);
    addUnique(defaultLanBaseUrl);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      addUnique(emulatorBaseUrl);
    }
    return candidates;
  }

  /// Ordered, deduplicated list of backend base URLs to try for API calls.
  static List<String> get candidateBaseUrls {
    if (isProduction) {
      return [tryNormalizeBaseUrl(productionBaseUrl) ?? productionBaseUrl];
    }
    if (_customBaseUrl != null && _customBaseUrl!.isNotEmpty) {
      return [_customBaseUrl!];
    }
    return defaultCandidateBaseUrls;
  }

  /// Fallback backend URLs to probe when a saved custom URL is unreachable.
  static List<String> get fallbackCandidateBaseUrls {
    final custom = _customBaseUrl;
    final candidates = <String>[];
    void addUnique(String? url) {
      if (url != null &&
          url.isNotEmpty &&
          url != custom &&
          !candidates.contains(url)) {
        candidates.add(url);
      }
    }

    if (custom != null && custom.isNotEmpty) {
      final uri = Uri.tryParse(custom);
      if (uri != null &&
          uri.scheme.toLowerCase() == 'http' &&
          uri.host.isNotEmpty &&
          uri.hasPort &&
          uri.port != port) {
        addUnique(
          Uri(
            scheme: 'http',
            host: uri.host,
            port: port,
            path: '/api/v1',
          ).toString(),
        );
      }
    }

    for (final url in defaultCandidateBaseUrls) {
      addUnique(url);
    }
    return candidates;
  }

  // Endpoints
  static const String health = '/health';
  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';
  static const String forgotPassword = '/auth/forgot-password';
  static const String resetPassword = '/auth/reset-password';
  static const String profile = '/customer/profile';
  static const String profileAvatar = '/customer/profile/avatar';
  static const String categories = '/categories';
  static const String services = '/services';
  static const String bookings = '/bookings';
  static const String wallet = '/wallet';
  static const String referrals = '/referrals';
  static const String tickets = '/support/tickets';
  static const String banners = '/banners';
  static const String uploadImage = '/uploads/image';
  static const String reviews = '/reviews';
  static const String reviewsPending = '/reviews/pending';
  static const String payments = '/payments';
  static const String changePassword = '/auth/change-password';
  static const String customerPreferences = '/customer/preferences';
  static const String customerNotifications = '/customer/notifications';
  static const String pushToken = '/notifications/push-token';
  static const String pushStatus = '/notifications/push-status';
  static const String sessions = '/auth/sessions';
  static const String logoutAll = '/auth/logout-all';
  static const String addresses = '/addresses';

  // Partner endpoints
  static const String partnerDashboard = '/partner/dashboard';
  static const String partnerJobs = '/partner/jobs';
  static const String partnerJobRequests = '/partner/job-requests';
  static const String partnerProfile = '/partner/profile';
  static const String partnerServices = '/partner/services';
  static const String partnerSkills = '/partner/skills';
  static const String partnerServiceArea = '/partner/service-area';
  static const String partnerAvailability = '/partner/availability';
  static const String partnerBlackoutDates = '/partner/blackout-dates';
  static const String partnerEarnings = '/partner/earnings';
  static const String partnerEarningsSummary = '/partner/earnings/summary';
  static const String partnerWallet = '/partner/wallet';
  static const String partnerTransactions = '/partner/transactions';
  static const String partnerNotifications = '/partner/notifications';
  static const String partnerSafetySos = '/partner/safety/sos';
  static const String partnerOnboarding = '/partner/onboarding';
  static String partnerOnboardingComplete(int step) =>
      '/partner/onboarding/steps/$step/complete';
}
