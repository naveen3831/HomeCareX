import 'dart:async';
import 'package:flutter/material.dart';
import '../../providers/address_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/booking_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/partner_provider.dart';
import '../../providers/referral_provider.dart';
import '../../providers/review_provider.dart';
import '../../providers/support_provider.dart';
import '../../providers/wallet_provider.dart';
import '../../screens/bookings/active_bookings_screen.dart';
import '../../screens/notifications/notifications_screen.dart';
import '../../screens/support/my_tickets_screen.dart';
import 'api_service.dart';
import 'push_notification_service.dart';
import 'socket_service.dart';
import 'storage_service.dart';

/// Coordinates real-time Socket.IO event dispatch, catch-up syncs on
/// reconnect, session hydration on login, and complete user-state cleanup on logout.
class RealtimeSyncCoordinator {
  final AuthProvider auth;
  final BookingProvider bookings;
  final NotificationProvider notifications;
  final AddressProvider addresses;
  final WalletProvider wallet;
  final SupportProvider support;
  final ReviewProvider reviews;
  final ReferralProvider referrals;
  final PartnerProvider partner;
  final RealtimeSocketService socketService;
  final PushNotificationService pushService;

  StreamSubscription<RealtimeEvent>? _subscription;
  late bool _wasAuthenticated;
  late bool _wasPartner;
  String? _lastUserId;
  bool _disposed = false;
  Future<void>? _syncFuture;

  RealtimeSyncCoordinator({
    required this.auth,
    required this.bookings,
    required this.notifications,
    required this.addresses,
    required this.wallet,
    required this.support,
    required this.reviews,
    required this.referrals,
    required this.partner,
    RealtimeSocketService? socketService,
    PushNotificationService? pushService,
  })  : socketService = socketService ?? RealtimeSocketService.instance,
        pushService = pushService ?? PushNotificationService.instance {
    _wasAuthenticated = auth.isAuthenticated;
    _wasPartner = auth.isPartner;
    _lastUserId = auth.user?.id;
    auth.addListener(_onAuthChanged);
    _subscription = this.socketService.events.listen(_onRealtimeEvent);
    this.pushService.onForegroundMessage = handlePushForegroundMessage;
    this.pushService.onNotificationTap = handlePushNotificationTap;
    if (auth.isAuthenticated) {
      this.pushService.flushPendingTap();
    }
    unawaited(_syncInitialSession());
  }

  Future<void> _syncInitialSession() async {
    await auth.ensureInitialized();
    if (_disposed) return;
    await _connectAndHydrate();
  }

  void _onAuthChanged() {
    if (_disposed) return;
    final nowAuth = auth.isAuthenticated;
    final nowPartner = auth.isPartner;
    final nowUserId = auth.user?.id;

    if (_wasAuthenticated && !nowAuth) {
      socketService.disconnect();
      resetUserProviders();
    } else if (nowAuth &&
        (nowUserId != _lastUserId ||
            !_wasAuthenticated ||
            nowPartner != _wasPartner)) {
      unawaited(_connectAndHydrate());
    }

    _wasAuthenticated = nowAuth;
    _wasPartner = nowPartner;
    _lastUserId = nowUserId;
  }

