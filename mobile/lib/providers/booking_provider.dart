import 'package:flutter/material.dart';
import '../core/models/booking_model.dart';
import '../core/services/api_service.dart';
import '../core/constants/api_constants.dart';
import '../core/services/storage_service.dart';
import '../core/utils/provider_lookup.dart';

class BookingProvider extends ChangeNotifier {
  List<BookingModel> _bookings = [];
  bool _isLoading = false;
  bool _isFetching = false;
  bool syncRemote = true;
  final Map<String, Map<String, dynamic>> _liveTrackingByBooking = {};

  BookingProvider() {
    _loadCachedBookings();
  }

  List<BookingModel> get bookings => _bookings;
  bool get isLoading => _isLoading;

  Map<String, dynamic>? liveTrackingFor(String bookingId) {
    final data = _liveTrackingByBooking[bookingId];
    return data == null ? null : Map.unmodifiable(data);
  }

  List<BookingModel> get activeBookings => _bookings.where((b) {
        final s = b.status.toLowerCase().trim();
        return s != 'completed' && s != 'cancelled' && s != 'refunded';
      }).toList();

  List<BookingModel> get pastBookings => _bookings.where((b) {
        final s = b.status.toLowerCase().trim();
        return s == 'completed' || s == 'cancelled' || s == 'refunded';
      }).toList();

  Future<void> _loadCachedBookings() async {
    try {
      final cached = await StorageService.getBookings();
      if (cached.isNotEmpty) {
        _bookings = cached.map((b) => BookingModel.fromJson(b)).toList();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[BookingProvider] load cached bookings error: $e');
    }
  }

  Future<void> _persistBookings() async {
    try {
      await StorageService.saveBookings(_bookings.map((b) => b.toJson()).toList());
    } catch (e) {
      debugPrint('[BookingProvider] persist bookings error: $e');
    }
  }

  Future<void> fetchBookings({bool silent = false}) async {
    if (!syncRemote) {
      if (_bookings.isEmpty) {
        await _loadCachedBookings();
      }
      return;
    }
    if (_isFetching) return;
    _isFetching = true;
    var changed = false;
    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final res = await ApiService.get('${ApiConstants.bookings}?limit=100&sort=newest');
      if (res is List) {
        final serverBookings = <BookingModel>[];
        for (final item in res) {
          if (item is Map) {
            try {
              serverBookings.add(
                BookingModel.fromJson(Map<String, dynamic>.from(item)),
              );
            } catch (parseErr) {
              debugPrint('[BookingProvider] parse booking error: $parseErr');
            }
          }
        }

        // Preserve locally created bookings that haven't synced to server yet
        final serverIds = serverBookings.map((b) => b.id).toSet();
        final localOnly = _bookings
            .where((b) => b.id.startsWith('BK-') && !serverIds.contains(b.id))
            .toList();

        final nextList = [...localOnly, ...serverBookings];
        final prevJson = _bookings.map((b) => b.toJson()).toList();
        final nextJson = nextList.map((b) => b.toJson()).toList();
        if (!jsonDataEquals(prevJson, nextJson)) {
          _bookings = nextList;
          changed = true;
          await _persistBookings();
        }
      } else if (_bookings.isEmpty) {
        await _loadCachedBookings();
        changed = _bookings.isNotEmpty;
      }
    } catch (e) {
      debugPrint('[BookingProvider] Error: $e');
      if (_bookings.isEmpty) {
        await _loadCachedBookings();
        changed = _bookings.isNotEmpty;
      }
    } finally {
      _isFetching = false;
      if (!silent) {
        _isLoading = false;
      }
      if (!silent || changed) {
        notifyListeners();
      }
    }
  }

  Future<bool> createBooking({
    required List<Map<String, dynamic>> items,
    required String address,
    required DateTime scheduledDate,
    required double totalAmount,
  }) async {
    _isLoading = true;
    notifyListeners();

    // 1. Create a local confirmed booking immediately so My Bookings updates right away
    final serviceTitle = (items.isNotEmpty && items.first['name'] != null)
        ? items.first['name'].toString()
        : 'Home Care Service';
    final serviceId = (items.isNotEmpty && items.first['serviceId'] != null)
        ? items.first['serviceId'].toString()
        : '';
    final qty = (items.isNotEmpty && items.first['quantity'] is num)
        ? (items.first['quantity'] as num).toInt()
        : 1;

    final bookingId = 'BK-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    final localBooking = BookingModel(
      id: bookingId,
      serviceTitle: serviceTitle,
      amount: totalAmount,
      status: 'confirmed',
      scheduledAt: scheduledDate,
      address: address,
      startOtp: (1000 + (DateTime.now().millisecondsSinceEpoch % 9000)).toString(),
    );

