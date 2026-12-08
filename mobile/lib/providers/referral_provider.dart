import 'package:flutter/foundation.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/provider_lookup.dart';

class ReferralProvider extends ChangeNotifier {
  int _friendsInvited = 0;
  int _firstBookingsCompleted = 0;
  double _walletRewardsCredited = 0.0;
  List<Map<String, dynamic>> _entries = [];
  bool _isLoading = false;
  bool _isFetching = false;
  bool syncRemote = true;

  int get friendsInvited => _friendsInvited;
  int get firstBookingsCompleted => _firstBookingsCompleted;
  double get walletRewardsCredited => _walletRewardsCredited;
  List<Map<String, dynamic>> get entries => List.unmodifiable(_entries);
  bool get isLoading => _isLoading;

  Future<void> fetchReferrals({bool silent = false}) async {
    if (!syncRemote) return;
    if (_isFetching) return;
    _isFetching = true;
    var changed = false;

    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final res = await ApiService.get(ApiConstants.referrals);
      if (res is Map) {
        final stats = res['stats'];
        if (stats is Map) {
          final invited = (stats['invited'] is num)
              ? (stats['invited'] as num).toInt()
              : _friendsInvited;
          final completed = (stats['completed'] is num)
              ? (stats['completed'] as num).toInt()
              : _firstBookingsCompleted;
          final paise = stats['rewardsPaise'];
          final rewards =
              (paise is num) ? paise.toDouble() / 100.0 : _walletRewardsCredited;

          if (invited != _friendsInvited ||
              completed != _firstBookingsCompleted ||
              rewards != _walletRewardsCredited) {
            _friendsInvited = invited;
            _firstBookingsCompleted = completed;
            _walletRewardsCredited = rewards;
            changed = true;
          }
        }

        if (res['entries'] is List) {
          final nextEntries = (res['entries'] as List)
              .map((e) => Map<String, dynamic>.from(e is Map ? e : {}))
              .toList();
          if (!jsonDataEquals(nextEntries, _entries)) {
            _entries = nextEntries;
            changed = true;
          }
        }
      }
    } catch (e) {
      debugPrint('[ReferralProvider] fetchReferrals error: $e');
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

  void reset() {
    _friendsInvited = 0;
    _firstBookingsCompleted = 0;
    _walletRewardsCredited = 0.0;
    _entries = [];
    _isLoading = false;
    notifyListeners();
  }
}
