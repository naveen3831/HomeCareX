import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/constants/api_constants.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/screens/auth/login_screen.dart';
import 'package:homecarex_mobile/screens/offline/offline_sync_screens.dart';
import 'package:homecarex_mobile/screens/onboarding/onboarding_screen.dart';
import 'package:homecarex_mobile/screens/settings/server_connection_screen.dart';
import 'package:homecarex_mobile/screens/splash/splash_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'custom_api_base_url': '',
    });
    StorageService.clearCache();
    ApiConstants.clearCustomBaseUrl();
    ApiService.resetActiveBaseUrl();
    ApiService.testHttpClient = null;
    ApiService.onNetworkError = null;
  });

  tearDown(() {
    ApiService.testHttpClient = null;
    ApiService.onNetworkError = null;
    ApiService.resetActiveBaseUrl();
    ApiConstants.clearCustomBaseUrl();
  });

  testWidgets('ServerConnectionScreen applies preset and saves custom server URL',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: ServerConnectionScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backend Server'), findsOneWidget);
    expect(find.text('Test & Connect'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '192.168.1.50');
    await tester.pump();
    expect(find.text('API Base: http://192.168.1.50:5000/api/v1'), findsOneWidget);

    await tester.tap(find.text('Save URL'));
    await tester.pumpAndSettle();

    expect(ApiConstants.customBaseUrl, 'http://192.168.1.50:5000/api/v1');
    expect(
      await StorageService.getCustomBaseUrl(),
      'http://192.168.1.50:5000/api/v1',
    );
  });

  testWidgets('NoInternetConnectionScreen opens ServerConnectionScreen',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: NoInternetConnectionScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Configure Backend Server'), findsOneWidget);
    await tester.tap(find.text('Configure Backend Server'));
    await tester.pumpAndSettle();

    expect(find.byType(ServerConnectionScreen), findsOneWidget);
  });

  testWidgets('LoginScreen opens ServerConnectionScreen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: const MaterialApp(
          home: LoginScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byIcon(Icons.dns_outlined));
    await tester.tap(find.byIcon(Icons.dns_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(ServerConnectionScreen), findsOneWidget);
  });

  test('ensureReachableBaseUrl heals stale port 3000 custom URL to backend port 5000',
      () async {
    await StorageService.saveCustomBaseUrl('http://192.168.1.38:3000/api/v1');
    ApiConstants.setCustomBaseUrl('http://192.168.1.38:3000/api/v1');

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.port == 3000) {
        throw TimeoutException('Simulated timeout on frontend port 3000');
      }
      if (request.url.host == '192.168.1.38' &&
          request.url.port == 5000 &&
          request.url.path == '/api/v1/health') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'status': 'ok'},
          }),
          200,
        );
      }
      throw http.ClientException('Connection refused', request.url);
    });

    final ok = await ApiService.ensureReachableBaseUrl(
      timeout: const Duration(milliseconds: 500),
    );

    expect(ok, isTrue);
    expect(ApiService.activeBaseUrl, 'http://192.168.1.38:5000/api/v1');
    expect(ApiConstants.customBaseUrl, isNull);
    expect(await StorageService.getCustomBaseUrl(), isNull);
  });

  test('ApiService.get auto-recovers via fallback without triggering onNetworkError',
      () async {
    await StorageService.saveCustomBaseUrl('http://192.168.1.38:3000/api/v1');
    ApiConstants.setCustomBaseUrl('http://192.168.1.38:3000/api/v1');

    var networkErrorCalled = false;
    ApiService.onNetworkError = () => networkErrorCalled = true;

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.port == 3000) {
        throw http.ClientException('Unreachable port 3000', request.url);
      }
      if (request.url.host == '192.168.1.38' &&
          request.url.port == 5000 &&
          request.url.path == '/api/v1/health') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'status': 'ok'},
          }),
          200,
        );
      }
      if (request.url.host == '192.168.1.38' &&
          request.url.port == 5000 &&
          request.url.path == '/api/v1/services') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'id': 'srv_1', 'name': 'AC Service'}
            ],
          }),
          200,
        );
      }
      throw http.ClientException('Connection refused', request.url);
    });

    final res = await ApiService.get(ApiConstants.services);

    expect(networkErrorCalled, isFalse);
    expect(res, isA<List>());
    expect((res as List).first['id'], 'srv_1');
    expect(ApiService.activeBaseUrl, 'http://192.168.1.38:5000/api/v1');
  });

  test('testConnection rejects HTML 200 on port 3000 and warns about port 5000',
      () async {
    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.port == 3000) {
        return http.Response('<!doctype html><html></html>', 200);
      }
      throw http.ClientException('Connection refused', request.url);
    });

    final explicitResult = await ApiService.testConnection(
      candidateUrl: 'http://192.168.1.38:3000',
    );
    expect(explicitResult.ok, isFalse);
    expect(explicitResult.message, contains('port 5000'));
  });

  test('ApiService.get invokes onNetworkError when all candidates are unreachable',
      () async {
    var networkErrorCalled = false;
    ApiService.onNetworkError = () => networkErrorCalled = true;

    ApiService.testHttpClient = MockClient((request) async {
      throw http.ClientException('Network down', request.url);
    });

    final res = await ApiService.get(ApiConstants.services);

    expect(res, isNull);
    expect(networkErrorCalled, isTrue);
  });

  testWidgets(
      'SplashScreen heals stale port 3000 custom URL on launch without showing NoInternetConnectionScreen',
      (WidgetTester tester) async {
    await StorageService.saveCustomBaseUrl('http://192.168.1.38:3000/api/v1');
    ApiConstants.setCustomBaseUrl('http://192.168.1.38:3000/api/v1');

    var networkErrorCalled = false;
    ApiService.onNetworkError = () => networkErrorCalled = true;

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.port == 3000) {
        throw TimeoutException('Simulated timeout on port 3000');
      }
      if (request.url.host == '192.168.1.38' &&
          request.url.port == 5000 &&
          request.url.path == '/api/v1/health') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'status': 'ok'},
          }),
          200,
        );
      }
      throw http.ClientException('Connection refused', request.url);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: const MaterialApp(
          home: SplashScreen(),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(networkErrorCalled, isFalse);
    expect(find.byType(NoInternetConnectionScreen), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(ApiService.activeBaseUrl, 'http://192.168.1.38:5000/api/v1');
    expect(await StorageService.getCustomBaseUrl(), isNull);
  });
}
