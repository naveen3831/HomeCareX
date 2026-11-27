import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/models/user_model.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/screens/auth/login_screen.dart';
import 'package:homecarex_mobile/screens/partner/partner_dashboard_screen.dart';

class _MockPartnerLoginAuthProvider extends AuthProvider {
  @override
  Future<bool> login(String identifier, String password) async {
    setUser(UserModel(
      id: 'partner_1',
      name: 'Ramesh Kumar',
      email: 'ramesh@partner.com',
      phone: '9876543210',
      role: 'partner',
    ));
    return true;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    ApiService.resetActiveBaseUrl();
  });

  testWidgets('Logging in with partner credentials opens PartnerDashboardScreen', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final auth = _MockPartnerLoginAuthProvider();
    auth.setUser(null);

    bool customerCallbackCalled = false;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            splashFactory: NoSplash.splashFactory,
          ),
          home: LoginScreen(
            onLoginSuccess: () => customerCallbackCalled = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'ramesh@partner.com');
    await tester.enterText(find.byType(TextFormField).last, 'Partner@123');
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(customerCallbackCalled, isFalse);
    expect(find.byType(PartnerDashboardScreen), findsOneWidget);
    expect(find.text('PARTNER'), findsOneWidget);
    expect(find.textContaining('Ramesh'), findsOneWidget);
  });

  testWidgets('PartnerDashboardScreen renders sections and switches bottom nav tabs', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final auth = AuthProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            splashFactory: NoSplash.splashFactory,
          ),
          home: const PartnerDashboardScreen(skipInitialFetch: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    auth.setUser(UserModel(
      id: 'partner_2',
      name: 'Suresh Verma',
      email: 'suresh@partner.com',
      phone: '9876543211',
      role: 'partner',
    ));
    await tester.pumpAndSettle();

    expect(find.text('PARTNER'), findsOneWidget);
    expect(find.textContaining('Suresh'), findsOneWidget);
    expect(find.text("Today's schedule"), findsOneWidget);
    expect(find.text('Earnings'), findsWidgets);
    expect(find.text('Performance'), findsOneWidget);

    // Switch to Jobs tab
    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Requests ('), findsOneWidget);

    // Switch to Profile tab
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Sign Out'), findsOneWidget);
  });
}
