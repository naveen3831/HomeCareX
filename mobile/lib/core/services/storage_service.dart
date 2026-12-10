import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_model.dart';

class StorageService {
  static const String _keyToken = 'auth_token';
  static const String _keyRefreshToken = 'auth_refresh_token';
  static const String _keyUser = 'auth_user';
  static const String _keyLoggedOut = 'is_logged_out';
  static const String _keyOnboarding = 'onboarding_completed';
  static const String _keyBookings = 'cached_bookings';
  static const String _keyNotifications = 'cached_notifications';
  static const String _keyAddresses = 'cached_addresses';
  static const String _keySelectedAddressId = 'selected_address_id';
  static const String _keyCustomBaseUrl = 'custom_api_base_url';
  static const String _keyFcmToken = 'fcm_push_token';

  static final Map<String, dynamic> _memoryCache = {};

  static Future<SharedPreferences?> _getPrefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('[StorageService] SharedPreferences error: $e');
      return null;
    }
  }

  static Future<void> saveToken(String token) async {
    _memoryCache[_keyToken] = token;
    final prefs = await _getPrefs();
    await prefs?.setString(_keyToken, token);
  }

  static Future<String?> getToken() async {
    if (_memoryCache.containsKey(_keyToken)) {
      return _memoryCache[_keyToken] as String?;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyToken);
    if (val != null) _memoryCache[_keyToken] = val;
    return val;
  }

  static Future<void> saveRefreshToken(String token) async {
    _memoryCache[_keyRefreshToken] = token;
    final prefs = await _getPrefs();
    await prefs?.setString(_keyRefreshToken, token);
  }

  static Future<String?> getRefreshToken() async {
    if (_memoryCache.containsKey(_keyRefreshToken)) {
      return _memoryCache[_keyRefreshToken] as String?;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyRefreshToken);
    if (val != null) _memoryCache[_keyRefreshToken] = val;
    return val;
  }

  static Future<void> saveUser(UserModel user) async {
    _memoryCache[_keyUser] = user.toJson();
    final prefs = await _getPrefs();
    await prefs?.setString(_keyUser, jsonEncode(user.toJson()));
  }

  static Future<UserModel?> getUser() async {
    if (_memoryCache.containsKey(_keyUser)) {
      final cached = _memoryCache[_keyUser];
      if (cached is Map<String, dynamic>) {
        return UserModel.fromJson(cached);
      }
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyUser);
    if (val != null) {
      try {
        final map = jsonDecode(val) as Map<String, dynamic>;
        _memoryCache[_keyUser] = map;
        return UserModel.fromJson(map);
      } catch (e) {
        debugPrint('[StorageService] parse user error: $e');
      }
    }
    return null;
  }

  static void clearCache() {
    _memoryCache.clear();
  }

  static Future<void> clearAuth() async {
    _memoryCache.remove(_keyToken);
    _memoryCache.remove(_keyRefreshToken);
    _memoryCache.remove(_keyUser);
    final prefs = await _getPrefs();
    await prefs?.remove(_keyToken);
    await prefs?.remove(_keyRefreshToken);
    await prefs?.remove(_keyUser);
  }

  static Future<void> setLoggedOut(bool loggedOut) async {
    _memoryCache[_keyLoggedOut] = loggedOut;
    final prefs = await _getPrefs();
    await prefs?.setBool(_keyLoggedOut, loggedOut);
  }

  static bool isLoggedOutSync() {
    if (_memoryCache.containsKey(_keyLoggedOut)) {
      return (_memoryCache[_keyLoggedOut] as bool?) ?? false;
    }
    return false;
  }

  static Future<bool> isLoggedOut() async {
    if (_memoryCache.containsKey(_keyLoggedOut)) {
      return (_memoryCache[_keyLoggedOut] as bool?) ?? false;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getBool(_keyLoggedOut) ?? false;
    _memoryCache[_keyLoggedOut] = val;
    return val;
  }

  static Future<bool> isOnboardingCompleted() async {
    if (_memoryCache.containsKey(_keyOnboarding)) {
      return (_memoryCache[_keyOnboarding] as bool?) ?? false;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getBool(_keyOnboarding) ?? false;
    _memoryCache[_keyOnboarding] = val;
    return val;
  }

  static Future<void> resetOnboarding() async {
    await setOnboardingCompleted(false);
  }

  static Future<void> setOnboardingCompleted([bool completed = true]) async {
    _memoryCache[_keyOnboarding] = completed;
    final prefs = await _getPrefs();
    await prefs?.setBool(_keyOnboarding, completed);
  }

  static Future<void> saveBookings(List<Map<String, dynamic>> bookings) async {
    _memoryCache[_keyBookings] = bookings;
    final prefs = await _getPrefs();
    await prefs?.setString(_keyBookings, jsonEncode(bookings));
  }

  static Future<List<Map<String, dynamic>>> getBookings() async {
    if (_memoryCache.containsKey(_keyBookings)) {
      final cached = _memoryCache[_keyBookings];
      if (cached is List) {
        return cached.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyBookings);
    if (val != null) {
      try {
        final list = jsonDecode(val) as List;
        final res = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _memoryCache[_keyBookings] = res;
        return res;
      } catch (e) {
        debugPrint('[StorageService] parse bookings error: $e');
      }
    }
    return [];
  }

  static Future<void> saveNotifications(List<Map<String, dynamic>> notifications) async {
    _memoryCache[_keyNotifications] = notifications;
    final prefs = await _getPrefs();
    await prefs?.setString(_keyNotifications, jsonEncode(notifications));
  }

  static Future<List<Map<String, dynamic>>> getNotifications() async {
    if (_memoryCache.containsKey(_keyNotifications)) {
      final cached = _memoryCache[_keyNotifications];
      if (cached is List) {
        return cached.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyNotifications);
    if (val != null) {
      try {
        final list = jsonDecode(val) as List;
        final res = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _memoryCache[_keyNotifications] = res;
        return res;
      } catch (e) {
        debugPrint('[StorageService] parse notifications error: $e');
      }
    }
    return [];
  }

  static Future<void> saveAddresses(List<Map<String, dynamic>> addresses) async {
    _memoryCache[_keyAddresses] = addresses;
    final prefs = await _getPrefs();
    await prefs?.setString(_keyAddresses, jsonEncode(addresses));
  }

  static Future<List<Map<String, dynamic>>> getAddresses() async {
    if (_memoryCache.containsKey(_keyAddresses)) {
      final cached = _memoryCache[_keyAddresses];
      if (cached is List) {
        return cached.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyAddresses);
    if (val != null) {
      try {
        final list = jsonDecode(val) as List;
        final res = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _memoryCache[_keyAddresses] = res;
        return res;
      } catch (e) {
        debugPrint('[StorageService] parse addresses error: $e');
      }
    }
    return [];
  }

  static Future<void> saveSelectedAddressId(String id) async {
    _memoryCache[_keySelectedAddressId] = id;
    final prefs = await _getPrefs();
    await prefs?.setString(_keySelectedAddressId, id);
  }

  static Future<String?> getSelectedAddressId() async {
    if (_memoryCache.containsKey(_keySelectedAddressId)) {
      return _memoryCache[_keySelectedAddressId] as String?;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keySelectedAddressId);
    if (val != null) _memoryCache[_keySelectedAddressId] = val;
    return val;
  }

  static Future<void> saveCustomBaseUrl(String? url) async {
    final trimmed = url?.trim();
    final prefs = await _getPrefs();
    if (trimmed == null || trimmed.isEmpty) {
      _memoryCache.remove(_keyCustomBaseUrl);
      await prefs?.remove(_keyCustomBaseUrl);
      return;
    }
    _memoryCache[_keyCustomBaseUrl] = trimmed;
    await prefs?.setString(_keyCustomBaseUrl, trimmed);
  }

  static Future<String?> getCustomBaseUrl() async {
    if (_memoryCache.containsKey(_keyCustomBaseUrl)) {
      return _memoryCache[_keyCustomBaseUrl] as String?;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyCustomBaseUrl);
    if (val != null && val.trim().isNotEmpty) {
      _memoryCache[_keyCustomBaseUrl] = val.trim();
      return val.trim();
    }
    return null;
  }

  static Future<void> saveFcmToken(String? token) async {
    final trimmed = token?.trim();
    final prefs = await _getPrefs();
    if (trimmed == null || trimmed.isEmpty) {
      _memoryCache.remove(_keyFcmToken);
      await prefs?.remove(_keyFcmToken);
      return;
    }
    _memoryCache[_keyFcmToken] = trimmed;
    await prefs?.setString(_keyFcmToken, trimmed);
  }

  static Future<String?> getFcmToken() async {
    if (_memoryCache.containsKey(_keyFcmToken)) {
      return _memoryCache[_keyFcmToken] as String?;
    }
    final prefs = await _getPrefs();
    final val = prefs?.getString(_keyFcmToken);
    if (val != null && val.trim().isNotEmpty) {
      _memoryCache[_keyFcmToken] = val.trim();
      return val.trim();
    }
    return null;
  }
}
