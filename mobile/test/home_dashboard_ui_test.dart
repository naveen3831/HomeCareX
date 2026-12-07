import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/models/booking_model.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/address_provider.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/providers/booking_provider.dart';
import 'package:homecarex_mobile/providers/cart_provider.dart';
import 'package:homecarex_mobile/providers/catalog_provider.dart';
import 'package:homecarex_mobile/providers/notification_provider.dart';
import 'package:homecarex_mobile/screens/catalog/service_details_screen.dart';
import 'package:homecarex_mobile/screens/home/home_screen.dart';

Widget _buildHomeHarness({
  required AuthProvider authProvider,
  BookingProvider? bookingProvider,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: authProvider),
      ChangeNotifierProvider(create: (_) => CartProvider()),
      ChangeNotifierProvider(create: (_) => CatalogProvider()),
      ChangeNotifierProvider.value(
        value: bookingProvider ?? (BookingProvider()..syncRemote = false),
      ),
      ChangeNotifierProvider(create: (_) => NotificationProvider()),
      ChangeNotifierProvider(create: (_) => AddressProvider()),
    ],
    child: MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: const HomeScreen(),
    ),
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    await StorageService.setLoggedOut(false);
  });

  testWidgets(
    'Authenticated HomeScreen shows QuickActions 4-button card while guest hides it',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthProvider()..setUser(AuthProvider.defaultCustomer);
      await tester.pumpWidget(_buildHomeHarness(authProvider: auth));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Book again'), findsOneWidget);
      expect(find.text('Track order'), findsOneWidget);
      expect(find.text('Refer & earn'), findsOneWidget);
      expect(find.text('Get support'), findsOneWidget);

      await StorageService.setLoggedOut(true);
      auth.setUser(null);
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Welcome to HomeCareX'), findsOneWidget);
      expect(find.text('Book again'), findsNothing);
      expect(find.text('Track order'), findsNothing);
    },
  );

  testWidgets(
    'Authenticated HomeScreen shows Active Bookings card and 4-step stepper for en_route booking',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final activeBooking = BookingModel(
        id: 'BK-9012',
        serviceTitle: 'AC Service & Filter Cleaning',
        amount: 599,
        status: 'en_route',
        scheduledAt: DateTime.now().add(const Duration(hours: 2)),
        address: 'Flat 402, Madhapur, Hyderabad',
        partnerName: 'Ravi Kumar',
      );

      SharedPreferences.setMockInitialValues({
        'cached_bookings': jsonEncode([activeBooking.toJson()]),
      });
      StorageService.clearCache();

      final auth = AuthProvider()..setUser(AuthProvider.defaultCustomer);
      final bookingProvider = BookingProvider()..syncRemote = false;
      await bookingProvider.fetchBookings(silent: true);

      await tester.pumpWidget(
        _buildHomeHarness(
          authProvider: auth,
          bookingProvider: bookingProvider,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Active Bookings'), findsOneWidget);
      expect(find.text('View all'), findsAtLeastNWidgets(2));
      expect(find.text('Ravi Kumar is on the way'), findsOneWidget);
      expect(find.text('Assigned'), findsOneWidget);
      expect(find.text('En Route'), findsWidgets);
      expect(find.text('On Site'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Upcoming'), findsNothing);
    },
  );

  testWidgets(
    'Tapping a Services for you card navigates to ServiceDetailsScreen',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthProvider()..setUser(AuthProvider.defaultCustomer);
      await tester.pumpWidget(_buildHomeHarness(authProvider: auth));
      await tester.pump(const Duration(milliseconds: 250));

      final servicesHeader = find.text('Services for you');
      await tester.ensureVisible(servicesHeader);
      await tester.pumpAndSettle();

      final bookButton = find.text('Book').first;
      await tester.ensureVisible(bookButton);
      await tester.pumpAndSettle();

      await tester.tap(bookButton);
      await tester.pumpAndSettle();

      expect(find.byType(ServiceDetailsScreen), findsOneWidget);
    },
  );
}