    _bookings.insert(0, localBooking);
    await _persistBookings();
    notifyListeners();

    // 2. Sync to backend API if available
    if (syncRemote) {
      try {
        final cachedUser = await StorageService.getUser();
        final resolvedName = (cachedUser?.name.trim().isNotEmpty == true)
            ? cachedUser!.name.trim()
            : 'TATUKULA EDUKONDALU';
        final resolvedEmail = (cachedUser?.email.trim().isNotEmpty == true)
            ? cachedUser!.email.trim()
            : 'tatukulaedukondalu@gmail.com';
        final resolvedPhone = (cachedUser?.phone.trim().isNotEmpty == true)
            ? cachedUser!.phone.trim()
            : '8346167714';
        final slotFromItem = (items.isNotEmpty && items.first['slot'] != null)
            ? items.first['slot'].toString().trim()
            : '';

        final DateTime targetDate = scheduledDate;
        final String rawSlot = slotFromItem.isNotEmpty ? slotFromItem : '10:00-12:00';
        final String normalizedSlot = _normalizeBackendSlot(rawSlot);

        final dateStr =
            "${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}";
        final idemKey = 'mob_${DateTime.now().millisecondsSinceEpoch}';

        final postData = {
          'serviceId': serviceId.isNotEmpty ? serviceId : serviceTitle,
          'quantity': qty,
          'date': dateStr,
          'slot': normalizedSlot,
          'items': items,
          'address': address,
          'customerName': resolvedName,
          'customerEmail': resolvedEmail,
          'customerPhone': resolvedPhone,
          'newAddress': {
            'line1': address.isNotEmpty ? address : 'Flat 402, Sri Sai Nilayam, Madhapur, Hyderabad - 500081',
            'city': 'Hyderabad',
            'state': 'Telangana',
            'pincode': '500081',
            'location': {'lat': 17.4483, 'lng': 78.3915},
          },
          'scheduledAt': scheduledDate.toIso8601String(),
          'totalAmount': totalAmount,
          'idempotencyKey': idemKey,
        };

        dynamic res = await ApiService.post(
          ApiConstants.bookings,
          postData,
          headers: {'Idempotency-Key': idemKey},
        );
        if (res == null) {
          // Retry with next day slot in case selected slot was already full/started
          final tomorrow = DateTime.now().add(const Duration(days: 1));
          final retryDate =
              "${tomorrow.year}-${tomorrow.month.toString().padLeft(2, '0')}-${tomorrow.day.toString().padLeft(2, '0')}";
          final retryKey = 'mob_retry_${DateTime.now().millisecondsSinceEpoch}';
          final retryData = Map<String, dynamic>.from(postData)
            ..['date'] = retryDate
            ..['slot'] = '10:00-12:00'
            ..['idempotencyKey'] = retryKey;
          res = await ApiService.post(
            ApiConstants.bookings,
            retryData,
            headers: {'Idempotency-Key': retryKey},
          );
        }
        if (res != null && res is Map) {
          final serverBooking = BookingModel.fromJson(Map<String, dynamic>.from(res));
          final idx = _bookings.indexWhere((b) => b.id == bookingId);
          if (idx != -1) {
            _bookings[idx] = serverBooking;
          } else {
            _bookings.insert(0, serverBooking);
          }
          await _persistBookings();
        }
      } catch (e) {
        debugPrint('[BookingProvider] createBooking backend sync error: $e');
      }
    }

