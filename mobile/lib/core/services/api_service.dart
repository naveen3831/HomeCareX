import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';
import 'storage_service.dart';

class ApiService {
  static String? lastError;
  static int? lastStatusCode;
  static String? _activeBaseUrl;
  static VoidCallback? onUnauthorized;
  static VoidCallback? onNetworkError;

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

  /// Probes `/health` on [candidateUrl] (or auto-detect candidates if null)
  /// without triggering global offline navigation.
  static Future<({bool ok, String? resolvedUrl, String message})> testConnection({
    String? candidateUrl,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final candidates = (candidateUrl != null && candidateUrl.trim().isNotEmpty)
        ? [ApiConstants.tryNormalizeBaseUrl(candidateUrl) ?? candidateUrl.trim()]
        : ApiConstants.candidateBaseUrls;

    Object? lastErr;
    for (final base in candidates) {
      try {
        final uri = Uri.parse('$base${ApiConstants.health}');
        final response = await http
            .get(uri, headers: const {'Accept': 'application/json'})
            .timeout(timeout);
        if (response.statusCode >= 200 && response.statusCode < 300) {
          _activeBaseUrl = base;
          ApiConstants.setResolvedBaseUrl(base);
          lastError = null;
          return (
            ok: true,
            resolvedUrl: base,
            message: 'Connected to backend at $base',
          );
        }
        lastErr = 'HTTP ${response.statusCode}';
      } catch (e) {
        lastErr = e;
        debugPrint('[ApiService] Health check failed for $base: $e');
      }
    }

    return (
      ok: false,
      resolvedUrl: null,
      message:
          'Could not reach backend (${candidates.join(', ')}). ${lastErr ?? ''}'.trim(),
    );
  }

  static Future<Map<String, String>> _headers([Map<String, String>? extra]) async {
    final token = await StorageService.getToken();
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }
    if (extra != null) {
      headers.addAll(extra);
    }
    return headers;
  }

  static const Duration _timeout = Duration(seconds: 10);

  static Future<dynamic> get(String endpoint) async {
    lastError = null;
    lastStatusCode = null;
    final headers = await _headers();
    final hadAuthToken = headers.containsKey('Authorization');
    final candidates = _candidateUrls;

    for (int i = 0; i < candidates.length; i++) {
      final base = candidates[i];
      try {
        final uri = Uri.parse('$base$endpoint');
        final response = await http.get(uri, headers: headers).timeout(_timeout);
        final res = _handleResponse(
          response,
          hadAuthToken: hadAuthToken,
          endpoint: endpoint,
        );
        if (response.statusCode >= 200 && response.statusCode < 500) {
          _activeBaseUrl = base;
          ApiConstants.setResolvedBaseUrl(base);
        }
        return res;
      } catch (e) {
        debugPrint('[ApiService] GET $base$endpoint failed: $e');
        if (i == candidates.length - 1) {
          lastError ??= 'Cannot connect to server. Please check your network connection.';
          onNetworkError?.call();
          return null;
        }
      }
    }
    return null;
  }

  static Future<dynamic> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    lastError = null;
    lastStatusCode = null;
    final reqHeaders = await _headers(headers);
    final hadAuthToken = reqHeaders.containsKey('Authorization');
    final encoded = jsonEncode(body);
    final candidates = _candidateUrls;

    for (int i = 0; i < candidates.length; i++) {
      final base = candidates[i];
      try {
        final uri = Uri.parse('$base$endpoint');
        final response = await http
            .post(uri, headers: reqHeaders, body: encoded)
            .timeout(timeout ?? _timeout);
        final res = _handleResponse(
          response,
          hadAuthToken: hadAuthToken,
          endpoint: endpoint,
        );
        if (response.statusCode >= 200 && response.statusCode < 500) {
          _activeBaseUrl = base;
          ApiConstants.setResolvedBaseUrl(base);
        }
        return res;
      } catch (e) {
        debugPrint('[ApiService] POST $base$endpoint failed: $e');
        if (i == candidates.length - 1) {
          lastError ??= 'Cannot connect to server. Please check your network connection.';
          onNetworkError?.call();
          return null;
        }
      }
    }
    return null;
  }

  static Future<dynamic> patch(String endpoint, Map<String, dynamic> body) async {
    lastError = null;
    lastStatusCode = null;
    final headers = await _headers();
    final hadAuthToken = headers.containsKey('Authorization');
    final encoded = jsonEncode(body);
    final candidates = _candidateUrls;

    for (int i = 0; i < candidates.length; i++) {
      final base = candidates[i];
      try {
        final uri = Uri.parse('$base$endpoint');
        final response = await http.patch(uri, headers: headers, body: encoded).timeout(_timeout);
        final res = _handleResponse(
          response,
          hadAuthToken: hadAuthToken,
          endpoint: endpoint,
        );
        if (response.statusCode >= 200 && response.statusCode < 500) {
          _activeBaseUrl = base;
          ApiConstants.setResolvedBaseUrl(base);
        }
        return res;
      } catch (e) {
        debugPrint('[ApiService] PATCH $base$endpoint failed: $e');
        if (i == candidates.length - 1) {
          lastError ??= 'Cannot connect to server. Please check your network connection.';
          onNetworkError?.call();
          return null;
        }
      }
    }
    return null;
  }

  static Future<dynamic> delete(String endpoint) async {
    lastError = null;
    lastStatusCode = null;
    final headers = await _headers();
    final hadAuthToken = headers.containsKey('Authorization');
    final candidates = _candidateUrls;

    for (int i = 0; i < candidates.length; i++) {
      final base = candidates[i];
      try {
        final uri = Uri.parse('$base$endpoint');
        final response = await http.delete(uri, headers: headers).timeout(_timeout);
        final res = _handleResponse(
          response,
          hadAuthToken: hadAuthToken,
          endpoint: endpoint,
        );
        if (response.statusCode >= 200 && response.statusCode < 500) {
          _activeBaseUrl = base;
          ApiConstants.setResolvedBaseUrl(base);
        }
        return res;
      } catch (e) {
        debugPrint('[ApiService] DELETE $base$endpoint failed: $e');
        if (i == candidates.length - 1) {
          lastError ??= 'Cannot connect to server. Please check your network connection.';
          onNetworkError?.call();
          return null;
        }
      }
    }
    return null;
  }

  static dynamic _handleResponse(
    http.Response response, {
    bool hadAuthToken = false,
    String? endpoint,
  }) {
    lastStatusCode = response.statusCode;
    try {
      final body = jsonDecode(response.body);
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
        final isAuthRoute = endpoint != null &&
            (endpoint.contains('/auth/login') || endpoint.contains('/auth/register'));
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
