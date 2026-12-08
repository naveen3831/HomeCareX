import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../constants/api_constants.dart';
import 'api_service.dart';
import 'storage_service.dart';

class RealtimeEvent {
  final String name;
  final Map<String, dynamic> payload;

  const RealtimeEvent(this.name, [this.payload = const {}]);
}

/// Manages the authenticated Socket.IO connection for live booking, tracking,
/// wallet, notification, support-ticket, review, and partner job updates.
class RealtimeSocketService extends ChangeNotifier {
  RealtimeSocketService._internal();

  static final RealtimeSocketService instance = RealtimeSocketService._internal();

  static const List<String> _forwardedEvents = [
    'notification:new',
    'booking:updated',
    'booking:extra_charge',
    'booking:message',
    'tracking:status',
    'tracking:location',
    'tracking:snapshot',
    'wallet:updated',
    'partner:jobs_updated',
    'ticket:updated',
    'ticket:message',
    'review:updated',
  ];

  final StreamController<RealtimeEvent> _eventController =
      StreamController<RealtimeEvent>.broadcast();

  io.Socket? _socket;
  String? _currentOrigin;
  String? _activeToken;
  bool _isConnected = false;
  bool _isReauthInFlight = false;

  /// Can be disabled in tests when verifying UI via [debugEmitEvent] without
  /// opening real network sockets.
  bool enableLiveSocket = true;

  final Set<String> _joinedBookingIds = <String>{};
  final Set<String> _joinedTrackingIds = <String>{};

  Stream<RealtimeEvent> get events => _eventController.stream;
  bool get isConnected => _isConnected;
  String? get currentOrigin => _currentOrigin;
  String? get activeToken => _activeToken;
  Set<String> get joinedBookingIds => Set.unmodifiable(_joinedBookingIds);
  Set<String> get joinedTrackingIds => Set.unmodifiable(_joinedTrackingIds);

  static Map<String, dynamic> _normalizePayload(dynamic raw) {
    if (raw is Map<String, dynamic>) return Map<String, dynamic>.from(raw);
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    if (raw == null) return const {};
    return <String, dynamic>{'data': raw};
  }

  /// Connects (or reconnects if origin/token changed) when a valid token exists.
  Future<void> connect({String? token, String? origin}) async {
    if (!enableLiveSocket) return;

    final isLoggedOut = await StorageService.isLoggedOut();
    if (isLoggedOut) {
      disconnect();
      return;
    }

    var resolvedToken = token ?? await StorageService.getToken();
    if (resolvedToken == null || resolvedToken.trim().isEmpty) {
      disconnect();
      return;
    }

    if (ApiService.isTokenExpiringSoon(resolvedToken)) {
      final refreshed = await ApiService.refreshSession();
      if (refreshed) {
        resolvedToken = await StorageService.getToken();
      }
    }

    if (resolvedToken == null || resolvedToken.trim().isEmpty) {
      disconnect();
      return;
    }

    final resolvedOrigin = origin ?? ApiConstants.socketBaseUrl;
    if (_socket != null &&
        _currentOrigin == resolvedOrigin &&
        _activeToken == resolvedToken) {
      if (!_isConnected) {
        _socket!.connect();
      }
      return;
    }

    _disposeSocket();
    _currentOrigin = resolvedOrigin;
    _activeToken = resolvedToken;

    final socket = io.io(
      resolvedOrigin,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(999999)
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(10000)
          .setAuth({'token': resolvedToken})
          .setExtraHeaders({'Authorization': 'Bearer $resolvedToken'})
          .build(),
    );

    socket.onConnect((_) {
      _isConnected = true;
      _rejoinRooms();
      _dispatch('socket:connected', const {});
      notifyListeners();
    });

    socket.onDisconnect((_) {
      _isConnected = false;
      notifyListeners();
    });

    socket.onConnectError((err) {
      _isConnected = false;
      notifyListeners();
      unawaited(_handleConnectError(err));
    });

    for (final eventName in _forwardedEvents) {
      socket.on(eventName, (raw) {
        _dispatch(eventName, _normalizePayload(raw));
      });
    }

    _socket = socket;
    socket.connect();
  }

