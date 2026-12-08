import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:homecarex_mobile/core/constants/api_constants.dart';
import 'package:homecarex_mobile/core/services/api_service.dart';
import 'package:homecarex_mobile/core/services/storage_service.dart';
import 'package:homecarex_mobile/providers/auth_provider.dart';

String _makeJwt(Duration expiresIn) {
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}')).replaceAll('=', '');
  final payload = base64Url.encode(utf8.encode('{"sub":"u1","exp":$exp}')).replaceAll('=', '');
  return '$header.$payload.sig';
}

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
  });

  tearDown(() {
    ApiService.testHttpClient = null;
    ApiService.onUnauthorized = null;
    ApiService.onNetworkError = null;
    ApiService.onSessionRefreshed = null;
    ApiService.resetActiveBaseUrl();
    ApiConstants.clearCustomBaseUrl();
  });

  test('isTokenExpiringSoon detects expired/near-expiry JWTs accurately', () {
    expect(ApiService.isTokenExpiringSoon('opaque-non-jwt-token'), isFalse);
    expect(ApiService.isTokenExpiringSoon(_makeJwt(const Duration(minutes: 10))), isFalse);
    expect(ApiService.isTokenExpiringSoon(_makeJwt(const Duration(seconds: 30))), isTrue);
    expect(ApiService.isTokenExpiringSoon(_makeJwt(const Duration(seconds: -5))), isTrue);
  });

  test('concurrent 401 responses share one /auth/refresh and transparently retry requests', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    final access1 = _makeJwt(const Duration(minutes: 10));
    final access2 = _makeJwt(const Duration(minutes: 15));
    await StorageService.saveToken(access1);
    await StorageService.saveRefreshToken('refresh-1');
    await StorageService.setLoggedOut(false);

    var refreshCalls = 0;
    var unauthorizedCalled = false;
    ApiService.onUnauthorized = () => unauthorizedCalled = true;

    String? refreshedAccessSeen;
    ApiService.onSessionRefreshed = (tok, _, __) {
      refreshedAccessSeen = tok;
    };

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/refresh') {
        refreshCalls++;
        expect(request.headers['x-client-type'], 'mobile');
        final reqBody = jsonDecode(request.body) as Map<String, dynamic>;
        expect(reqBody['refreshToken'], 'refresh-1');
        // Small delay ensures all 3 concurrent requests contend on the single mutex.
        await Future<void>.delayed(const Duration(milliseconds: 25));
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'user': {'id': 'u1', 'name': 'Asha', 'email': 'a@b.com', 'role': 'customer'},
              'accessToken': access2,
              'refreshToken': 'refresh-2',
            },
          }),
          200,
        );
      }

      final authHeader = request.headers['Authorization'];
      if (authHeader == 'Bearer $access1') {
        return http.Response(jsonEncode({'success': false, 'message': 'Expired'}), 401);
      }
      if (authHeader == 'Bearer $access2') {
        return http.Response(jsonEncode({'success': true, 'data': {'ok': true}}), 200);
      }
      return http.Response('Unauthorized', 401);
    });

    final results = await Future.wait([
      ApiService.get('/customer/profile'),
      ApiService.get('/bookings'),
      ApiService.get('/wallet'),
    ]);

    expect(refreshCalls, 1);
    expect(unauthorizedCalled, isFalse);
    expect(refreshedAccessSeen, access2);
    expect(await StorageService.getToken(), access2);
    expect(await StorageService.getRefreshToken(), 'refresh-2');
    for (final res in results) {
      expect(res, {'ok': true});
    }
  });

  test('proactively refreshes access token expiring within 60s before sending API request', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    final expiringToken = _makeJwt(const Duration(seconds: 25));
    final freshToken = _makeJwt(const Duration(minutes: 15));
    await StorageService.saveToken(expiringToken);
    await StorageService.saveRefreshToken('refresh-old');
    await StorageService.setLoggedOut(false);

    final seenPaths = <String>[];
    final seenAuthHeaders = <String?>[];

    ApiService.testHttpClient = MockClient((request) async {
      seenPaths.add(request.url.path);
      if (request.url.path == '/api/v1/auth/refresh') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'accessToken': freshToken,
              'refreshToken': 'refresh-new',
            },
          }),
          200,
        );
      }
      seenAuthHeaders.add(request.headers['Authorization']);
      return http.Response(jsonEncode({'success': true, 'data': {'name': 'Asha'}}), 200);
    });

    final res = await ApiService.get('/customer/profile');
    expect(res, {'name': 'Asha'});
    expect(seenPaths, ['/api/v1/auth/refresh', '/api/v1/customer/profile']);
    expect(seenAuthHeaders, ['Bearer $freshToken']);
  });

  test('offline network error during refresh keeps session tokens intact and does not log out', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    final expiringToken = _makeJwt(const Duration(seconds: 10));
    await StorageService.saveToken(expiringToken);
    await StorageService.saveRefreshToken('refresh-offline');
    await StorageService.setLoggedOut(false);

    var unauthorizedCalled = false;
    ApiService.onUnauthorized = () => unauthorizedCalled = true;

    ApiService.testHttpClient = MockClient((request) async {
      throw Exception('SocketException: Network is unreachable');
    });

    final refreshed = await ApiService.refreshSession();
    expect(refreshed, isFalse);
    expect(unauthorizedCalled, isFalse);
    expect(await StorageService.getToken(), expiringToken);
    expect(await StorageService.getRefreshToken(), 'refresh-offline');
    expect(await StorageService.isLoggedOut(), isFalse);
  });

  test('invalid refresh token 401 clears stored session and invokes onUnauthorized', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    await StorageService.saveToken('expired-access');
    await StorageService.saveRefreshToken('revoked-refresh');
    await StorageService.setLoggedOut(false);

    var unauthorizedCalled = false;
    ApiService.onUnauthorized = () => unauthorizedCalled = true;

    ApiService.testHttpClient = MockClient((request) async {
      return http.Response(jsonEncode({'success': false, 'message': 'Invalid refresh'}), 401);
    });

    final refreshed = await ApiService.refreshSession();
    expect(refreshed, isFalse);
    expect(unauthorizedCalled, isTrue);
    expect(await StorageService.getToken(), isNull);
    expect(await StorageService.getRefreshToken(), isNull);
  });

  test('AuthProvider.login saves refreshToken and logout revokes it on backend', () async {
    ApiConstants.setCustomBaseUrl('http://127.0.0.1:5000/api/v1');
    String? revokedToken;

    ApiService.testHttpClient = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        expect(request.headers['x-client-type'], 'mobile');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'user': {
                'id': 'u99',
                'name': 'Priya',
                'email': 'priya@example.com',
                'role': 'customer',
              },
              'accessToken': _makeJwt(const Duration(minutes: 15)),
              'refreshToken': 'refresh-u99',
            },
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/auth/logout') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        revokedToken = body['refreshToken']?.toString();
        return http.Response(jsonEncode({'success': true, 'data': null}), 200);
      }
      return http.Response('Not found', 404);
    });

    final auth = AuthProvider();
    final ok = await auth.login('priya@example.com', 'Password123');
    expect(ok, isTrue);
    expect(auth.user?.id, 'u99');
    expect(await StorageService.getRefreshToken(), 'refresh-u99');

    await auth.logout();
    expect(revokedToken, 'refresh-u99');
    expect(auth.user, isNull);
    expect(await StorageService.getToken(), isNull);
    expect(await StorageService.getRefreshToken(), isNull);
    expect(await StorageService.isLoggedOut(), isTrue);
  });
}
