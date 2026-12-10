import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';
import '../models/user_model.dart';
import 'storage_service.dart';

class ApiService {
  static String? lastError;
  static int? lastStatusCode;
  static String? _activeBaseUrl;
  static VoidCallback? onUnauthorized;
  static VoidCallback? onNetworkError;
  static void Function(
    String accessToken,
    String? refreshToken,
    Map<String, dynamic>? userJson,
  )? onSessionRefreshed;

  @visibleForTesting
  static http.Client? testHttpClient;

  static Future<bool>? _resolvingConnectionFuture;
  static Future<String?>? _recoveringFallbackFuture;
  static Future<bool>? _refreshingSessionFuture;
  static const Duration _refreshLeeway = Duration(seconds: 60);

  static String? get activeBaseUrl => _activeBaseUrl;

  static List<String> get _candidateUrls {
    if (_activeBaseUrl != null) {
      return [_activeBaseUrl!];
    }
    return ApiConstants.candidateBaseUrls;
  }

  static void resetActiveBaseUrl() {
    _activeBaseUrl = null;
    ApiConstants.setResolvedBaseUrl(null);
  }

  static Future<http.Response> _httpGet(
    Uri uri, {
    required Map<String, String> headers,
    required Duration timeout,
  }) {
    final client = testHttpClient;
    final future = client != null
        ? client.get(uri, headers: headers)
        : http.get(uri, headers: headers);
    return future.timeout(timeout);
  }

