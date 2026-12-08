import 'package:flutter/foundation.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/provider_lookup.dart';

class ReviewProvider extends ChangeNotifier {
  List<Map<String, dynamic>> _pendingReviews = [];
  List<Map<String, dynamic>> _myReviews = [];
  bool _isLoading = false;
  bool _isFetching = false;
  bool _isSubmitting = false;
  bool syncRemote = true;

  List<Map<String, dynamic>> get pendingReviews =>
      List.unmodifiable(_pendingReviews);
  List<Map<String, dynamic>> get myReviews => List.unmodifiable(_myReviews);
  bool get isLoading => _isLoading;
  bool get isSubmitting => _isSubmitting;

  Future<void> fetchReviews({bool silent = false}) async {
    if (!syncRemote) return;
    if (_isFetching) return;
    _isFetching = true;
    var changed = false;

    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final results = await Future.wait([
        ApiService.get(ApiConstants.reviewsPending),
        ApiService.get(ApiConstants.reviews),
      ]);

      final pendingRes = results[0];
      final myRes = results[1];

      if (pendingRes is List) {
        final nextPending = pendingRes
            .map((item) => Map<String, dynamic>.from(item is Map ? item : {}))
            .toList();
        if (!jsonDataEquals(nextPending, _pendingReviews)) {
          _pendingReviews = nextPending;
          changed = true;
        }
      }

      if (myRes is List) {
        final nextMy = myRes
            .map((item) => Map<String, dynamic>.from(item is Map ? item : {}))
            .toList();
        if (!jsonDataEquals(nextMy, _myReviews)) {
          _myReviews = nextMy;
          changed = true;
        }
      }
    } catch (e) {
      debugPrint('[ReviewProvider] fetchReviews error: $e');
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

  Future<bool> submitReview({
    required String bookingId,
    required String serviceName,
    required int rating,
    required List<String> tags,
    String? comment,
  }) async {
    _isSubmitting = true;
    notifyListeners();

    final payload = <String, dynamic>{
      'rating': rating,
      'tags': tags,
      if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
    };

    try {
      await ApiService.post('/bookings/$bookingId/review', payload);
      _pendingReviews = _pendingReviews
          .where((item) =>
              (item['bookingId'] ?? item['id'] ?? '').toString() != bookingId)
          .toList();
      _myReviews = [
        {
          'bookingId': bookingId,
          'serviceName': serviceName,
          'rating': rating,
          'tags': tags,
          if (comment != null && comment.trim().isNotEmpty)
            'comment': comment.trim(),
          'createdAt': DateTime.now().toIso8601String(),
        },
        ..._myReviews,
      ];
      _isSubmitting = false;
      notifyListeners();
      fetchReviews(silent: true);
      return true;
    } catch (e) {
      debugPrint('[ReviewProvider] submitReview error: $e');
      _isSubmitting = false;
      notifyListeners();
      return false;
    }
  }

  void applyRealtimeReviewUpdate(Map<String, dynamic> payload) {
    fetchReviews(silent: true);
  }

  void reset() {
    _pendingReviews = [];
    _myReviews = [];
    _isLoading = false;
    _isSubmitting = false;
    notifyListeners();
  }
}
