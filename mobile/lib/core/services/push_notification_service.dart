import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_constants.dart';
import 'api_service.dart';
import 'storage_service.dart';

const String kDefaultPushChannelId = 'homecarex_notifications';
const String kUrgentPushChannelId = 'homecarex_urgent_alerts';

const String _envApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const String _envAppId = String.fromEnvironment('FIREBASE_APP_ID');
const String _envSenderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
const String _envProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const String _envStorageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
const String _envVapidKey = String.fromEnvironment('FIREBASE_VAPID_KEY');

/// Handles FCM messages delivered while the Android/iOS app is backgrounded or terminated.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
  } catch (_) {}

  final ready = await PushNotificationService.ensureFirebaseInitialized();
  if (!ready) return;

  // Data-only messages do not automatically render an OS tray banner; surface one locally.
  if (message.notification == null && message.data.isNotEmpty) {
    await PushNotificationService.instance.showLocalNotificationForRemoteMessage(
      message,
      initializePluginIfNeeded: true,
    );
  }
}

/// Manages Firebase Cloud Messaging initialization, permission state, local banners,
/// token lifecycle sync with the HomeCareX backend, and notification tap routing.
class PushNotificationService {
  PushNotificationService._internal();

  static final PushNotificationService instance = PushNotificationService._internal();

  /// Toggle used by automated tests to skip platform channels cleanly.
  bool enablePush = true;

  /// Invoked when an FCM push arrives while the app is in the foreground.
  Future<void> Function(Map<String, dynamic> payload)? onForegroundMessage;

  /// Invoked when the user taps an FCM/local notification (background, foreground, or cold start).
  Future<void> Function(Map<String, dynamic> payload)? onNotificationTap;

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final LinkedHashSet<String> _seenMessageKeys = LinkedHashSet<String>();

  GlobalKey<NavigatorState>? _navigatorKey;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  StreamSubscription<String>? _tokenRefreshSub;

  bool _initialized = false;
  bool _localPluginInitialized = false;
  bool _firebaseReady = false;
  bool _syncingToken = false;
  String? _lastSyncedToken;
  String? _lastSyncedRole;
  String? _lastSyncedAuthToken;
  Map<String, dynamic>? _pendingTapPayload;

  bool get isFirebaseReady => _firebaseReady;
  GlobalKey<NavigatorState>? get navigatorKey => _navigatorKey;

  /// Builds [FirebaseOptions] when compile-time `--dart-define=FIREBASE_*` values are provided.
  static FirebaseOptions? resolveDartDefineOptions() {
    if (_envApiKey.isEmpty ||
        _envAppId.isEmpty ||
        _envSenderId.isEmpty ||
        _envProjectId.isEmpty) {
      return null;
    }
    return FirebaseOptions(
      apiKey: _envApiKey,
      appId: _envAppId,
      messagingSenderId: _envSenderId,
      projectId: _envProjectId,
      storageBucket: _envStorageBucket.isNotEmpty ? _envStorageBucket : null,
    );
  }