  Future<void> _handleConnectError(dynamic err) async {
    if (_isReauthInFlight) return;
    final text = err?.toString() ?? '';
    final isAuthError = text.contains('INVALID_ACCESS_TOKEN') ||
        text.contains('NO_ACCESS_TOKEN') ||
        text.toLowerCase().contains('jwt expired');
    if (!isAuthError) return;

    _isReauthInFlight = true;
    try {
      final refreshed = await ApiService.refreshSession();
      if (refreshed) {
        final nextToken = await StorageService.getToken();
        if (nextToken != null && nextToken.isNotEmpty) {
          await updateAuthToken(nextToken);
        }
      }
    } finally {
      _isReauthInFlight = false;
    }
  }

  /// Updates the active Socket.IO token after REST token rotation.
  Future<void> updateAuthToken(String newToken) async {
    if (newToken.trim().isEmpty) return;
    final previous = _activeToken;
    _activeToken = newToken;
    if (_socket == null) return;

    _socket!.auth = {'token': newToken};
    if (!_isConnected || previous != newToken) {
      final origin = _currentOrigin ?? ApiConstants.socketBaseUrl;
      await connect(token: newToken, origin: origin);
    }
  }

  void _rejoinRooms() {
    final socket = _socket;
    if (socket == null || !_isConnected) return;
    for (final id in _joinedBookingIds) {
      socket.emit('booking:join', {'bookingId': id});
    }
    for (final id in _joinedTrackingIds) {
      _emitTrackingJoin(socket, id);
    }
  }

  void _emitTrackingJoin(io.Socket socket, String bookingId) {
    socket.emitWithAck(
      'tracking:join',
      {'bookingId': bookingId},
      ack: (dynamic response) {
        final map = _normalizePayload(response);
        if (map['ok'] == true && map['snapshot'] != null) {
          final snapshot = _normalizePayload(map['snapshot']);
          snapshot.putIfAbsent('bookingId', () => bookingId);
          _dispatch('tracking:snapshot', snapshot);
        }
      },
    );
  }

  void joinBooking(String bookingId) {
    if (bookingId.trim().isEmpty) return;
    _joinedBookingIds.add(bookingId);
    final socket = _socket;
    if (socket != null && _isConnected) {
      socket.emit('booking:join', {'bookingId': bookingId});
    }
  }

  void leaveBooking(String bookingId) {
    _joinedBookingIds.remove(bookingId);
    final socket = _socket;
    if (socket != null && _isConnected) {
      socket.emit('booking:leave', {'bookingId': bookingId});
    }
  }

  void joinTracking(String bookingId) {
    if (bookingId.trim().isEmpty) return;
    _joinedTrackingIds.add(bookingId);
    final socket = _socket;
    if (socket != null && _isConnected) {
      _emitTrackingJoin(socket, bookingId);
    }
  }

  void leaveTracking(String bookingId) {
    _joinedTrackingIds.remove(bookingId);
    final socket = _socket;
    if (socket != null && _isConnected) {
      socket.emit('tracking:leave', {'bookingId': bookingId});
    }
  }

  void _dispatch(String name, Map<String, dynamic> payload) {
    if (!_eventController.isClosed) {
      _eventController.add(RealtimeEvent(name, payload));
    }
  }

  @visibleForTesting
  void debugEmitEvent(String name, [Map<String, dynamic> payload = const {}]) {
    _dispatch(name, Map<String, dynamic>.from(payload));
  }

  @visibleForTesting
  void debugSetConnected(bool connected) {
    _isConnected = connected;
    notifyListeners();
  }

  void _disposeSocket() {
    final socket = _socket;
    _socket = null;
    _isConnected = false;
    if (socket != null) {
      try {
        socket.clearListeners();
        socket.disconnect();
        socket.dispose();
      } catch (e) {
        debugPrint('[RealtimeSocketService] dispose error: $e');
      }
    }
  }

  void disconnect() {
    _activeToken = null;
    _currentOrigin = null;
    _joinedBookingIds.clear();
    _joinedTrackingIds.clear();
    _disposeSocket();
    notifyListeners();
  }
}