  Future<void> _connectAndHydrate() {
    final inFlight = _syncFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      try {
        final token = await StorageService.getToken();
        final isLoggedOut = await StorageService.isLoggedOut();
        if (_disposed || isLoggedOut || token == null || token.trim().isEmpty) {
          return;
        }
        await socketService.connect(token: token);
        if (!_disposed && auth.isAuthenticated) {
          unawaited(pushService.syncTokenWithBackend());
          await hydrateForCurrentRole();
          if (!_disposed && auth.isAuthenticated) {
            pushService.flushPendingTap();
          }
        }
      } finally {
        _syncFuture = null;
      }
    }();
    _syncFuture = future;
    return future;
  }

  Future<void> hydrateForCurrentRole() async {
    await auth.ensureInitialized();
    if (_disposed || !auth.isAuthenticated) return;

    final token = await StorageService.getToken();
    final isLoggedOut = await StorageService.isLoggedOut();
    if (_disposed || isLoggedOut || token == null || token.trim().isEmpty) {
      return;
    }

    final tokenRole = ApiService.getTokenRole(token);
    if (tokenRole != null && (tokenRole.toLowerCase() == 'partner') != auth.isPartner) {
      return;
    }

    if (auth.isPartner) {
      if (partner.onboardingApproved != true) {
        final approved = await partner.checkOnboardingApproved();
        if (_disposed || !approved) return;
      }
      await partner.fetchDashboardData(
        silent: true,
        isAuthenticated: auth.isAuthenticated,
      );
      return;
    }

    await Future.wait([
      bookings.fetchBookings(silent: true),
      notifications.fetchNotifications(silent: true),
      addresses.fetchAddresses(silent: true),
      wallet.fetchWallet(silent: true),
      wallet.fetchPayments(silent: true),
      support.fetchTickets(silent: true),
      reviews.fetchReviews(silent: true),
      referrals.fetchReferrals(silent: true),
    ]);
  }

  void _onRealtimeEvent(RealtimeEvent event) {
    if (_disposed) return;
    switch (event.name) {
      case 'socket:connected':
        if (_syncFuture == null) {
          unawaited(hydrateForCurrentRole());
        }
        break;
      case 'notification:new':
        if (auth.isPartner) {
          partner.applyRealtimeNotification(event.payload);
        } else {
          unawaited(notifications.applyRealtimeNotification(event.payload));
        }
        break;
      case 'booking:updated':
      case 'booking:extra_charge':
        if (auth.isPartner) {
          partner.applyRealtimeJobsUpdate(event.payload);
        } else {
          bookings.applyRealtimeBookingUpdate(event.payload);
        }
        break;
      case 'tracking:snapshot':
      case 'tracking:status':
      case 'tracking:location':
        if (!auth.isPartner) {
          bookings.applyRealtimeTrackingEvent(event.name, event.payload);
        }
        break;
      case 'wallet:updated':
        if (auth.isPartner) {
          partner.applyRealtimeWalletUpdate(event.payload);
        } else {
          wallet.applyRealtimeWalletUpdate(event.payload);
        }
        break;
      case 'partner:jobs_updated':
        partner.applyRealtimeJobsUpdate(event.payload);
        break;
      case 'ticket:updated':
        if (!auth.isPartner) {
          support.applyRealtimeTicketUpdate(event.payload);
        }
        break;
      case 'ticket:message':
        if (!auth.isPartner) {
          support.applyRealtimeTicketMessage(event.payload);
        }
        break;
      case 'review:updated':
        if (!auth.isPartner) {
          reviews.applyRealtimeReviewUpdate(event.payload);
        }
        break;
      default:
        debugPrint('[RealtimeSyncCoordinator] Ignored event: ${event.name}');
    }
  }

  /// Applies an incoming FCM push payload to notification/partner/domain providers.
  Future<void> handlePushForegroundMessage(Map<String, dynamic> payload) async {
    if (_disposed || !auth.isAuthenticated) return;

    if (auth.isPartner) {
      partner.applyRealtimeNotification(payload);
    } else {
      await notifications.applyRealtimeNotification(payload);
    }

    final destination = PushNotificationService.resolveDestinationFromPayload(
      payload,
      isPartner: auth.isPartner,
    );
    if (destination == 'booking') {
      if (auth.isPartner) {
        unawaited(partner.fetchDashboardData(silent: true));
      } else {
        unawaited(bookings.fetchBookings(silent: true));
      }
    } else if (destination == 'tickets' && !auth.isPartner) {
      unawaited(support.fetchTickets(silent: true));
    }
  }

  /// Refreshes notifications and opens the matching screen when a user taps a push banner.
  Future<void> handlePushNotificationTap(Map<String, dynamic> payload) async {
    if (_disposed || !auth.isAuthenticated) return;
    await handlePushForegroundMessage(payload);

    final nav = pushService.navigatorKey?.currentState;
    if (nav == null) return;

    final destination = PushNotificationService.resolveDestinationFromPayload(
      payload,
      isPartner: auth.isPartner,
    );

    switch (destination) {
      case 'partner_dashboard':
        nav.popUntil((route) => route.isFirst);
        break;
      case 'tickets':
        unawaited(
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => const MyTicketsScreen(initialTab: 1),
            ),
          ),
        );
        break;
      case 'booking':
        unawaited(
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => const ActiveBookingsScreen(autoFetch: true),
            ),
          ),
        );
        break;
      case 'notifications':
      default:
        unawaited(
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => const NotificationsScreen(),
            ),
          ),
        );
        break;
    }
  }

  void resetUserProviders() {
    bookings.reset();
    notifications.reset();
    addresses.reset();
    wallet.reset();
    support.reset();
    reviews.reset();
    referrals.reset();
    partner.reset();
  }

  void dispose() {
    _disposed = true;
    auth.removeListener(_onAuthChanged);
    _subscription?.cancel();
    if (pushService.onForegroundMessage == handlePushForegroundMessage) {
      pushService.onForegroundMessage = null;
    }
    if (pushService.onNotificationTap == handlePushNotificationTap) {
      pushService.onNotificationTap = null;
    }
  }
}
