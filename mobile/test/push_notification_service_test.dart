import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/models/user_model.dart';
import 'package:homecarex_mobile/core/services/push_notification_service.dart';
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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    RealtimeSocketService.instance.enableLiveSocket = false;
    PushNotificationService.instance.enablePush = false;
  });

  tearDown(() {
    RealtimeSocketService.instance.disconnect();
    RealtimeSocketService.instance.enableLiveSocket = true;
    PushNotificationService.instance.enablePush = true;
  });

  test('convertRemoteMessageToNotificationPayload maps backend FCM payload fields', () {
    final sentAt = DateTime.utc(2026, 12, 9, 10, 30, 0);
    final message = RemoteMessage(
      messageId: 'fcm-msg-1',
      sentTime: sentAt,
      notification: const RemoteNotification(
        title: 'Partner on the way',
        body: 'Arjun is heading to your address.',
      ),
      data: <String, dynamic>{
        'notificationId': 'notif-123',
        'type': 'booking.started',
        'bookingId': '6757f0000000000000000111',
        'link': '/customer/bookings/6757f0000000000000000111',
        'priority': 'normal',
        'role': 'customer',
        'stage': 'en_route',
      },
    );

    final payload = PushNotificationService.convertRemoteMessageToNotificationPayload(message);

    expect(payload['id'], 'notif-123');
    expect(payload['type'], 'booking.started');
    expect(payload['title'], 'Partner on the way');
    expect(payload['body'], 'Arjun is heading to your address.');
    expect(payload['read'], isFalse);
    expect(payload['createdAt'], sentAt.toIso8601String());

    final data = payload['data'] as Map<String, dynamic>;
    expect(data['bookingId'], '6757f0000000000000000111');
    expect(data['stage'], 'en_route');
    expect(data['link'], '/customer/bookings/6757f0000000000000000111');
    expect(data['priority'], 'normal');
    expect(data['role'], 'customer');
  });

  test('resolveDestinationFromPayload chooses role-appropriate screen destinations', () {
    expect(
      PushNotificationService.resolveDestinationFromPayload(
        {
          'type': 'booking.assigned',
          'data': {'bookingId': '6757f0000000000000000111'},
        },
        isPartner: true,
      ),
      'partner_dashboard',
    );

    expect(
      PushNotificationService.resolveDestinationFromPayload(
        {
          'type': 'ticket.reply',
          'data': {'ticketId': '6757f0000000000000000222'},
        },
        isPartner: false,
      ),
      'tickets',
    );

    expect(
      PushNotificationService.resolveDestinationFromPayload(
        {
          'type': 'booking.confirmed',
          'data': {'bookingId': '6757f0000000000000000333'},
        },
        isPartner: false,
      ),
      'booking',
    );

    expect(
      PushNotificationService.resolveDestinationFromPayload(
        {
          'type': 'system.announcement',
          'data': <String, dynamic>{},
        },
        isPartner: false,
      ),
      'notifications',
    );
  });

  test('StorageService persists, trims, and clears FCM device token', () async {
    expect(await StorageService.getFcmToken(), isNull);

    await StorageService.saveFcmToken('  fcm-token-abc  ');
    expect(await StorageService.getFcmToken(), 'fcm-token-abc');

    await StorageService.saveFcmToken(null);
    expect(await StorageService.getFcmToken(), isNull);
  });

  test('buildRegistrationBody matches strict backend push-token contract', () {
    final body = PushNotificationService.buildRegistrationBody(
      token: '  fcm-token-xyz-123  ',
      platform: 'android',
      deviceName: 'Android Mobile',
    );
    expect(body, {
      'token': 'fcm-token-xyz-123',
      'platform': 'android',
      'deviceName': 'Android Mobile',
    });
    expect(body.containsKey('appRole'), isFalse);
  });

  test('RealtimeSyncCoordinator applies foreground push messages to customer and partner providers',
      () async {
    await StorageService.setLoggedOut(false);
    final auth = AuthProvider()
      ..setUser(
        UserModel(
          id: 'cust-1',
          name: 'Customer One',
          email: 'cust1@example.com',
          phone: '9876543210',
          role: 'customer',
        ),
      );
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

    final initialCount = notifications.notifications.length;
    final initialUnread = notifications.unreadCount;

    await coordinator.handlePushForegroundMessage({
      'id': 'push-cust-1',
      'type': 'ticket.reply',
      'title': 'Support Reply',
      'body': 'We updated your refund request.',
      'data': {'ticketId': '6757f0000000000000000222', 'role': 'customer'},
    });

    expect(notifications.notifications.length, initialCount + 1);
    expect(notifications.notifications.first.id, 'push-cust-1');
    expect(notifications.unreadCount, initialUnread + 1);

    auth.setUser(
      UserModel(
        id: 'part-1',
        name: 'Partner One',
        email: 'part1@example.com',
        phone: '9876543211',
        role: 'partner',
      ),
    );

    await coordinator.handlePushForegroundMessage({
      'id': 'push-part-1',
      'type': 'partner.approved',
      'title': 'KYC Approved',
      'body': 'You can now go online and accept jobs.',
      'data': {'partnerId': 'part-1', 'role': 'partner'},
    });

    expect(partner.notifications.length, 1);
    expect(partner.notifications.first['id'], 'push-part-1');
    expect(partner.notifications.first['type'], 'partner.approved');
    expect(partner.notifications.first['read'], isNot(true));
  });

  testWidgets('RealtimeSyncCoordinator handles customer notification tap navigation safely',
      (tester) async {
    await StorageService.setLoggedOut(false);
    final navKey = GlobalKey<NavigatorState>();
    await PushNotificationService.instance.initialize(navigatorKey: navKey);

    final auth = AuthProvider()
      ..setUser(
        UserModel(
          id: 'cust-1',
          name: 'Customer One',
          email: 'cust1@example.com',
          phone: '9876543210',
          role: 'customer',
        ),
      );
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

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: bookings),
          ChangeNotifierProvider.value(value: notifications),
          ChangeNotifierProvider.value(value: addresses),
          ChangeNotifierProvider.value(value: wallet),
          ChangeNotifierProvider.value(value: support),
          ChangeNotifierProvider.value(value: reviews),
          ChangeNotifierProvider.value(value: referrals),
          ChangeNotifierProvider.value(value: partner),
        ],
        child: MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: Text('RootHome')),
        ),
      ),
    );

    final initialCount = notifications.notifications.length;
    await coordinator.handlePushNotificationTap({
      'id': 'push-tap-1',
      'type': 'system.announcement',
      'title': 'Service Update',
      'body': 'Tap to view inbox.',
      'data': <String, dynamic>{},
    });
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsWidgets);
    expect(notifications.notifications.length, initialCount + 1);
    expect(notifications.notifications.first.id, 'push-tap-1');
  });

  testWidgets('RealtimeSyncCoordinator defers cold-start tap until auth is ready',
      (tester) async {
    await StorageService.setLoggedOut(true);
    final navKey = GlobalKey<NavigatorState>();
    await PushNotificationService.instance.initialize(navigatorKey: navKey);
    PushNotificationService.instance.setPendingTapForTest({
      'id': 'push-cold-1',
      'type': 'system.announcement',
      'title': 'Cold Start Alert',
      'body': 'Opened from terminated state.',
      'data': <String, dynamic>{},
    });

    final auth = AuthProvider();
    expect(auth.isAuthenticated, isFalse);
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

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: bookings),
          ChangeNotifierProvider.value(value: notifications),
          ChangeNotifierProvider.value(value: addresses),
          ChangeNotifierProvider.value(value: wallet),
          ChangeNotifierProvider.value(value: support),
          ChangeNotifierProvider.value(value: reviews),
          ChangeNotifierProvider.value(value: referrals),
          ChangeNotifierProvider.value(value: partner),
        ],
        child: MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: Text('SplashPlaceholder')),
        ),
      ),
    );
    await tester.pump();

    // Still unauthenticated on splash: must stay on SplashPlaceholder and keep tap queued.
    expect(find.text('SplashPlaceholder'), findsOneWidget);
    expect(notifications.notifications.where((n) => n.id == 'push-cold-1'), isEmpty);

    // Simulate SplashScreen completing session restore.
    await StorageService.setLoggedOut(false);
    await StorageService.saveToken('header.payload.sig');
    auth.setUser(
      UserModel(
        id: 'cust-1',
        name: 'Customer One',
        email: 'cust1@example.com',
        phone: '9876543210',
        role: 'customer',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsWidgets);
    expect(notifications.notifications.first.id, 'push-cold-1');
  });
}
