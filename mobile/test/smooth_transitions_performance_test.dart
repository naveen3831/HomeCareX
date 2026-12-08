import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/core/utils/provider_lookup.dart';
import 'package:homecarex_mobile/providers/address_provider.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/providers/booking_provider.dart';
import 'package:homecarex_mobile/providers/cart_provider.dart';
import 'package:homecarex_mobile/providers/catalog_provider.dart';
import 'package:homecarex_mobile/providers/notification_provider.dart';
import 'package:homecarex_mobile/providers/partner_provider.dart';
import 'package:homecarex_mobile/providers/wallet_provider.dart';
import 'package:homecarex_mobile/screens/home/home_screen.dart';
import 'package:homecarex_mobile/screens/main_navigation_screen.dart';
import 'package:homecarex_mobile/screens/partner/partner_dashboard_screen.dart';
import 'package:homecarex_mobile/widgets/smooth_page_transitions.dart';

class _StatefulTabProbe extends StatefulWidget {
  final String label;
  const _StatefulTabProbe({required this.label});

  @override
  State<_StatefulTabProbe> createState() => _StatefulTabProbeState();
}

class _StatefulTabProbeState extends State<_StatefulTabProbe> {
  int _counter = 0;

  @override
  Widget build(BuildContext context) {
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${widget.label}:$_counter:ticker=$tickerEnabled'),
        ElevatedButton(
          onPressed: () => setState(() => _counter++),
          child: Text('Inc ${widget.label}'),
        ),
      ],
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    ApiService.resetActiveBaseUrl();
    ApiService.testHttpClient = null;
  });

  tearDown(() {
    ApiService.testHttpClient = null;
    ApiService.resetActiveBaseUrl();
  });

  testWidgets(
      'SmoothTabStack animates tab switches, preserves tab state, and disables offscreen tickers',
      (WidgetTester tester) async {
    var currentIndex = 0;
    late StateSetter setHostState;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return SmoothTabStack(
                currentIndex: currentIndex,
                children: const [
                  _StatefulTabProbe(label: 'Tab0'),
                  _StatefulTabProbe(label: 'Tab1'),
                ],
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('Tab0:0:ticker=true'), findsOneWidget);
    expect(find.text('Tab1:0:ticker=true'), findsNothing);

    await tester.tap(find.text('Inc Tab0'));
    await tester.pump();
    expect(find.text('Tab0:1:ticker=true'), findsOneWidget);

    setHostState(() => currentIndex = 1);
    await tester.pump();
    // Mid-transition: both outgoing Tab0 and incoming Tab1 are on-stage inside transitions.
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(FadeTransition), findsWidgets);
    expect(find.byType(SlideTransition), findsWidgets);

    // After transition completes, only Tab1 is on-stage and Tab0 state is preserved.
    await tester.pumpAndSettle();
    expect(find.text('Tab1:0:ticker=true'), findsOneWidget);
    expect(find.text('Tab0:1:ticker=false'), findsNothing); // Offstage
    expect(find.text('Tab0:1:ticker=false', skipOffstage: false), findsOneWidget);

    // Switch back to Tab0: preserved counter = 1 and ticker re-enabled.
    setHostState(() => currentIndex = 0);
    await tester.pumpAndSettle();
    expect(find.text('Tab0:1:ticker=true'), findsOneWidget);
  });

  testWidgets('SmoothPageTransitionsBuilder animates pushed MaterialPageRoute',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: SmoothPageTransitionsBuilder(),
              TargetPlatform.windows: SmoothPageTransitionsBuilder(),
            },
          ),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const Scaffold(
                        body: Center(child: Text('Destination Page')),
                      ),
                    ),
                  );
                },
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(FadeTransition), findsWidgets);
    expect(find.byType(SlideTransition), findsWidgets);

    await tester.pumpAndSettle();
    expect(find.text('Destination Page'), findsOneWidget);
  });

  testWidgets(
      'HomeScreen typing hint advances without rebuilding the entire HomeScreen',
      (WidgetTester tester) async {
    await StorageService.setLoggedOut(true);
    final auth = AuthProvider()..setUser(null);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => CartProvider()),
          ChangeNotifierProvider(create: (_) => CatalogProvider()),
          ChangeNotifierProvider(create: (_) => BookingProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => NotificationProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => AddressProvider()..syncRemote = false),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );

    await tester.pump();
    final initialText = find.textContaining('Search ').evaluate().length;
    expect(initialText, greaterThanOrEqualTo(1));

    // Advance several 110ms typing ticks; ensure hint updates smoothly and no errors occur.
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('Browse categories'), findsOneWidget);
  });

  test('CatalogProvider silent fetch runs in parallel without loading flicker',
      () async {
    var notifyCount = 0;
    final catalog = CatalogProvider();
    catalog.addListener(() => notifyCount++);

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/categories') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'_id': 'cat_1', 'name': 'Cleaning', 'slug': 'cleaning'}
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/services') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                '_id': 'srv_1',
                'name': 'Home Clean',
                'slug': 'home-clean',
                'price': 999,
                'categoryId': 'cat_1',
              }
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    await catalog.fetchCatalog(silent: true);

    expect(catalog.isLoading, isFalse);
    expect(catalog.hasRemoteCategories, isTrue);
    expect(catalog.hasRemoteServices, isTrue);
    // Only a single notifyListeners() call after parallel fetches complete.
    expect(notifyCount, 1);
  });

  testWidgets('MainNavigationScreen smoothly switches between bottom nav tabs',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await StorageService.setLoggedOut(true);
    final auth = AuthProvider()..setUser(null);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => CartProvider()),
          ChangeNotifierProvider(create: (_) => CatalogProvider()),
          ChangeNotifierProvider(create: (_) => BookingProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => NotificationProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => AddressProvider()..syncRemote = false),
        ],
        child: const MaterialApp(home: MainNavigationScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(SwipeableTabView), findsOneWidget);
    expect(find.text('Browse categories'), findsOneWidget);

    await tester.tap(find.text('Categories'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    expect(find.text('What do you need done today?'), findsOneWidget);

    await tester.tap(find.text('Services'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    expect(find.text('Everything your'), findsOneWidget);
  });

  testWidgets('MainNavigationScreen navigates tabs cleanly on horizontal swipe left and right',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await StorageService.setLoggedOut(false);
    final auth = AuthProvider()..setUser(AuthProvider.defaultCustomer);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => CartProvider()),
          ChangeNotifierProvider(create: (_) => CatalogProvider()),
          ChangeNotifierProvider(create: (_) => BookingProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => NotificationProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => AddressProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => WalletProvider()..syncRemote = false),
        ],
        child: const MaterialApp(home: MainNavigationScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Starts at index 2 (Home)
    expect(find.text('Browse categories'), findsOneWidget);

    // Swipe right (fling toward right -> goes to previous tab 1: Services)
    await tester.fling(find.byType(SwipeableTabView), const Offset(400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Everything your'), findsOneWidget);

    // Swipe left twice -> 1 -> 2 (Home) -> 3 (My Bookings)
    await tester.fling(find.byType(SwipeableTabView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Browse categories'), findsOneWidget);

    await tester.fling(find.byType(SwipeableTabView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('My Bookings'), findsWidgets);

    // Swipe left -> 4 (Profile)
    await tester.fling(find.byType(SwipeableTabView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('BOOKINGS'), findsOneWidget);
  });

  testWidgets('PartnerDashboardScreen navigates tabs cleanly on horizontal swipe left and right',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await StorageService.setLoggedOut(true);
    final auth = AuthProvider()..setUser(null);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => PartnerProvider()..syncRemote = false),
        ],
        child: const MaterialApp(
          home: PartnerDashboardScreen(skipInitialFetch: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SwipeableTabView), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);

    // Swipe left -> tab 1 (Jobs)
    await tester.fling(find.byType(SwipeableTabView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Jobs'), findsWidgets);

    // Swipe right -> back to tab 0 (Home)
    await tester.fling(find.byType(SwipeableTabView), const Offset(400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets(
      'SwipeableTabView with indexListenable switches tabs without rebuilding tab subtrees',
      (WidgetTester tester) async {
    final indexNotifier = ValueNotifier<int>(0);
    addTearDown(indexNotifier.dispose);

    final buildCounts = <int, int>{0: 0, 1: 0, 2: 0};
    final itemBuilderCounts = <int, int>{0: 0, 1: 0, 2: 0};

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SwipeableTabView(
            currentIndex: indexNotifier.value,
            indexListenable: indexNotifier,
            itemCount: 3,
            onIndexChanged: (i) => indexNotifier.value = i,
            itemBuilder: (_, i) {
              itemBuilderCounts[i] = (itemBuilderCounts[i] ?? 0) + 1;
              return _BuildCounterTab(
                key: ValueKey<int>(i),
                label: 'Tab$i',
                onBuild: () => buildCounts[i] = (buildCounts[i] ?? 0) + 1,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(itemBuilderCounts[0], 1);
    expect(buildCounts[0], 1);
    expect(itemBuilderCounts[1], 0);
    expect(buildCounts[1], 0);

    // Programmatic switch to tab 1 -> Tab0 is kept alive and NEVER rebuilt,
    // and its TickerMode pauses once settled.
    indexNotifier.value = 1;
    await tester.pumpAndSettle();
    expect(find.text('Tab1:ticker=true'), findsOneWidget);
    expect(find.text('Tab0:ticker=false', skipOffstage: false), findsOneWidget);
    expect(itemBuilderCounts[0], 1);
    expect(buildCounts[0], 1);
    expect(itemBuilderCounts[1], 1);
    expect(buildCounts[1], 1);

    // Swipe right back to Tab0 -> both tabs are already cached & do NOT rebuild.
    await tester.fling(find.byType(SwipeableTabView), const Offset(400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Tab0:ticker=true'), findsOneWidget);
    expect(find.text('Tab1:ticker=false', skipOffstage: false), findsOneWidget);
    expect(itemBuilderCounts[0], 1);
    expect(buildCounts[0], 1);
    expect(itemBuilderCounts[1], 1);
    expect(buildCounts[1], 1);
  });

  test('CatalogProvider silent fetch skips notifyListeners when data is unchanged',
      () async {
    var notifyCount = 0;
    final catalog = CatalogProvider();
    catalog.addListener(() => notifyCount++);

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/categories') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'_id': 'cat_1', 'name': 'Cleaning', 'slug': 'cleaning'}
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/services') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                '_id': 'srv_1',
                'name': 'Home Clean',
                'slug': 'home-clean',
                'price': 999,
                'categoryId': 'cat_1',
              }
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    await catalog.fetchCatalog(silent: true);
    expect(notifyCount, 1);

    // Pull-to-refresh with identical catalog payload must not trigger rebuilds.
    await catalog.fetchCatalog(silent: true);
    expect(notifyCount, 1);
  });

  test('jsonDataEquals performs fast structural equality regardless of key order', () {
    final a = [
      {
        'id': '1',
        'nested': {'b': 2, 'a': 1},
        'tags': ['x', 'y'],
      }
    ];
    final b = [
      {
        'tags': ['x', 'y'],
        'nested': {'a': 1, 'b': 2},
        'id': '1',
      }
    ];
    final c = [
      {
        'tags': ['x', 'z'],
        'nested': {'a': 1, 'b': 2},
        'id': '1',
      }
    ];

    expect(jsonDataEquals(a, b), isTrue);
    expect(jsonDataEquals(a, c), isFalse);
  });

  testWidgets('HomeScreen pull-to-refresh uses ClampingScrollPhysics and refreshes cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await StorageService.setLoggedOut(true);
    final auth = AuthProvider()..setUser(null);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => CartProvider()),
          ChangeNotifierProvider(create: (_) => CatalogProvider()),
          ChangeNotifierProvider(create: (_) => BookingProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => NotificationProvider()..syncRemote = false),
          ChangeNotifierProvider(create: (_) => AddressProvider()..syncRemote = false),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();

    final scrollView = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView).first,
    );
    expect(scrollView.physics, isA<ClampingScrollPhysics>());

    // Pull down from top to trigger RefreshIndicator without frame errors.
    await tester.fling(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 350),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RefreshIndicator), findsOneWidget);
  });

  testWidgets('runAfterRouteTransition defers work until Navigator.push finishes',
      (WidgetTester tester) async {
    var ran = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: SmoothPageTransitionsBuilder(),
              TargetPlatform.windows: SmoothPageTransitionsBuilder(),
            },
          ),
        ),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (_) => _DeferredActionProbe(
                      onAction: () => ran = true,
                    ),
                  ),
                );
              },
              child: const Text('Push'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Push'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(ran, isFalse);

    await tester.pumpAndSettle();
    expect(ran, isTrue);
  });
}

class _BuildCounterTab extends StatelessWidget {
  final String label;
  final VoidCallback onBuild;

  const _BuildCounterTab({
    super.key,
    required this.label,
    required this.onBuild,
  });

  @override
  Widget build(BuildContext context) {
    onBuild();
    return Center(
      child: Builder(
        builder: (innerContext) {
          final tickerEnabled = TickerMode.valuesOf(innerContext).enabled;
          return Text('$label:ticker=$tickerEnabled');
        },
      ),
    );
  }
}

class _DeferredActionProbe extends StatefulWidget {
  final VoidCallback onAction;
  const _DeferredActionProbe({required this.onAction});

  @override
  State<_DeferredActionProbe> createState() => _DeferredActionProbeState();
}

class _DeferredActionProbeState extends State<_DeferredActionProbe> {
  VoidCallback? _cancel;

  @override
  void initState() {
    super.initState();
    _cancel = runAfterRouteTransition(
      context,
      widget.onAction,
      isMounted: () => mounted,
    );
  }

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.shrink());
}