    _isLoading = false;
    notifyListeners();
    return true;
  }

  String _normalizeBackendSlot(String raw) {
    final cleaned = raw.replaceAll(' ', '');
    if (cleaned == '08:00-10:00' ||
        cleaned == '10:00-12:00' ||
        cleaned == '12:00-14:00' ||
        cleaned == '14:00-16:00' ||
        cleaned == '16:00-18:00' ||
        cleaned == '18:00-20:00') {
      return cleaned;
    }
    if (raw.contains('08:') || raw.contains('09:')) return '08:00-10:00';
    if (raw.contains('10:') || raw.contains('11:')) return '10:00-12:00';
    if (raw.contains('12:') || raw.contains('01:') || raw.contains('13:')) {
      return '12:00-14:00';
    }
    if (raw.contains('02:') || raw.contains('03:') || raw.contains('14:') || raw.contains('15:')) {
      return '14:00-16:00';
    }
    if (raw.contains('04:') || raw.contains('05:') || raw.contains('16:') || raw.contains('17:')) {
      return '16:00-18:00';
    }
    if (raw.contains('06:') || raw.contains('07:') || raw.contains('18:') || raw.contains('19:')) {
      return '18:00-20:00';
    }
    return '10:00-12:00';
  }

  Future<void> markBookingPaid(
    String bookingId, {
    String method = 'Razorpay',
  }) async {
    final isCod = method.toLowerCase() == 'cash' || method.toLowerCase() == 'cod';
    if (!isCod) {
      final idx = _bookings.indexWhere((b) => b.id == bookingId);
      if (idx != -1) {
        _bookings[idx] = _bookings[idx].copyWith(
          paymentStatus: 'paid',
          paymentMethod: method,
        );
        await _persistBookings();
        notifyListeners();
      }
    }

    if (syncRemote && !bookingId.startsWith('BK-')) {
      try {
        final endpoint = isCod ? '/payments/cod' : '/payments/test-simulate';
        final body = isCod
            ? <String, dynamic>{'bookingId': bookingId}
            : <String, dynamic>{
                'bookingId': bookingId,
                'outcome': 'success',
                'bank': 'CNRB',
              };
        final res = await ApiService.post(
          endpoint,
          body,
          timeout: const Duration(seconds: 20),
        );
        if (res != null) {
          await fetchBookings(silent: true);
        }
      } catch (e) {
        debugPrint('[BookingProvider] markBookingPaid backend sync error: $e');
      }
    }
  }

  void applyRealtimeBookingUpdate(Map<String, dynamic> payload) {
    final id = (payload['bookingId'] ?? payload['id'] ?? '').toString();
    if (id.isNotEmpty) {
      final idx = _bookings.indexWhere((b) => b.id == id);
      if (idx != -1) {
        final nextStatus = payload['status']?.toString();
        final nextPartner = payload['partnerName']?.toString();
        final nextPhone = payload['partnerPhone']?.toString();
        final nextAmount = payload['amount'] is num
            ? (payload['amount'] as num).toDouble()
            : null;
        if (nextStatus != null ||
            nextPartner != null ||
            nextPhone != null ||
            nextAmount != null) {
          _bookings[idx] = _bookings[idx].copyWith(
            status: nextStatus,
            partnerName: nextPartner,
            partnerPhone: nextPhone,
            amount: nextAmount,
          );
          _persistBookings();
          notifyListeners();
        }
      }
    }
    if (syncRemote) {
      fetchBookings(silent: true);
    }
  }

  void applyRealtimeTrackingEvent(
    String eventName,
    Map<String, dynamic> payload,
  ) {
    final bookingId = (payload['bookingId'] ?? '').toString();
    if (bookingId.isEmpty) return;

    final current = Map<String, dynamic>.from(
      _liveTrackingByBooking[bookingId] ?? const {},
    );
    current['lastEvent'] = eventName;
    current.addAll(payload);
    _liveTrackingByBooking[bookingId] = current;

    final nextStatus = payload['status']?.toString();
    if (nextStatus != null && nextStatus.isNotEmpty) {
      final idx = _bookings.indexWhere((b) => b.id == bookingId);
      if (idx != -1 && _bookings[idx].status != nextStatus) {
        _bookings[idx] = _bookings[idx].copyWith(status: nextStatus);
        _persistBookings();
      }
    }
    notifyListeners();
  }

  void upsertBookingLocally(BookingModel booking) {
    final idx = _bookings.indexWhere((b) => b.id == booking.id);
    if (idx != -1) {
      _bookings = List<BookingModel>.from(_bookings)..[idx] = booking;
    } else {
      _bookings = [booking, ..._bookings];
    }
    _persistBookings();
    notifyListeners();
  }

  void reset() {
    _bookings = [];
    _isLoading = false;
    _liveTrackingByBooking.clear();
    StorageService.saveBookings(const []);
    notifyListeners();
  }
}

