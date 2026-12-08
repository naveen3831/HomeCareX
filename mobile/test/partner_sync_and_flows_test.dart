import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/constants/api_constants.dart';
import 'package:homecarex_mobile/core/models/user_model.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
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
import 'package:homecarex_mobile/screens/partner/partner_dashboard_screen.dart';
import 'package:homecarex_mobile/screens/partner/partner_service_area_screen.dart';
import 'package:homecarex_mobile/screens/partner/partner_services_screen.dart';

String _makeJwt({
  required String sub,
  required String role,
  Duration expiresIn = const Duration(minutes: 15),
}) {
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  final header = base64Url
      .encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'))
      .replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode('{"sub":"$sub","role":"$role","exp":$exp}'))
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

const _forbiddenCustomerPaths = <String>{
  '/api/v1/wallet',
  '/api/v1/payments',
  '/api/v1/bookings',
  '/api/v1/customer/notifications',
  '/api/v1/customer/profile',
  '/api/v1/addresses',
  '/api/v1/support/tickets',
  '/api/v1/reviews',
  '/api/v1/reviews/pending',
  '/api/v1/referrals',
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    ApiService.resetActiveBaseUrl();
    ApiService.testHttpClient = null;
    ApiService.onUnauthorized = null;
    ApiService.onNetworkError = null;
    ApiService.onSessionRefreshed = null;
    ApiConstants.clearCustomBaseUrl();
    RealtimeSocketService.instance.enableLiveSocket = false;
  });

  tearDown(() {
    RealtimeSocketService.instance.disconnect();
    RealtimeSocketService.instance.enableLiveSocket = true;
    ApiService.testHttpClient = null;
    ApiService.onUnauthorized = null;
    ApiService.onNetworkError = null;
    ApiService.onSessionRefreshed = null;
    ApiService.resetActiveBaseUrl();
    ApiConstants.clearCustomBaseUrl();
  });

  test('Cold-start partner session never hits customer endpoints and parses partner wallet/availability/blackouts', () async {
    final partnerToken = _makeJwt(sub: 'partner-user-1', role: 'partner');
    final partnerUser = UserModel(
      id: 'partner-user-1',
      name: 'Ramesh Kumar',
      email: 'ramesh@partner.com',
      phone: '9876543210',
      role: 'partner',
    );
    SharedPreferences.setMockInitialValues({
      'auth_token': partnerToken,
      'auth_user': jsonEncode(partnerUser.toJson()),
      'is_logged_out': false,
    });
    StorageService.clearCache();
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');

    final requestedPaths = <String>[];

    var mockWalletBalance = 1250;

    ApiService.testHttpClient = MockClient((request) async {
      final path = request.url.path;
      requestedPaths.add(path);
      if (_forbiddenCustomerPaths.contains(path)) {
        return http.Response(
          jsonEncode({'success': false, 'message': 'You do not have access to this resource'}),
          403,
        );
      }
      if (path == '/api/v1/partner/onboarding') {
        return http.Response(
          jsonEncode({'success': true, 'data': {'approved': true, 'stage': 'approved'}}),
          200,
        );
      }
      if (path == '/api/v1/partner/profile') {
        // Real backend /partner/profile omits `id` and `role`
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'name': 'Ramesh Kumar',
              'phone': '9876543210',
              'email': 'ramesh@partner.com',
              'kycStatus': 'approved',
              'isVerified': true,
              'joined': {
                'address': {'city': 'Hyderabad'},
                'skills': ['AC Servicing'],
              },
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/dashboard') {
        return http.Response(
          jsonEncode({'success': true, 'data': {'completedJobs': 4, 'earnings': {'today': 500}}}),
          200,
        );
      }
      if (path == '/api/v1/partner/wallet') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'currency': 'INR',
              'available': mockWalletBalance,
              'pending': 200,
              'recent': [],
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/availability') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'isOnline': true,
              'workingHours': [
                {'day': 'monday', 'start': '08:00', 'end': '17:00', 'off': false},
                {'day': 'sunday', 'start': '09:00', 'end': '18:00', 'off': false},
              ],
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/blackout-dates') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'_id': 'bo-1', 'date': '2026-12-25', 'reason': 'Holiday'},
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/service-area') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'baseLocation': {'lat': 17.4486, 'lng': 78.3908, 'label': 'Madhapur'},
              'cities': ['Hyderabad'],
              'areas': ['Hitech City'],
              'radiusKm': 15,
              'configured': true,
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/job-requests' ||
          path == '/api/v1/partner/jobs' ||
          path == '/api/v1/partner/notifications') {
        return http.Response(jsonEncode({'success': true, 'data': []}), 200);
      }
      if (path == '/api/v1/partner/earnings/summary') {
        return http.Response(jsonEncode({'success': true, 'data': {'today': 500, 'total': 3200}}), 200);
      }
      if (path == '/api/v1/partner/earnings') {
        return http.Response(jsonEncode({'success': true, 'data': {'items': [], 'totals': {}}}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
    });

    final auth = AuthProvider();
    final bookings = BookingProvider()..syncRemote = true;
    final notifications = NotificationProvider()..syncRemote = true;
    final addresses = AddressProvider()..syncRemote = true;
    final wallet = WalletProvider()..syncRemote = true;
    final support = SupportProvider()..syncRemote = true;
    final reviews = ReviewProvider()..syncRemote = true;
    final referrals = ReferralProvider()..syncRemote = true;
    final partner = PartnerProvider()..syncRemote = true;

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

    await auth.ensureInitialized();
    await coordinator.hydrateForCurrentRole();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Zero customer-only paths ever called
    for (final forbidden in _forbiddenCustomerPaths) {
      expect(requestedPaths, isNot(contains(forbidden)));
    }
    expect(requestedPaths, contains('/api/v1/partner/wallet'));
    expect(requestedPaths, contains('/api/v1/partner/blackout-dates'));
    expect(requestedPaths, contains('/api/v1/partner/service-area'));

    // Identity preserved after /partner/profile checkAuth
    expect(auth.isPartner, isTrue);
    expect(auth.user?.id, 'partner-user-1');

    // Partner data parsed accurately
    expect(partner.walletBalance, 1250.0);
    expect(partner.isOnline, isTrue);
    expect(partner.blackoutDates, contains('2026-12-25'));
    expect(partner.serviceAreaSummary, 'Madhapur (15 km)');
    expect(partner.workingHours.first['start'], '08:00');
    expect(partner.workingHours.first['end'], '17:00');
    expect(partner.workingHours.last['enabled'], isTrue); // sunday off: false

    // Live wallet:updated and booking:updated events for partner do NOT hit /wallet or /bookings
    requestedPaths.clear();
    mockWalletBalance = 1600;
    RealtimeSocketService.instance.debugEmitEvent('wallet:updated', {'available': 1600});
    RealtimeSocketService.instance.debugEmitEvent('booking:updated', {'bookingId': 'b1'});
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(partner.walletBalance, 1600.0);
    expect(requestedPaths, contains('/api/v1/partner/wallet'));
    expect(requestedPaths, isNot(contains('/api/v1/wallet')));
    expect(requestedPaths, isNot(contains('/api/v1/bookings')));
  });

  test('Unapproved partner skips gated dashboard APIs during startup hydration', () async {
    final partnerToken = _makeJwt(sub: 'partner-unapproved', role: 'partner');
    final partnerUser = UserModel(
      id: 'partner-unapproved',
      name: 'New Partner',
      email: 'new@partner.com',
      phone: '9876543211',
      role: 'partner',
    );
    SharedPreferences.setMockInitialValues({
      'auth_token': partnerToken,
      'auth_user': jsonEncode(partnerUser.toJson()),
      'is_logged_out': false,
    });
    StorageService.clearCache();
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');

    final requestedPaths = <String>[];
    ApiService.testHttpClient = MockClient((request) async {
      requestedPaths.add(request.url.path);
      if (request.url.path == '/api/v1/partner/onboarding') {
        return http.Response(
          jsonEncode({'success': true, 'data': {'approved': false, 'stage': 'training'}}),
          200,
        );
      }
      if (request.url.path == '/api/v1/partner/profile') {
        return http.Response(
          jsonEncode({'success': true, 'data': {'name': 'New Partner', 'phone': '9876543211'}}),
          200,
        );
      }
      return http.Response(
        jsonEncode({'success': false, 'message': 'Finish training first'}),
        403,
      );
    });

    final auth = AuthProvider();
    final coordinator = RealtimeSyncCoordinator(
      auth: auth,
      bookings: BookingProvider(),
      notifications: NotificationProvider(),
      addresses: AddressProvider(),
      wallet: WalletProvider(),
      support: SupportProvider(),
      reviews: ReviewProvider(),
      referrals: ReferralProvider(),
      partner: PartnerProvider(),
    );
    addTearDown(coordinator.dispose);

    await auth.ensureInitialized();
    await coordinator.hydrateForCurrentRole();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(requestedPaths, contains('/api/v1/partner/onboarding'));
    expect(requestedPaths, isNot(contains('/api/v1/partner/dashboard')));
    expect(requestedPaths, isNot(contains('/api/v1/partner/wallet')));
    expect(requestedPaths, isNot(contains('/api/v1/wallet')));
  });

  test('PartnerProvider sends strict availability workingHours and blackout dates (handling 204 DELETE)', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.saveToken(_makeJwt(sub: 'p-1', role: 'partner'));
    await StorageService.setLoggedOut(false);

    Map<String, dynamic>? sentAvailabilityBody;
    Map<String, dynamic>? sentBlackoutBody;
    var failNextAvailability = false;

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/partner/availability' && request.method == 'PATCH') {
        sentAvailabilityBody = jsonDecode(request.body) as Map<String, dynamic>;
        if (failNextAvailability) {
          return http.Response(jsonEncode({'success': false, 'message': 'Validation failed'}), 400);
        }
        return http.Response(
          jsonEncode({'success': true, 'data': {'workingHours': sentAvailabilityBody!['workingHours']}}),
          200,
        );
      }
      if (request.url.path == '/api/v1/partner/blackout-dates' && request.method == 'POST') {
        sentBlackoutBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'_id': 'bo-99', 'date': sentBlackoutBody!['date'], 'reason': sentBlackoutBody!['reason']},
          }),
          201,
        );
      }
      if (request.url.path == '/api/v1/partner/blackout-dates/bo-99' && request.method == 'DELETE') {
        return http.Response('', 204);
      }
      return http.Response('{}', 200);
    });

    final partner = PartnerProvider();
    final mondayWasEnabled = partner.workingHours.first['enabled'] == true;
    final err1 = await partner.toggleWorkingDay(0, isAuthenticated: true);
    expect(err1, isNull);
    expect(partner.workingHours.first['enabled'], !mondayWasEnabled);

    final days = sentAvailabilityBody!['workingHours'] as List;
    expect(days.length, 7);
    expect(days.first, {
      'day': 'monday',
      'start': '09:00',
      'end': '18:00',
      'off': mondayWasEnabled,
    });

    // Server error reverts optimistic toggle
    failNextAvailability = true;
    final err2 = await partner.toggleWorkingDay(0, isAuthenticated: true);
    expect(err2, 'Validation failed');
    expect(partner.workingHours.first['enabled'], !mondayWasEnabled);

    // Add blackout with reason & delete with 204 No Content
    final addErr = await partner.addBlackoutDate('2026-12-30', 'Family event', isAuthenticated: true);
    expect(addErr, isNull);
    expect(sentBlackoutBody, {'date': '2026-12-30', 'reason': 'Family event'});
    expect(partner.blackoutDates, contains('2026-12-30'));

    final delErr = await partner.removeBlackoutDate('2026-12-30', id: 'bo-99', isAuthenticated: true);
    expect(delErr, isNull);
    expect(partner.blackoutDates, isNot(contains('2026-12-30')));
  });

  testWidgets('PartnerServiceAreaScreen loads and saves via /partner/service-area', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.saveToken(_makeJwt(sub: 'p-area', role: 'partner'));
    await StorageService.setLoggedOut(false);

    Map<String, dynamic>? savedPayload;
    String? savedPath;

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/partner/service-area' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'baseLocation': {'lat': 17.4486, 'lng': 78.3908, 'label': 'Madhapur'},
              'cities': ['Hyderabad'],
              'areas': ['Jubilee Hills'],
              'radiusKm': 25,
            },
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/partner/service-area' && request.method == 'PATCH') {
        savedPath = request.url.path;
        savedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'success': true, 'data': savedPayload}), 200);
      }
      return http.Response(jsonEncode({'success': false, 'message': 'Unexpected route'}), 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => PartnerProvider()),
        ],
        child: const MaterialApp(
          home: PartnerServiceAreaScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Service area configured'), findsOneWidget);
    expect(find.text('3 of 3'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(find.text('Hyderabad'), findsOneWidget);

    await tester.tap(find.text('Save service area'));
    await tester.pumpAndSettle();

    expect(savedPath, '/api/v1/partner/service-area');
    expect(savedPayload, {
      'baseLocation': {'lat': 17.4486, 'lng': 78.3908, 'label': 'Madhapur'},
      'cities': ['Hyderabad'],
      'areas': ['Jubilee Hills'],
      'radiusKm': 25,
    });
  });

  testWidgets('PartnerServicesScreen loads approved MongoDB services and persists serviceIds', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.saveToken(_makeJwt(sub: 'p-svc', role: 'partner'));
    await StorageService.setLoggedOut(false);

    Map<String, dynamic>? patchedServicesBody;

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/partner/services' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'approved': [
                {
                  'id': '65f000000000000000000001',
                  'name': 'Custom Deep AC Tuneup',
                  'slug': 'custom-deep-ac-tuneup',
                  'categoryId': '65c000000000000000000001',
                  'icon': '',
                },
                {
                  'id': '65f000000000000000000002',
                  'name': 'Balcony Cleaning',
                  'slug': 'balcony-cleaning',
                  'categoryId': '65c000000000000000000002',
                  'icon': '',
                },
              ],
              'selectedIds': ['65f000000000000000000001'],
            },
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/categories' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'id': '65c000000000000000000001', 'name': 'Appliance Care'},
              {'id': '65c000000000000000000002', 'name': 'Home Cleaning'},
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/partner/skills') {
        return http.Response(jsonEncode({'success': true, 'data': {'approved': ['AC Pro'], 'requests': []}}), 200);
      }
      if (request.url.path == '/api/v1/partner/services' && request.method == 'PATCH') {
        patchedServicesBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
      }
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(
      const MaterialApp(home: PartnerServicesScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Custom Deep AC Tuneup'), findsOneWidget);
    expect(find.text('Balcony Cleaning'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(patchedServicesBody, {
      'serviceIds': ['65f000000000000000000001', '65f000000000000000000002'],
    });
  });

  testWidgets('PartnerDashboardScreen shows JobRequestDto area/price and collects cash payment on completed job', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    final partnerUser = UserModel(
      id: 'p-dash-1',
      name: 'Suresh',
      email: 'suresh@partner.com',
      phone: '9876543210',
      role: 'partner',
    );
    await StorageService.saveToken(_makeJwt(sub: 'p-dash-1', role: 'partner'));
    await StorageService.saveUser(partnerUser);
    await StorageService.setLoggedOut(false);

    Map<String, dynamic>? collectPaymentBody;

    ApiService.testHttpClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/partner/job-requests') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'id': 'req-1',
                'service': 'Bathroom Deep Cleaning',
                'area': 'Gachibowli',
                'price': 899,
                'scheduledAt': '2026-12-10T10:00:00.000Z',
                'expiresAt': null,
                'assignedByAdmin': true,
              },
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/jobs' && request.url.queryParameters['scope'] == 'completed') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'id': '65a000000000000000000001',
                'status': 'completed',
                'accepted': true,
                'service': {'name': 'AC Service'},
                'customerName': 'Anita S.',
                'address': 'Madhapur, Hyderabad',
                'scheduledAt': '2026-12-08T09:00:00.000Z',
                'partnerEarning': 499,
              },
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/jobs/65a000000000000000000001' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'id': '65a000000000000000000001',
              'status': 'completed',
              'accepted': true,
              'customer': {'name': 'Anita S.', 'phone': '******1234'},
              'service': {'name': 'AC Service', 'quantity': 1},
              'location': {'line1': 'Flat 201', 'area': 'Madhapur', 'city': 'Hyderabad'},
              'schedule': {'scheduledAt': '2026-12-08T09:00:00.000Z'},
              'price': {'total': 599, 'partnerEarning': 499},
              'payment': {'status': 'PENDING', 'amountDue': 599},
              'checklist': [],
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/jobs/65a000000000000000000001/collect-payment') {
        collectPaymentBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'id': '65a000000000000000000001',
              'status': 'completed',
              'payment': {'status': 'PAID', 'method': 'cash', 'amountDue': 599},
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/wallet') {
        return http.Response(jsonEncode({'success': true, 'data': {'available': 499}}), 200);
      }
      if (path == '/api/v1/partner/earnings/summary') {
        return http.Response(jsonEncode({'success': true, 'data': {'today': 499}}), 200);
      }
      if (path == '/api/v1/partner/earnings') {
        return http.Response(jsonEncode({'success': true, 'data': {'items': [], 'totals': {}}}), 200);
      }
      if (path == '/api/v1/partner/jobs' ||
          path == '/api/v1/partner/notifications' ||
          path == '/api/v1/partner/blackout-dates') {
        return http.Response(jsonEncode({'success': true, 'data': []}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
    });

    final auth = AuthProvider()..setUser(partnerUser);
    final partner = PartnerProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: partner),
        ],
        child: const MaterialApp(home: PartnerDashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // JobRequestDto area & price rendered cleanly
    expect(find.text('ASSIGNED TO YOU'), findsOneWidget);
    expect(find.text('Bathroom Deep Cleaning'), findsOneWidget);
    expect(find.textContaining('Gachibowli'), findsOneWidget);
    expect(find.text('₹899'), findsOneWidget);

    // Switch to Jobs -> Completed -> tap job -> Collect Cash
    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AC Service'));
    await tester.pumpAndSettle();

    expect(find.text('Payment Due: ₹599'), findsOneWidget);
    await tester.tap(find.text('Collect Cash'));
    await tester.pumpAndSettle();

    expect(collectPaymentBody, {'method': 'cash'});
  });

  test('PartnerProvider.toggleOnline and saveWorkingHours guard against stale availability fetches and rollback on error', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.saveToken(_makeJwt(sub: 'p-avail-1', role: 'partner'));
    await StorageService.setLoggedOut(false);

    var failNextPatch = false;
    var serverIsOnline = false;
    var slowGetStarted = false;
    final patchedPayloads = <Map<String, dynamic>>[];

    ApiService.testHttpClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/partner/availability' && request.method == 'GET') {
        if (slowGetStarted) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'isOnline': serverIsOnline,
              'workingHours': PartnerProvider.serializeWorkingHours(
                PartnerProvider.defaultWorkingHours(),
              ),
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/availability' && request.method == 'PATCH') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        patchedPayloads.add(body);
        if (failNextPatch) {
          return http.Response(
            jsonEncode({'success': false, 'message': 'Complete onboarding before going online'}),
            403,
          );
        }
        if (body.containsKey('isOnline')) {
          serverIsOnline = body['isOnline'] == true;
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'isOnline': serverIsOnline,
              if (body['workingHours'] != null) 'workingHours': body['workingHours'],
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/dashboard' ||
          path == '/api/v1/partner/profile' ||
          path == '/api/v1/partner/wallet' ||
          path == '/api/v1/partner/earnings/summary' ||
          path == '/api/v1/partner/earnings' ||
          path == '/api/v1/partner/service-area') {
        return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': []}), 200);
    });

    final partner = PartnerProvider();

    // Simulate an in-flight GET returning stale isOnline=false while partner toggles ON
    slowGetStarted = true;
    serverIsOnline = false;
    final fetchFuture = partner.fetchDashboardData(silent: true, isAuthenticated: true);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    final err1 = await partner.toggleOnline(true, isAuthenticated: true);
    expect(err1, isNull);
    expect(partner.isOnline, isTrue);

    await fetchFuture;
    // Stale GET response must NOT overwrite newly toggled online state
    expect(partner.isOnline, isTrue);
    expect(patchedPayloads.last, {'isOnline': true});

    // Server error rolls back online toggle
    failNextPatch = true;
    final err2 = await partner.toggleOnline(false, isAuthenticated: true);
    expect(err2, 'Complete onboarding before going online');
    expect(partner.isOnline, isTrue);

    // Invalid working hours (end <= start) rejected client-side cleanly
    final badHours = PartnerProvider.defaultWorkingHours();
    badHours[0]['start'] = '18:00';
    badHours[0]['end'] = '09:00';
    final invalidErr = await partner.saveWorkingHours(badHours, isAuthenticated: true);
    expect(invalidErr, contains('End time must be after start time'));

    // Valid working hours save succeeds
    failNextPatch = false;
    final validHours = PartnerProvider.defaultWorkingHours();
    validHours[0]['start'] = '10:00';
    validHours[0]['end'] = '19:30';
    validHours[4]['enabled'] = false;
    final saveErr = await partner.saveWorkingHours(validHours, isAuthenticated: true);
    expect(saveErr, isNull);
    expect(partner.workingHours[0]['start'], '10:00');
    expect(partner.workingHours[0]['end'], '19:30');
    expect(partner.workingHours[4]['enabled'], isFalse);
  });

  testWidgets('PartnerDashboardScreen toggles Online/Offline across Home and Availability and edits working hours with time pickers', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    final partnerUser = UserModel(
      id: 'p-dash-avail',
      name: 'jayanth',
      email: 'jayanth@partner.com',
      phone: '9876543210',
      role: 'partner',
    );
    await StorageService.saveToken(_makeJwt(sub: 'p-dash-avail', role: 'partner'));
    await StorageService.saveUser(partnerUser);
    await StorageService.setLoggedOut(false);

    var serverIsOnline = true;
    var serverWorkingHours = PartnerProvider.serializeWorkingHours(
      PartnerProvider.defaultWorkingHours()..[4]['enabled'] = false,
    );
    final patchBodies = <Map<String, dynamic>>[];

    ApiService.testHttpClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/partner/availability' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'isOnline': serverIsOnline,
              'workingHours': serverWorkingHours,
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/availability' && request.method == 'PATCH') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        patchBodies.add(body);
        if (body.containsKey('isOnline')) {
          serverIsOnline = body['isOnline'] == true;
        }
        if (body['workingHours'] is List) {
          serverWorkingHours = (body['workingHours'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'isOnline': serverIsOnline,
              'workingHours': serverWorkingHours,
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/partner/dashboard') {
        return http.Response(
          jsonEncode({'success': true, 'data': {'earnings': {}, 'performance': {}}}),
          200,
        );
      }
      if (path == '/api/v1/partner/profile' ||
          path == '/api/v1/partner/service-area' ||
          path == '/api/v1/partner/wallet' ||
          path == '/api/v1/partner/earnings/summary' ||
          path == '/api/v1/partner/earnings') {
        return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': []}), 200);
    });

    final auth = AuthProvider()..setUser(partnerUser);
    final partner = PartnerProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: partner),
        ],
        child: const MaterialApp(home: PartnerDashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Loaded initial state: Online
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Go online to receive new job requests.'), findsNothing);

    // Toggle Online -> Offline from Home top bar
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Go online to receive new job requests.'), findsOneWidget);
    expect(patchBodies.last, {'isOnline': false});
    expect(serverIsOnline, isFalse);

    // Switch to Availability tab -> reflects Offline status and Go Online button
    await tester.tap(find.text('Availability'));
    await tester.pumpAndSettle();
    expect(find.text('You are Offline'), findsOneWidget);
    expect(find.text('Go Online'), findsOneWidget);
    expect(find.text('45 hrs / week'), findsOneWidget);

    // Tap Go Online in Availability tab -> updates back to Online
    await tester.tap(find.text('Go Online'));
    await tester.pumpAndSettle();
    expect(find.text('You are Online'), findsOneWidget);
    expect(find.text('Go Offline'), findsOneWidget);
    expect(patchBodies.last, {'isOnline': true});
    expect(serverIsOnline, isTrue);

    // Verify Home top bar stays in sync when returning to Home and back
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    await tester.tap(find.text('Availability'));
    await tester.pumpAndSettle();

    // Open Change working hours editor sheet
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change working hours'));
    await tester.pumpAndSettle();

    expect(find.text('Choose your working days and start/end times.'), findsOneWidget);
    expect(find.text('Copy Monday to all'), findsOneWidget);
    expect(find.text('Save working hours'), findsOneWidget);

    // Toggle Friday switch ON (Friday is index 4 -> 5th Switch)
    await tester.tap(find.byType(Switch).at(4));
    await tester.pumpAndSettle();

    // Open Monday's "From" time picker and switch 9 -> 10 AM
    await tester.tap(find.text('From').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final timeFields = find.byType(TextFormField);
    await tester.enterText(timeFields.first, '10');
    await tester.enterText(timeFields.at(1), '00');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Apply Monday times to all enabled days and save
    await tester.tap(find.text('Copy Monday to all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save working hours'));
    await tester.pumpAndSettle();

    final lastHours = patchBodies.last['workingHours'] as List;
    expect(lastHours.length, 7);
    expect(lastHours[0], {'day': 'monday', 'start': '10:00', 'end': '18:00', 'off': false});
    expect(lastHours[4], {'day': 'friday', 'start': '10:00', 'end': '18:00', 'off': false});
    expect(find.text('48 hrs / week'), findsOneWidget);
    expect(find.text('10:00 AM – 06:00 PM'), findsWidgets);
  });
}
