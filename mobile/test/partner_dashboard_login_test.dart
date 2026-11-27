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
import 'package:homecarex_mobile/screens/partner/partner_onboarding_screen.dart';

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

  testWidgets('Logging in with partner credentials opens PartnerOnboardingScreen', (tester) async {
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
    expect(find.byType(PartnerOnboardingScreen), findsOneWidget);
  });

  testWidgets('PartnerOnboardingScreen renders Step 4 matching web screenshot', (tester) async {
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
          home: const PartnerOnboardingScreen(
            initialStatus: {
              'eligible': true,
              'totalSteps': 6,
              'completedSteps': 3,
              'currentStep': 4,
              'completed': false,
              'stage': 'training',
              'approved': false,
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('HOW HOMECAREX WORKS'), findsOneWidget);
    expect(find.text('Step 4 of 6'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Start the job safely'), findsOneWidget);
    expect(find.text('A code and a photo prove you are on site.'), findsOneWidget);
    expect(find.text('Listen'), findsOneWidget);
    expect(find.text('Ask the customer for the 4-digit start code.'), findsOneWidget);
    expect(find.text('Take a photo of the work area.'), findsOneWidget);
    expect(find.text('You have 5 tries; wrong codes lock the job.'), findsOneWidget);
    expect(find.text('Next step'), findsOneWidget);

    // Tapping Cancel opens Leave the demo? dialog
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Leave the demo?'), findsOneWidget);
    expect(find.text('Keep going'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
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

    expect(find.text('HomeCareX'), findsNothing);
    expect(find.text('Set your service area'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Go online to receive new job requests.'), findsOneWidget);

    // Toggle Offline -> Online in guest/preview mode
    auth.setUser(null);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Go online to receive new job requests.'), findsNothing);

    // Toggle Online -> Offline
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);

    auth.setUser(UserModel(
      id: 'partner_2',
      name: 'Suresh Verma',
      email: 'suresh@partner.com',
      phone: '9876543211',
      role: 'partner',
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Suresh'), findsOneWidget);
    expect(find.text("Today's schedule"), findsOneWidget);
    expect(find.text('Need help?'), findsOneWidget);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Help'), findsOneWidget);
    expect(find.text('Earnings'), findsWidgets);
    expect(find.text('Payout pending'), findsOneWidget);
    expect(find.text('Performance'), findsOneWidget);

    // 5-tab bottom navigation bar
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Availability'), findsOneWidget);

    // Switch to Jobs tab
    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();
    expect(find.text('My Jobs'), findsOneWidget);
    expect(find.text('Search by service, customer or ID'), findsOneWidget);
    expect(find.text('Requests'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('No upcoming jobs found'), findsOneWidget);
    expect(find.text('There are no jobs in this category yet.'), findsOneWidget);

    // Switch to Availability tab
    await tester.tap(find.text('Availability'));
    await tester.pumpAndSettle();
    expect(find.text('Your status'), findsOneWidget);
    expect(find.text('You are Offline'), findsOneWidget);
    expect(find.text('Go Online'), findsOneWidget);
    expect(find.text('Today you work'), findsOneWidget);
    expect(find.text('My working hours'), findsOneWidget);
    expect(find.text('54 hrs / week'), findsOneWidget);
    expect(find.text('Monday'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Change working hours'), findsOneWidget);
    expect(find.text("Days I can't work"), findsOneWidget);
    expect(find.text('Add a day off ›'), findsOneWidget);
    expect(find.text('My schedule'), findsOneWidget);
    expect(find.text('Next 30 days'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Weekly off'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);

    // Switch to Earnings tab
    await tester.tap(find.text('Earnings').last);
    await tester.pumpAndSettle();
    expect(find.text('Total earned'), findsOneWidget);
    expect(find.text('All time, after commission'), findsOneWidget);
    expect(find.text('Wallet'), findsOneWidget);
    expect(find.text('Available balance'), findsOneWidget);
    expect(find.text('Payouts'), findsOneWidget);
    expect(find.text('No payout due'), findsOneWidget);
    expect(find.text('Earnings statement'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('This month · You earned'), findsOneWidget);
    expect(find.text('Download statement (PDF)'), findsOneWidget);
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('0 entries'), findsOneWidget);
    expect(find.text('No earnings found'), findsOneWidget);

    // Switch to Profile tab
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('HomeCareX partner'), findsOneWidget);
    expect(find.text('Verified'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Update the details customers and support see.'), findsOneWidget);
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Mobile number'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Rating'), findsOneWidget);
    expect(find.text('Jobs done'), findsOneWidget);
    expect(find.text('Mobile'), findsOneWidget);
    expect(find.text('ID and address proof'), findsOneWidget);
    expect(find.text('2 documents · verified'), findsOneWidget);
    expect(find.text('MY PROFILE'), findsOneWidget);
    expect(find.text('My services'), findsOneWidget);
    await tester.tap(find.text('My services'));
    await tester.pumpAndSettle();
    expect(find.text('Services'), findsOneWidget);
    expect(find.text('5 of 31'), findsOneWidget);
    expect(find.text('16%'), findsOneWidget);
    expect(find.text('My skills'), findsOneWidget);
    expect(find.text('Add new skill'), findsOneWidget);
    expect(find.text('All (31)'), findsOneWidget);
    expect(find.text('On (5)'), findsOneWidget);
    expect(find.text('Off (26)'), findsOneWidget);
    expect(find.text('Salon & Spa'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('Service area'), findsOneWidget);
    await tester.tap(find.text('Service area'));
    await tester.pumpAndSettle();
    expect(find.text('Service Area'), findsOneWidget);
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('Service area not set'), findsOneWidget);
    expect(find.text('Save service area'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('MY WORK'), findsOneWidget);
    expect(find.text('HELP AND SAFETY'), findsOneWidget);
    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
  });
}