  static Future<http.Response> _httpSend(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    Object? rawBody,
    required Duration timeout,
  }) {
    final client = testHttpClient;
    late final Future<http.Response> future;
    switch (method) {
      case 'GET':
        future = client != null
            ? client.get(uri, headers: headers)
            : http.get(uri, headers: headers);
        break;
      case 'POST':
        future = client != null
            ? client.post(uri, headers: headers, body: rawBody)
            : http.post(uri, headers: headers, body: rawBody);
        break;
      case 'PATCH':
        future = client != null
            ? client.patch(uri, headers: headers, body: rawBody)
            : http.patch(uri, headers: headers, body: rawBody);
        break;
      case 'DELETE':
        future = client != null
            ? client.delete(uri, headers: headers)
            : http.delete(uri, headers: headers);
        break;
      default:
        throw ArgumentError('Unsupported HTTP method: $method');
    }
    return future.timeout(timeout);
  }

  static bool _isHealthyResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return false;
    }
    try {
      final decoded = jsonDecode(response.body);
      return decoded is Map && decoded['success'] != false;
    } catch (_) {
      return false;
    }
  }

  static Future<({bool ok, String base, Object? error})> _probeHealth(
    String base,
    Duration timeout,
  ) async {
    try {
      final uri = Uri.parse('$base${ApiConstants.health}');
      final response = await _httpGet(
        uri,
        headers: const {'Accept': 'application/json'},
        timeout: timeout,
      );
      if (_isHealthyResponse(response)) {
        return (ok: true, base: base, error: null);
      }
      return (ok: false, base: base, error: 'HTTP ${response.statusCode}');
    } catch (e) {
      debugPrint('[ApiService] Health check failed for $base: $e');
      return (ok: false, base: base, error: e);
    }
  }

  /// Probes all [candidates] concurrently and returns the highest-priority
  /// healthy candidate as soon as higher-priority probes have settled.
  static Future<({bool ok, String? base, Object? lastError})>
      _probeCandidatesInOrder(
    List<String> candidates,
    Duration timeout,
  ) async {
    if (candidates.isEmpty) {
      return (ok: false, base: null, lastError: 'No candidate URLs');
    }
    if (candidates.length == 1) {
      final res = await _probeHealth(candidates.first, timeout);
      return (ok: res.ok, base: res.ok ? res.base : null, lastError: res.error);
    }

    final results = List<({bool ok, String base, Object? error})?>.filled(
      candidates.length,
      null,
    );
    final completer = Completer<({bool ok, String? base, Object? lastError})>();
    var completedCount = 0;

    void tryResolve() {
      if (completer.isCompleted) return;
      for (var i = 0; i < candidates.length; i++) {
        final r = results[i];
        if (r == null) break;
        if (r.ok) {
          completer.complete((ok: true, base: r.base, lastError: null));
          return;
        }
      }
      if (completedCount == candidates.length) {
        Object? err;
        for (final r in results) {
          if (r?.error != null) err = r!.error;
        }
        completer.complete((ok: false, base: null, lastError: err));
      }
    }

    for (var i = 0; i < candidates.length; i++) {
      final idx = i;
      _probeHealth(candidates[idx], timeout).then((res) {
        results[idx] = res;
        completedCount++;
        tryResolve();
      });
    }

    return completer.future;
  }

  static Future<void> _activateResolvedUrl(
    String base, {
    bool repairStaleCustom = false,
  }) async {
    _activeBaseUrl = base;
    ApiConstants.setResolvedBaseUrl(base);
    lastError = null;

    if (!repairStaleCustom) return;
    final custom = ApiConstants.customBaseUrl;
    if (custom == null || custom.isEmpty || custom == base) return;

    if (ApiConstants.defaultCandidateBaseUrls.contains(base)) {
      ApiConstants.clearCustomBaseUrl();
      await StorageService.saveCustomBaseUrl(null);
    } else {
      ApiConstants.setCustomBaseUrl(base);
      await StorageService.saveCustomBaseUrl(base);
    }
  }

  /// Ensures [_activeBaseUrl] points to a reachable backend if any primary or
  /// fallback candidate responds on `/health`. Safe to call concurrently.
  static Future<bool> ensureReachableBaseUrl({
    Duration timeout = const Duration(milliseconds: 1500),
  }) {
    if (_activeBaseUrl != null) {
      return Future.value(true);
    }
    final inFlight = _resolvingConnectionFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      try {
        final probe = await testConnection(timeout: timeout);
        return probe.ok;
      } finally {
        _resolvingConnectionFuture = null;
      }
    }();
    _resolvingConnectionFuture = future;
    return future;
  }

  static Future<String?> _recoverViaFallback({
    required List<String> alreadyTried,
    Duration timeout = const Duration(seconds: 2),
  }) {
    final inFlight = _recoveringFallbackFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      try {
        final fallbackList = <String>[];
        for (final url in [
          ...ApiConstants.fallbackCandidateBaseUrls,
          ...ApiConstants.defaultCandidateBaseUrls,
        ]) {
          if (!alreadyTried.contains(url) && !fallbackList.contains(url)) {
            fallbackList.add(url);
          }
        }
        if (fallbackList.isEmpty) return null;

        final probe = await _probeCandidatesInOrder(fallbackList, timeout);
        if (probe.ok && probe.base != null) {
          await _activateResolvedUrl(
            probe.base!,
            repairStaleCustom: ApiConstants.customBaseUrl != null,
          );
          return probe.base!;
        }
        return null;
      } finally {
        _recoveringFallbackFuture = null;
      }
    }();
    _recoveringFallbackFuture = future;
    return future;
  }

  /// Probes `/health` on [candidateUrl] (or auto-detect candidates if null)
  /// without triggering global offline navigation.
  static Future<({bool ok, String? resolvedUrl, String message})> testConnection({
    String? candidateUrl,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (candidateUrl != null && candidateUrl.trim().isNotEmpty) {
      final normalized =
          ApiConstants.tryNormalizeBaseUrl(candidateUrl) ?? candidateUrl.trim();
      final res = await _probeHealth(normalized, timeout);
      if (res.ok) {
        await _activateResolvedUrl(normalized);
        return (
          ok: true,
          resolvedUrl: normalized,
          message: 'Connected to backend at $normalized',
        );
      }
      final uri = Uri.tryParse(normalized);
      final portHint = (uri != null && uri.port == 3000)
          ? ' Note: HomeCareX backend runs on port ${ApiConstants.port}, not frontend port 3000.'
          : '';
      return (
        ok: false,
        resolvedUrl: null,
        message:
            'Could not reach backend ($normalized).$portHint ${res.error ?? ''}'
                .trim(),
      );
    }

    final primaryCandidates = ApiConstants.candidateBaseUrls;
    final primary = await _probeCandidatesInOrder(primaryCandidates, timeout);
    if (primary.ok && primary.base != null) {
      await _activateResolvedUrl(primary.base!);
      return (
        ok: true,
        resolvedUrl: primary.base!,
        message: 'Connected to backend at ${primary.base!}',
      );
    }

    if (ApiConstants.customBaseUrl != null &&
        ApiConstants.customBaseUrl!.isNotEmpty) {
      final fallbacks = ApiConstants.fallbackCandidateBaseUrls;
      if (fallbacks.isNotEmpty) {
        final fallback = await _probeCandidatesInOrder(fallbacks, timeout);
        if (fallback.ok && fallback.base != null) {
          await _activateResolvedUrl(
            fallback.base!,
            repairStaleCustom: true,
          );
          return (
            ok: true,
            resolvedUrl: fallback.base!,
            message: 'Connected to backend at ${fallback.base!}',
          );
        }
      }
    }

    return (
      ok: false,
      resolvedUrl: null,
      message:
          'Could not reach backend (${primaryCandidates.join(', ')}). ${primary.lastError ?? ''}'
              .trim(),
    );
  }

  static Future<Map<String, String>> _headers([Map<String, String>? extra]) async {
    final token = await StorageService.getToken();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'x-client-type': 'mobile',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    if (extra != null) {
      headers.addAll(extra);
    }
    return headers;
  }

  static const Duration _timeout = Duration(seconds: 10);

  static bool _isAuthRoute(String? endpoint) {
    if (endpoint == null) return false;
    return endpoint.contains('/auth/login') ||
        endpoint.contains('/auth/register') ||
        endpoint.contains('/auth/refresh') ||
        endpoint.contains('/auth/logout');
  }

  /// Decodes the JWT `role` claim without hitting the network.
  /// Returns `null` when [token] is missing, non-JWT, or has no string `role`.
  static String? getTokenRole(String? token) {
    final payload = _decodeJwtPayload(token);
    final role = payload?['role'];
    return role is String && role.trim().isNotEmpty ? role.trim() : null;
  }

  /// Decodes the JWT `sub` claim without hitting the network.
  static String? getTokenSubject(String? token) {
    final payload = _decodeJwtPayload(token);
    final sub = payload?['sub'];
    return sub is String && sub.trim().isNotEmpty ? sub.trim() : null;
  }

  static Map<String, dynamic>? _decodeJwtPayload(String? token) {
    if (token == null || token.trim().isEmpty) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payloadJson = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(payloadJson);
      if (payload is Map<String, dynamic>) return payload;
      if (payload is Map) return Map<String, dynamic>.from(payload);
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Returns true when [token] is a JWT with an `exp` claim expiring within [leeway].
  /// Returns false for non-JWT tokens or tokens missing `exp`.
  static bool isTokenExpiringSoon(
    String token, {
    Duration leeway = _refreshLeeway,
    DateTime? now,
  }) {
    final payload = _decodeJwtPayload(token);
    if (payload == null || payload['exp'] is! num) return false;
    final expMs = (payload['exp'] as num).toInt() * 1000;
    final current = now ?? DateTime.now();
    return current.add(leeway).millisecondsSinceEpoch >= expMs;
  }

  /// Refreshes the mobile session using the stored refresh token.
  /// Concurrent callers share a single in-flight `/auth/refresh` request so the
  /// backend's single-use refresh token rotation never triggers false reuse alerts.
  static Future<bool> refreshSession() {
    final inFlight = _refreshingSessionFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      try {
        final refreshToken = await StorageService.getRefreshToken();
        if (refreshToken == null || refreshToken.trim().isEmpty) {
          return false;
        }

        final headers = <String, String>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'x-client-type': 'mobile',
        };
        final response = await _sendWithFallback(
          'POST',
          ApiConstants.refresh,
          headers: headers,
          rawBody: jsonEncode({'refreshToken': refreshToken}),
          timeout: _timeout,
          notifyNetworkError: false,
        );

        if (response == null) {
          // Offline or network hiccup: keep tokens so the user is not logged out.
          return false;
        }

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          final data = (decoded is Map && decoded.containsKey('data'))
              ? decoded['data']
              : decoded;
          if (data is Map) {
            final newAccess = (data['accessToken'] ?? data['token'])?.toString();
            final newRefresh = data['refreshToken']?.toString();
            if (newAccess != null && newAccess.isNotEmpty) {
              await StorageService.setLoggedOut(false);
              await StorageService.saveToken(newAccess);
              if (newRefresh != null && newRefresh.isNotEmpty) {
                await StorageService.saveRefreshToken(newRefresh);
              }
              Map<String, dynamic>? userMap;
              if (data['user'] is Map) {
                userMap = Map<String, dynamic>.from(data['user'] as Map);
                await StorageService.saveUser(UserModel.fromJson(userMap));
              }
              onSessionRefreshed?.call(newAccess, newRefresh, userMap);
              return true;
            }
          }
          return false;
        }

        lastStatusCode = response.statusCode;
        try {
          final errBody = jsonDecode(response.body);
          if (errBody is Map && errBody['message'] != null) {
            lastError = errBody['message'].toString();
          }
        } catch (_) {}

        if (response.statusCode == 401 || response.statusCode == 403) {
          await StorageService.clearAuth();
          onUnauthorized?.call();
        }
        return false;
      } catch (e) {
        debugPrint('[ApiService] refreshSession error: $e');
        return false;
      } finally {
        _refreshingSessionFuture = null;
      }
    }();

    _refreshingSessionFuture = future;
    return future;
  }

  static Future<http.Response?> _sendWithFallback(
    String method,
    String endpoint, {
    required Map<String, String> headers,
    Object? rawBody,
    required Duration timeout,
    bool notifyNetworkError = true,
  }) async {
    final candidates = _candidateUrls;
    for (var i = 0; i < candidates.length; i++) {
      final base = candidates[i];
      try {
        final uri = Uri.parse('$base$endpoint');
        final response = await _httpSend(
          method,
          uri,
          headers: headers,
          rawBody: rawBody,
          timeout: timeout,
        );
        if (response.statusCode >= 200 && response.statusCode < 500) {
          _activeBaseUrl = base;
          ApiConstants.setResolvedBaseUrl(base);
        }
        return response;
      } catch (e) {
        debugPrint('[ApiService] $method $base$endpoint failed: $e');
        if (i == candidates.length - 1) {
          if (_activeBaseUrl == base) {
            resetActiveBaseUrl();
          }
          final recoveredBase = await _recoverViaFallback(alreadyTried: candidates);
          if (recoveredBase != null) {
            try {
              final retryUri = Uri.parse('$recoveredBase$endpoint');
              final retryResponse = await _httpSend(
                method,
                retryUri,
                headers: headers,
                rawBody: rawBody,
                timeout: timeout,
              );
              if (retryResponse.statusCode >= 200 &&
                  retryResponse.statusCode < 500) {
                _activeBaseUrl = recoveredBase;
                ApiConstants.setResolvedBaseUrl(recoveredBase);
              }
              return retryResponse;
            } catch (retryErr) {
              debugPrint(
                '[ApiService] $method $recoveredBase$endpoint retry failed: $retryErr',
              );
            }
          }
          lastError ??=
              'Cannot connect to server. Please check your network connection.';
          if (notifyNetworkError) {
            onNetworkError?.call();
          }
          return null;
        }
      }
    }
    return null;
  }

  static Future<dynamic> _sendRequest(
    String method,
    String endpoint, {
    Map<String, dynamic>? body,
    Uint8List? rawBytesBody,
    Map<String, String>? extraHeaders,
    Duration? timeout,
    bool allowRefreshRetry = true,
  }) async {
    lastError = null;
    lastStatusCode = null;

    final inFlightResolve = _resolvingConnectionFuture;
    if (inFlightResolve != null) {
      await inFlightResolve;
    }

    final isAuthRoute = _isAuthRoute(endpoint);

    if (!isAuthRoute) {
      final inFlightRefresh = _refreshingSessionFuture;
      if (inFlightRefresh != null) {
        await inFlightRefresh;
      } else {
        final token = await StorageService.getToken();
        final refreshToken = await StorageService.getRefreshToken();
        if (token != null &&
            token.isNotEmpty &&
            refreshToken != null &&
            refreshToken.isNotEmpty &&
            isTokenExpiringSoon(token)) {
          await refreshSession();
        }
      }
    }

    final reqHeaders = await _headers(extraHeaders);
    final sentAuthHeader = reqHeaders['Authorization'];
    final hadAuthToken = sentAuthHeader != null;
    final Object? payload = rawBytesBody ?? (body != null ? jsonEncode(body) : null);
    final effectiveTimeout = timeout ?? _timeout;

    final response = await _sendWithFallback(
      method,
      endpoint,
      headers: reqHeaders,
      rawBody: payload,
      timeout: effectiveTimeout,
    );
    if (response == null) return null;

    if (response.statusCode == 401 &&
        hadAuthToken &&
        !isAuthRoute &&
        allowRefreshRetry) {
      final latestToken = await StorageService.getToken();
      if (latestToken != null &&
          latestToken.isNotEmpty &&
          'Bearer $latestToken' != sentAuthHeader) {
        return _sendRequest(
          method,
          endpoint,
          body: body,
          rawBytesBody: rawBytesBody,
          extraHeaders: extraHeaders,
          timeout: timeout,
          allowRefreshRetry: false,
        );
      }

      final refreshToken = await StorageService.getRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        final refreshed = await refreshSession();
        if (refreshed) {
          return _sendRequest(
            method,
            endpoint,
            body: body,
            rawBytesBody: rawBytesBody,
            extraHeaders: extraHeaders,
            timeout: timeout,
            allowRefreshRetry: false,
          );
        }
        return null;
      }
    }

    return await _handleResponse(
      response,
      hadAuthToken: hadAuthToken,
      endpoint: endpoint,
    );
  }

  static Future<dynamic> get(String endpoint) => _sendRequest('GET', endpoint);

  static Future<dynamic> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    Duration? timeout,
  }) =>
      _sendRequest(
        'POST',
        endpoint,
        body: body,
        extraHeaders: headers,
        timeout: timeout,
      );

  /// Sends a raw binary payload (such as image bytes) with an explicit content type.
  static Future<dynamic> postBytes(
    String endpoint,
    Uint8List bytes, {
    required String contentType,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) =>
      _sendRequest(
        'POST',
        endpoint,
        rawBytesBody: bytes,
        extraHeaders: {
          if (headers != null) ...headers,
          'Content-Type': contentType,
        },
        timeout: timeout,
      );

  static Future<dynamic> patch(String endpoint, Map<String, dynamic> body) =>
      _sendRequest('PATCH', endpoint, body: body);

  static Future<dynamic> delete(String endpoint) =>
      _sendRequest('DELETE', endpoint);

  /// Best-effort server logout to revoke a mobile refresh token and/or FCM device token
  /// without triggering global offline or unauthorized side-effects.
  static Future<void> revokeSessionOnServer(
    String refreshToken, {
    String? fcmToken,
  }) async {
    final cleanRefresh = refreshToken.trim();
    final cleanFcm = fcmToken?.trim() ?? '';
    if (cleanRefresh.isEmpty && cleanFcm.isEmpty) return;
    try {
      final base = _activeBaseUrl ?? ApiConstants.baseUrl;
      final uri = Uri.parse('$base${ApiConstants.logout}');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'x-client-type': 'mobile',
      };
      await _httpSend(
        'POST',
        uri,
        headers: headers,
        rawBody: jsonEncode({
          if (cleanRefresh.isNotEmpty) 'refreshToken': cleanRefresh,
          if (cleanFcm.isNotEmpty) 'fcmToken': cleanFcm,
        }),
        timeout: const Duration(seconds: 2),
      );
    } catch (e) {
      debugPrint('[ApiService] revokeSessionOnServer error: $e');
    }
  }

  static dynamic _decodeJsonString(String raw) => jsonDecode(raw);

  static Future<dynamic> _handleResponse(
    http.Response response, {
    bool hadAuthToken = false,
    String? endpoint,
  }) async {
    lastStatusCode = response.statusCode;
    try {
      final raw = response.body;
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          (response.statusCode == 204 || raw.trim().isEmpty)) {
        lastError = null;
        return <String, dynamic>{'ok': true};
      }
      final body = (raw.length > 16384 && testHttpClient == null)
          ? await compute(_decodeJsonString, raw)
          : jsonDecode(raw);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        lastError = null;
        if (body is Map && body.containsKey('data')) {
          return body['data'];
        }
        return body;
      } else {
        final msg = body is Map && body['message'] != null ? body['message'] : 'Request error';
        lastError = msg.toString();
        debugPrint('[ApiService] Response status ${response.statusCode}: $msg');
        final isAuthRoute = _isAuthRoute(endpoint);
        if (response.statusCode == 401 && hadAuthToken && !isAuthRoute) {
          onUnauthorized?.call();
        }
        return null;
      }
    } catch (e) {
      debugPrint('[ApiService] jsonDecode error: $e');
      lastError = 'Server error. Please try again.';
      return null;
    }
  }
}
