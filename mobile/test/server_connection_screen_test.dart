import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/constants/api_constants.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/screens/auth/login_screen.dart';
import 'package:homecarex_mobile/screens/offline/offline_sync_screens.dart';
import 'package:homecarex_mobile/screens/settings/server_connection_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    ApiConstants.clearCustomBaseUrl();
    ApiService.resetActiveBaseUrl();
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
}