  /// Safely initializes Firebase once using native config (`google-services.json` / plist)
  /// or `--dart-define` options without crashing when Firebase isn't configured yet.
  static Future<bool> ensureFirebaseInitialized() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        return true;
      }

      final options = resolveDartDefineOptions();
      if (kIsWeb && options == null) {
        return false;
      }

      if (options != null) {
        await Firebase.initializeApp(options: options);
      } else {
        await Firebase.initializeApp();
      }
      return Firebase.apps.isNotEmpty;
    } catch (e) {
      debugPrint('[PushNotificationService] Firebase not configured yet: $e');
      return false;
    }
  }

  /// Initializes Firebase Messaging, notification channels, foreground listeners, and launch taps.
  Future<void> initialize({GlobalKey<NavigatorState>? navigatorKey}) async {
    if (navigatorKey != null) {
      _navigatorKey = navigatorKey;
    }
    if (!enablePush) return;

    if (_initialized) {
      _flushPendingTap();
      return;
    }

    _firebaseReady = await ensureFirebaseInitialized();
    if (!_firebaseReady) {
      _initialized = true;
      return;
    }

    try {
      if (!kIsWeb) {
        FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      }

      await _ensureLocalPluginInitialized();

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      _foregroundSub ??= FirebaseMessaging.onMessage.listen((message) {
        unawaited(_handleForegroundRemoteMessage(message));
      });

      _openedAppSub ??= FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final payload = convertRemoteMessageToNotificationPayload(message);
        unawaited(_dispatchNotificationTap(payload));
      });

      // ignore: deprecated_member_use
      _tokenRefreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        unawaited(syncTokenWithBackend(explicitToken: token, force: true));
      });

      final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        _pendingTapPayload = convertRemoteMessageToNotificationPayload(initialMessage);
        _flushPendingTap();
      }

      _initialized = true;
    } catch (e) {
      debugPrint('[PushNotificationService] initialize error: $e');
    }
  }

  Future<void> _ensureLocalPluginInitialized() async {
    if (kIsWeb || _localPluginInitialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
      onDidReceiveNotificationResponse: (response) {
        final rawPayload = response.payload;
        if (rawPayload == null || rawPayload.trim().isEmpty) return;
        try {
          final decoded = jsonDecode(rawPayload);
          if (decoded is Map) {
            unawaited(_dispatchNotificationTap(Map<String, dynamic>.from(decoded)));
          }
        } catch (e) {
          debugPrint('[PushNotificationService] local notification tap parse error: $e');
        }
      },
    );

    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          kDefaultPushChannelId,
          'HomeCareX Notifications',
          description: 'Booking updates, payments, support replies, and partner alerts',
          importance: Importance.high,
        ),
      );
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          kUrgentPushChannelId,
          'HomeCareX Urgent & SOS Alerts',
          description: 'Immediate high-priority safety and SOS operational alerts',
          importance: Importance.max,
        ),
      );
    }

    _localPluginInitialized = true;
  }

  /// Displays a local notification banner for an incoming FCM [RemoteMessage].
  Future<void> showLocalNotificationForRemoteMessage(
    RemoteMessage message, {
    bool initializePluginIfNeeded = false,
  }) async {
    if (kIsWeb) return;
    if (initializePluginIfNeeded) {
      await _ensureLocalPluginInitialized();
    }
    if (!_localPluginInitialized) return;

    final payload = convertRemoteMessageToNotificationPayload(message);
    final title = (payload['title'] ?? 'HomeCareX Notification').toString();
    final body = (payload['body'] ?? '').toString();
    if (title.trim().isEmpty && body.trim().isEmpty) return;

    final dataMap = payload['data'] is Map
        ? Map<String, dynamic>.from(payload['data'] as Map)
        : const <String, dynamic>{};
    final type = (payload['type'] ?? '').toString().toLowerCase();
    final isUrgent = dataMap['priority']?.toString() == 'high' ||
        type == 'sos.alert' ||
        type == 'partner:sos';

    final channelId = isUrgent ? kUrgentPushChannelId : kDefaultPushChannelId;
    final channelName =
        isUrgent ? 'HomeCareX Urgent & SOS Alerts' : 'HomeCareX Notifications';
    final idSeed = (payload['id'] ?? message.messageId ?? DateTime.now().millisecondsSinceEpoch)
        .toString()
        .hashCode;

    await _localNotifications.show(
      id: idSeed & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          importance: isUrgent ? Importance.max : Importance.high,
          priority: isUrgent ? Priority.max : Priority.high,
          channelShowBadge: true,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(payload),
    );
  }

  Future<void> _handleForegroundRemoteMessage(RemoteMessage message) async {
    final payload = convertRemoteMessageToNotificationPayload(message);
    final dedupKey = _dedupKeyFor(payload, message.messageId);
    if (!_rememberSeenKey(dedupKey)) {
      return;
    }

    // On Android, FCM does not display system banners while the app is foregrounded.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await showLocalNotificationForRemoteMessage(message);
      } catch (e) {
        debugPrint('[PushNotificationService] local foreground show error: $e');
      }
    }

    final handler = onForegroundMessage;
    if (handler != null) {
      try {
        await handler(payload);
      } catch (e) {
        debugPrint('[PushNotificationService] onForegroundMessage error: $e');
      }
    }
  }

  Future<void> _dispatchNotificationTap(Map<String, dynamic> payload) async {
    final handler = onNotificationTap;
    if (handler != null) {
      await handler(payload);
      return;
    }
    _pendingTapPayload = payload;
  }

  /// Flushes any queued tap callback once navigation/coordinator listeners are attached.
  void flushPendingTap() => _flushPendingTap();

  @visibleForTesting
  void setPendingTapForTest(Map<String, dynamic> payload) {
    _pendingTapPayload = Map<String, dynamic>.from(payload);
  }

  void _flushPendingTap() {
    final pending = _pendingTapPayload;
    final handler = onNotificationTap;
    if (pending == null || handler == null) return;
    _pendingTapPayload = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(handler(pending));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _rememberSeenKey(String? key) {
    if (key == null || key.isEmpty) return true;
    if (_seenMessageKeys.contains(key)) return false;
    _seenMessageKeys.add(key);
    if (_seenMessageKeys.length > 50) {
      _seenMessageKeys.remove(_seenMessageKeys.first);
    }
    return true;
  }

  String? _dedupKeyFor(Map<String, dynamic> payload, String? messageId) {
    final id = payload['id']?.toString().trim();
    if (id != null && id.isNotEmpty) return 'n:$id';
    final mid = messageId?.trim();
    if (mid != null && mid.isNotEmpty) return 'm:$mid';
    return null;
  }

  /// Queries OS notification permission state for this app.
  Future<AuthorizationStatus> getAuthorizationStatus() async {
    if (!enablePush || !_firebaseReady) {
      return AuthorizationStatus.notDetermined;
    }
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      return settings.authorizationStatus;
    } catch (e) {
      debugPrint('[PushNotificationService] getNotificationSettings error: $e');
      return AuthorizationStatus.notDetermined;
    }
  }

  /// Prompts the user for push notification permission (Android 13+, iOS, Web)
  /// and registers the FCM token with the backend if granted.
  Future<bool> requestPermission({bool syncAfterGrant = true}) async {
    if (!enablePush) return false;
    if (!_firebaseReady) {
      await initialize();
    }
    if (!_firebaseReady) return false;

    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.requestNotificationsPermission();
      }

      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final granted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;

      if (granted && syncAfterGrant) {
        await syncTokenWithBackend(force: true, promptIfNeeded: false);
      }
      return granted;
    } catch (e) {
      debugPrint('[PushNotificationService] requestPermission error: $e');
      return false;
    }
  }

  Future<void> _promptPermissionOnceOnMobile() async {
    if (kIsWeb || !enablePush || !_firebaseReady) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      const key = 'hcx_push_permission_prompted';
      if (prefs.getBool(key) == true) return;
      await prefs.setBool(key, true);

      final status = await getAuthorizationStatus();
      if (status != AuthorizationStatus.authorized &&
          status != AuthorizationStatus.provisional) {
        await requestPermission(syncAfterGrant: false);
      }
    } catch (e) {
      debugPrint('[PushNotificationService] auto permission prompt error: $e');
    }
  }

  /// Retrieves the active FCM registration token when Firebase is configured.
  Future<String?> getDeviceToken() async {
    if (!enablePush || !_firebaseReady) return null;
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken(
        vapidKey: kIsWeb && _envVapidKey.isNotEmpty ? _envVapidKey : null,
      );
      final trimmed = token?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (e) {
      debugPrint('[PushNotificationService] getToken error: $e');
      return null;
    }
  }

  /// Registers the device's FCM token for the authenticated user on the HomeCareX backend.
  Future<bool> syncTokenWithBackend({
    String? explicitToken,
    bool force = false,
    bool promptIfNeeded = true,
  }) async {
    if (!enablePush) return false;
    if (!_firebaseReady) {
      await initialize();
    }
    if (!_firebaseReady || _syncingToken) return false;

    final authToken = await StorageService.getToken();
    final isLoggedOut = await StorageService.isLoggedOut();
    if (isLoggedOut || authToken == null || authToken.trim().isEmpty) {
      return false;
    }

    _syncingToken = true;
    try {
      if (promptIfNeeded && explicitToken == null) {
        await _promptPermissionOnceOnMobile();
      }
      final token = (explicitToken ?? await getDeviceToken())?.trim();
      if (token == null || token.isEmpty) {
        return false;
      }

      final role = _normalizeAppRole(ApiService.getTokenRole(authToken));
      final platform = currentDevicePlatform();

      if (!force &&
          _lastSyncedToken == token &&
          _lastSyncedRole == role &&
          _lastSyncedAuthToken == authToken) {
        return true;
      }

      final response = await ApiService.post(
        ApiConstants.pushToken,
        buildRegistrationBody(
          token: token,
          platform: platform,
          deviceName: currentDeviceLabel(),
        ),
        timeout: const Duration(seconds: 6),
      );

      if (response is Map) {
        _lastSyncedToken = token;
        _lastSyncedRole = role;
        _lastSyncedAuthToken = authToken;
        await StorageService.saveFcmToken(token);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[PushNotificationService] syncTokenWithBackend error: $e');
      return false;
    } finally {
      _syncingToken = false;
    }
  }

  /// Removes this device's FCM token from the backend during logout.
  Future<void> unregisterTokenFromBackend() async {
    final storedToken = await StorageService.getFcmToken();
    final token = (storedToken != null && storedToken.trim().isNotEmpty)
        ? storedToken.trim()
        : await getDeviceToken();

    _lastSyncedToken = null;
    _lastSyncedRole = null;
    _lastSyncedAuthToken = null;

    if (token == null || token.isEmpty) {
      return;
    }

    try {
      final authToken = await StorageService.getToken();
      if (authToken != null && authToken.trim().isNotEmpty) {
        final encoded = Uri.encodeQueryComponent(token);
        await ApiService.delete('${ApiConstants.pushToken}?token=$encoded');
      }
    } catch (e) {
      debugPrint('[PushNotificationService] unregisterTokenFromBackend error: $e');
    } finally {
      await StorageService.saveFcmToken(null);
    }
  }

  /// Returns `web`, `ios`, or `android` for backend registration.
  static String currentDevicePlatform() {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  /// Builds the strict backend POST `/notifications/push-token` request body.
  static Map<String, dynamic> buildRegistrationBody({
    required String token,
    required String platform,
    String? deviceName,
  }) {
    final trimmedName = deviceName?.trim();
    return <String, dynamic>{
      'token': token.trim(),
      'platform': platform,
      if (trimmedName != null && trimmedName.isNotEmpty) 'deviceName': trimmedName,
    };
  }

  /// Returns a concise device label recorded alongside the FCM token.
  static String currentDeviceLabel() {
    if (kIsWeb) return 'Flutter Web';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'iOS Mobile';
    return 'Android Mobile';
  }

  static String? _normalizeAppRole(String? role) {
    switch (role) {
      case 'customer':
      case 'partner':
      case 'admin':
        return role;
      default:
        return null;
    }
  }

  /// Converts an FCM [RemoteMessage] into the shape consumed by [NotificationProvider]
  /// and [PartnerProvider].
  static Map<String, dynamic> convertRemoteMessageToNotificationPayload(
    RemoteMessage message,
  ) {
    return convertRawPushDataToNotificationPayload(
      data: message.data,
      title: message.notification?.title,
      body: message.notification?.body,
      messageId: message.messageId,
      sentTime: message.sentTime,
    );
  }

  /// Pure normalization helper for FCM data + notification fields, usable without platform channels.
  static Map<String, dynamic> convertRawPushDataToNotificationPayload({
    Map<String, dynamic> data = const <String, dynamic>{},
    String? title,
    String? body,
    String? messageId,
    DateTime? sentTime,
  }) {
    String? pickStr(String key) {
      final raw = data[key];
      if (raw == null) return null;
      final str = raw.toString().trim();
      return str.isEmpty ? null : str;
    }

    final nestedData = <String, dynamic>{};
    for (final key in const [
      'bookingId',
      'ticketId',
      'ticketRef',
      'partnerId',
      'refundId',
      'payoutId',
      'stage',
      'link',
      'priority',
      'role',
      'group',
    ]) {
      final val = pickStr(key);
      if (val != null) {
        nestedData[key] = val;
      }
    }

    final resolvedId =
        pickStr('notificationId') ?? pickStr('id') ?? (messageId?.trim() ?? '');
    final resolvedType = pickStr('type') ?? 'system.announcement';
    final resolvedTitle =
        pickStr('title') ?? (title?.trim().isNotEmpty == true ? title!.trim() : null);
    final resolvedBody = pickStr('body') ??
        pickStr('message') ??
        (body?.trim().isNotEmpty == true ? body!.trim() : null);

    if (resolvedTitle != null) {
      nestedData['title'] = resolvedTitle;
    }
    if (resolvedBody != null) {
      nestedData['message'] = resolvedBody;
    }

    return <String, dynamic>{
      'id': resolvedId,
      'type': resolvedType,
      if (resolvedTitle != null) 'title': resolvedTitle,
      if (resolvedBody != null) 'body': resolvedBody,
      'read': false,
      'createdAt': (sentTime ?? DateTime.now()).toUtc().toIso8601String(),
      'data': nestedData,
    };
  }

  /// Determines which in-app destination matches a tapped notification payload.
  static String resolveDestinationFromPayload(
    Map<String, dynamic> payload, {
    required bool isPartner,
  }) {
    final type = (payload['type'] ?? '').toString().toLowerCase();
    final data = payload['data'] is Map
        ? Map<String, dynamic>.from(payload['data'] as Map)
        : const <String, dynamic>{};
    final link = (data['link'] ?? payload['link'] ?? '').toString().toLowerCase();
    final role = (data['role'] ?? '').toString().toLowerCase();

    if (isPartner || role == 'partner' || link.startsWith('/partner')) {
      return 'partner_dashboard';
    }
    if (type.startsWith('ticket.') ||
        data['ticketId'] != null ||
        link.contains('/support')) {
      return 'tickets';
    }
    if (type.startsWith('booking.') ||
        data['bookingId'] != null ||
        link.contains('/bookings')) {
      return 'booking';
    }
    return 'notifications';
  }
}
