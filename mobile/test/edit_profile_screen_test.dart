import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/constants/api_constants.dart';
import 'package:homecarex_mobile/core/models/user_model.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
import 'package:homecarex_mobile/core/services/profile_photo_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';
import 'package:homecarex_mobile/screens/profile/edit_profile_screen.dart';
import 'package:homecarex_mobile/screens/profile/profile_screen.dart';

final Uint8List _sampleJpegBytes = Uint8List.fromList([
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
]);

final Uint8List _samplePngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
]);

final Uint8List _sampleWebpBytes = Uint8List.fromList([
  0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x10, 0x57, 0x45, 0x42, 0x50,
]);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.clearCache();
    ApiService.resetActiveBaseUrl();
    ApiService.testHttpClient = null;
    ApiConstants.clearCustomBaseUrl();
    ProfilePhotoService.testPicker = null;
  });

  tearDown(() {
    ApiService.testHttpClient = null;
    ApiService.resetActiveBaseUrl();
    ApiConstants.clearCustomBaseUrl();
    ProfilePhotoService.testPicker = null;
  });
  testWidgets('EditProfileScreen displays all elements matching web screenshot',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            splashFactory: InkRipple.splashFactory,
          ),
          home: const EditProfileScreen(
            initialName: 'TATUKULA EDUKONDALU',
            initialEmail: 'tatukulaedukondalu@gmail.com',
            initialPhone: '8346167714',
            autoSubmit: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Top Bar
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);

    // 2. Subtitle
    expect(
      find.text('Update your photo, name, email and phone.'),
      findsOneWidget,
    );

    // 3. Profile photo section
    expect(find.text('Profile photo'), findsOneWidget);
    expect(find.text('JPG, PNG or WebP, up to 2 MB.'), findsOneWidget);
    expect(find.text('Add photo'), findsOneWidget);
    expect(find.text('TE'), findsOneWidget);

    // 4. Form Labels
    expect(find.text('FULL NAME'), findsOneWidget);
    expect(find.text('EMAIL'), findsOneWidget);
    expect(find.text('PHONE (optional)'), findsOneWidget);
    expect(
      find.text('10-digit mobile number. Leave blank to remove it.'),
      findsOneWidget,
    );

    // 5. Pre-filled Values
    expect(find.text('TATUKULA EDUKONDALU'), findsOneWidget);
    expect(find.text('tatukulaedukondalu@gmail.com'), findsOneWidget);
    expect(find.text('8346167714'), findsOneWidget);

    // 6. Action Buttons
    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
  });

  testWidgets('EditProfileScreen Reset button restores initial values',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            splashFactory: InkRipple.splashFactory,
          ),
          home: const EditProfileScreen(
            initialName: 'TATUKULA EDUKONDALU',
            initialEmail: 'tatukulaedukondalu@gmail.com',
            initialPhone: '8346167714',
            autoSubmit: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Edit the name field
    final textFields = find.byType(TextField);
    expect(textFields, findsNWidgets(3));

    await tester.enterText(textFields.at(0), 'NEW EDITED NAME');
    await tester.pumpAndSettle();
    expect(find.text('NEW EDITED NAME'), findsOneWidget);

    // Tap Reset
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();

    expect(find.text('TATUKULA EDUKONDALU'), findsOneWidget);
    expect(find.text('NEW EDITED NAME'), findsNothing);
  });

  testWidgets('EditProfileScreen opens photo options modal sheet',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            splashFactory: InkRipple.splashFactory,
          ),
          home: const EditProfileScreen(
            initialName: 'TATUKULA EDUKONDALU',
            initialEmail: 'tatukulaedukondalu@gmail.com',
            initialPhone: '8346167714',
            autoSubmit: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();

    expect(find.text('Change Profile Photo'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Choose from Gallery'), findsOneWidget);
  });

  testWidgets('EditProfileScreen Save changes saves and updates successfully',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authProvider = AuthProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authProvider),
        ],
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            splashFactory: InkRipple.splashFactory,
          ),
          home: const EditProfileScreen(
            initialName: 'TATUKULA EDUKONDALU',
            initialEmail: 'tatukulaedukondalu@gmail.com',
            initialPhone: '8346167714',
            autoSubmit: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'TATUKULA UPDATED');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 500));

    expect(authProvider.user?.name, 'TATUKULA UPDATED');
  });

  test('ProfilePhotoService sniffs JPEG, PNG, and WebP magic bytes and rejects invalid data', () async {
    expect(ProfilePhotoService.sniffImageMimeType(_sampleJpegBytes), 'image/jpeg');
    expect(ProfilePhotoService.sniffImageMimeType(_samplePngBytes), 'image/png');
    expect(ProfilePhotoService.sniffImageMimeType(_sampleWebpBytes), 'image/webp');
    expect(
      ProfilePhotoService.sniffImageMimeType(Uint8List.fromList(utf8.encode('not-an-image'))),
      isNull,
    );

    final prepared = await ProfilePhotoService.prepareAvatarBytes(_sampleJpegBytes);
    expect(prepared.mimeType, 'image/jpeg');
    expect(prepared.bytes, _sampleJpegBytes);

    await expectLater(
      ProfilePhotoService.prepareAvatarBytes(Uint8List(0)),
      throwsA(isA<AvatarPickException>()),
    );
    await expectLater(
      ProfilePhotoService.prepareAvatarBytes(Uint8List.fromList(utf8.encode('plain-text'))),
      throwsA(isA<AvatarPickException>()),
    );
  });

  testWidgets('EditProfileScreen camera capture uploads photo to DB and Cloudinary and updates UI',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.setLoggedOut(false);
    await StorageService.saveToken('valid_customer_token');

    final authProvider = AuthProvider()
      ..setUser(
        UserModel(
          id: 'cust_1',
          name: 'Jayanth sai Chikkala',
          email: 'jayanthyeswanth9@gmail.com',
          phone: '9010253076',
          role: 'customer',
        ),
      );

    String? receivedContentType;
    String? receivedAuth;
    List<int>? receivedBodyBytes;
    const cloudinaryUrl =
        'https://res.cloudinary.com/ddgjubbbx/image/upload/v1733660000/homecarex/avatars/avatar_cust_1.jpg';

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/customer/profile/avatar' &&
          request.method == 'POST') {
        receivedContentType = request.headers['Content-Type'];
        receivedAuth = request.headers['Authorization'];
        receivedBodyBytes = request.bodyBytes;
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'profile': {
                'id': 'cust_1',
                'name': 'Jayanth sai Chikkala',
                'email': 'jayanthyeswanth9@gmail.com',
                'phone': '9010253076',
                'avatarUrl': cloudinaryUrl,
              },
            },
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/customer/profile/avatar' &&
          request.method == 'DELETE') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'profile': {
                'id': 'cust_1',
                'name': 'Jayanth sai Chikkala',
                'email': 'jayanthyeswanth9@gmail.com',
                'phone': '9010253076',
              },
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    ImageSource? requestedSource;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: authProvider),
        ],
        child: MaterialApp(
          home: EditProfileScreen(
            initialName: 'Jayanth sai Chikkala',
            initialEmail: 'jayanthyeswanth9@gmail.com',
            initialPhone: '9010253076',
            onPickPhoto: (source) async {
              requestedSource = source;
              return PickedAvatarFile(
                bytes: _sampleJpegBytes,
                mimeType: 'image/jpeg',
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add photo'), findsOneWidget);

    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take Photo'));
    await tester.pumpAndSettle();

    expect(requestedSource, ImageSource.camera);
    expect(receivedAuth, 'Bearer valid_customer_token');
    expect(receivedContentType, 'image/jpeg');
    expect(receivedBodyBytes, _sampleJpegBytes);
    expect(authProvider.user?.avatarUrl, cloudinaryUrl);
    expect((await StorageService.getUser())?.avatarUrl, cloudinaryUrl);
    expect(find.text('Profile photo updated.'), findsOneWidget);
    expect(find.text('Change photo'), findsOneWidget);

    // Now remove photo and verify DELETE endpoint clears Cloudinary avatar
    await tester.tap(find.text('Change photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove Photo'));
    await tester.pumpAndSettle();

    expect(authProvider.user?.avatarUrl, isNull);
    expect((await StorageService.getUser())?.avatarUrl, isNull);
    expect(find.text('Profile photo removed.'), findsOneWidget);
    expect(find.text('Add photo'), findsOneWidget);
  });

  testWidgets('EditProfileScreen gallery cancel does not show fake success banner',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
        ],
        child: MaterialApp(
          home: EditProfileScreen(
            initialName: 'Jayanth sai Chikkala',
            initialEmail: 'jayanthyeswanth9@gmail.com',
            initialPhone: '9010253076',
            onPickPhoto: (_) async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();

    expect(find.text('Photo selected.'), findsNothing);
    expect(find.text('Profile photo updated.'), findsNothing);
  });

  testWidgets('ProfileScreen camera badge gallery pick uploads avatar to backend and Cloudinary',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.setLoggedOut(false);
    await StorageService.saveToken('valid_customer_token');

    final authProvider = AuthProvider()
      ..setUser(
        UserModel(
          id: 'cust_2',
          name: 'Jayanth sai Chikkala',
          email: 'jayanthyeswanth9@gmail.com',
          phone: '9010253076',
          role: 'customer',
        ),
      );

    const cloudinaryUrl =
        'https://res.cloudinary.com/ddgjubbbx/image/upload/v1733660001/homecarex/avatars/avatar_cust_2.png';

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/customer/profile/avatar' &&
          request.method == 'POST') {
        expect(request.headers['Content-Type'], 'image/png');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'profile': {
                'id': 'cust_2',
                'name': 'Jayanth sai Chikkala',
                'email': 'jayanthyeswanth9@gmail.com',
                'phone': '9010253076',
                'avatarUrl': cloudinaryUrl,
              },
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
        ],
        child: MaterialApp(
          home: ProfileScreen(
            onPickPhoto: (source) async {
              expect(source, ImageSource.gallery);
              return PickedAvatarFile(
                bytes: _samplePngBytes,
                mimeType: 'image/png',
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.camera_alt_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();

    expect(authProvider.user?.avatarUrl, cloudinaryUrl);
    expect(find.text('Profile photo updated.'), findsOneWidget);
  });
}
