import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/models/booking_model.dart';
import 'package:homecarex_mobile/core/models/user_model.dart';
import 'package:homecarex_mobile/core/services/realtime_sync_coordinator.dart';
import 'package:homecarex_mobile/core/services/socket_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/address_provider.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/providers/booking_provider.dart';
import 'package:homecarex_mobile/providers/notification_provider.dart';
import 'package:homecarex_mobile/providers/partner_provider.dart';
import 'package:homecarex_mobile/providers/referral_provider.dart';
import 'package:homecarex_mobile/providers/review_provider.dart';
import 'package:homecarex_mobile/providers/support_provider.dart';
import 'package:homecarex_mobile/providers/wallet_provider.dart';
import 'package:homecarex_mobile/screens/bookings/active_bookings_screen.dart';
import 'package:homecarex_mobile/screens/profile/profile_screen.dart';
import 'package:homecarex_mobile/screens/wallet/wallet_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    RealtimeSocketService.instance.enableLiveSocket = false;
  });

  tearDown(() {
    RealtimeSocketService.instance.disconnect();
    RealtimeSocketService.instance.enableLiveSocket = true;
  });

  test('RealtimeSyncCoordinator updates providers live and resets them cleanly on logout', () async {
    await StorageService.setLoggedOut(false);
    final auth = AuthProvider()
      ..setUser(UserModel(
        id: 'cust-1',
        name: 'Test Customer',
        email: 'cust@example.com',
        phone: '9876543210',
        role: 'customer',
      ));
    final bookings = BookingProvider()..syncRemote = false;
    final notifications = NotificationProvider()..syncRemote = false;
    final addresses = AddressProvider()..syncRemote = false;
    final wallet = WalletProvider()..syncRemote = false;
    final support = SupportProvider()..syncRemote = false;
    final reviews = ReviewProvider()..syncRemote = false;
    final referrals = ReferralProvider()..syncRemote = false;
    final partner = PartnerProvider()..syncRemote = false;

    final coordinator = RealtimeSyncCoordinator(
      auth: auth,
      bookings: bookings,
      notifications: notifications,
      addresses: addresses,
      wallet: wallet,
      support: support,
      reviews: reviews,
      referrals: referrals,
      partner: partner,
    );
    addTearDown(coordinator.dispose);

    bookings.upsertBookingLocally(BookingModel(
      id: 'b-1',
      serviceTitle: 'AC Service',
      amount: 599,
      status: 'confirmed',
      scheduledAt: DateTime(2026, 12, 10),
      address: 'Hyderabad',
    ));

    // Push socket events without manual refresh.
    RealtimeSocketService.instance.debugEmitEvent('booking:updated', {
      'bookingId': 'b-1',
      'status': 'en_route',
      'partnerName': 'Ravi Kumar',
    });
    RealtimeSocketService.instance.debugEmitEvent('wallet:updated', {
      'balance': 850.0,
      'transaction': {
        'id': 'tx-1',
        'type': 'refund_credit',
        'amount': 250.0,
        'description': 'Refund credited',
      },
    });
    RealtimeSocketService.instance.debugEmitEvent('notification:new', {
      'id': 'notif-live-1',
      'type': 'booking.en_route',
      'title': 'Partner on the way',
      'message': 'Ravi is heading to your address',
    });
    RealtimeSocketService.instance.debugEmitEvent('ticket:updated', {
      'ticketId': 't-1',
      'status': 'resolved',
    });

    await Future<void>.delayed(Duration.zero);

    expect(bookings.bookings.first.status, 'en_route');
    expect(bookings.bookings.first.partnerName, 'Ravi Kumar');
    expect(wallet.balance, 850.0);
    expect(wallet.transactions.length, 1);
    expect(notifications.notifications.first.id, 'notif-live-1');

    // Logout wipes all user-scoped state so next login sees zero stale data.
    await auth.logout(revokeOnServer: false);
    expect(bookings.bookings, isEmpty);
    expect(wallet.balance, 0.0);
    expect(wallet.transactions, isEmpty);
    expect(notifications.notifications, isEmpty);
  });

  testWidgets('ProfileScreen, WalletScreen, and ActiveBookingsScreen react to socket updates immediately',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await StorageService.setLoggedOut(false);
    final auth = AuthProvider()
      ..setUser(UserModel(
        id: 'cust-ui-1',
        name: 'Asha Rao',
        email: 'asha@example.com',
        phone: '9876543210',
        role: 'customer',
      ));
    final bookings = BookingProvider()..syncRemote = false;
    final notifications = NotificationProvider()..syncRemote = false;
    final addresses = AddressProvider()..syncRemote = false;
    final wallet = WalletProvider()..syncRemote = false;
    final support = SupportProvider()..syncRemote = false;
    final reviews = ReviewProvider()..syncRemote = false;
    final referrals = ReferralProvider()..syncRemote = false;
    final partner = PartnerProvider()..syncRemote = false;

    final coordinator = RealtimeSyncCoordinator(
      auth: auth,
      bookings: bookings,
      notifications: notifications,
      addresses: addresses,
      wallet: wallet,
      support: support,
      reviews: reviews,
      referrals: referrals,
      partner: partner,
    );
    addTearDown(coordinator.dispose);

    bookings.upsertBookingLocally(BookingModel(
      id: 'bk-live-1',
      serviceTitle: 'Deep Home Cleaning',
      amount: 1499,
      status: 'confirmed',
      scheduledAt: DateTime(2026, 12, 12),
      address: 'Hitech City',
    ));

    Widget wrapWithProviders(Widget home) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<BookingProvider>.value(value: bookings),
          ChangeNotifierProvider<NotificationProvider>.value(value: notifications),
          ChangeNotifierProvider<AddressProvider>.value(value: addresses),
          ChangeNotifierProvider<WalletProvider>.value(value: wallet),
          ChangeNotifierProvider<SupportProvider>.value(value: support),
          ChangeNotifierProvider<ReviewProvider>.value(value: reviews),
          ChangeNotifierProvider<ReferralProvider>.value(value: referrals),
          ChangeNotifierProvider<PartnerProvider>.value(value: partner),
        ],
        child: MaterialApp(home: home),
      );
    }

    // 1. ProfileScreen displays live active booking count & live wallet balance badge
    await tester.pumpWidget(wrapWithProviders(const ProfileScreen()));
    await tester.pumpAndSettle();

    expect(find.text('1 live'), findsOneWidget);
    expect(find.text('₹0'), findsOneWidget);

    RealtimeSocketService.instance.debugEmitEvent('wallet:updated', {'balance': 950});
    bookings.upsertBookingLocally(BookingModel(
      id: 'bk-live-2',
      serviceTitle: 'Plumbing Fix',
      amount: 499,
      status: 'assigned',
      scheduledAt: DateTime(2026, 12, 13),
      address: 'Hitech City',
    ));
    await tester.pumpAndSettle();

    expect(find.text('2 live'), findsOneWidget);
    expect(find.text('₹950'), findsOneWidget);

    // 2. WalletScreen reflects live wallet topup/refund events without refresh
    await tester.pumpWidget(wrapWithProviders(const WalletScreen(autoFetch: false)));
    await tester.pumpAndSettle();
    expect(find.text('₹950.00'), findsOneWidget);

    RealtimeSocketService.instance.debugEmitEvent('wallet:updated', {'balance': 1250});
    await tester.pumpAndSettle();
    expect(find.text('₹1250.00'), findsOneWidget);

    // 3. ActiveBookingsScreen reflects live status changes via BookingProvider
    await tester.pumpWidget(wrapWithProviders(const ActiveBookingsScreen(autoFetch: false)));
    await tester.pumpAndSettle();
    expect(find.text('Confirmed'), findsWidgets);

    RealtimeSocketService.instance.debugEmitEvent('booking:updated', {
      'bookingId': 'bk-live-1',
      'status': 'en_route',
    });
    await tester.pumpAndSettle();
    expect(find.text('On the way'), findsWidgets);
  });
}
