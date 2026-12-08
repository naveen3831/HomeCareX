import 'package:flutter/foundation.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/provider_lookup.dart';

class WalletProvider extends ChangeNotifier {
  double _balance = 0.0;
  String _selectedWalletFilter = '';
  List<Map<String, dynamic>> _transactions = [];
  bool _isLoadingWallet = false;
  bool _isFetchingWallet = false;

  String _selectedPaymentStatus = '';
  List<Map<String, dynamic>> _payments = [];
  bool _isLoadingPayments = false;
  bool _isFetchingPayments = false;
  bool syncRemote = true;

  double get balance => _balance;
  String get selectedWalletFilter => _selectedWalletFilter;
  List<Map<String, dynamic>> get transactions => List.unmodifiable(_transactions);
  bool get isLoadingWallet => _isLoadingWallet;

  String get selectedPaymentStatus => _selectedPaymentStatus;
  List<Map<String, dynamic>> get payments => List.unmodifiable(_payments);
  bool get isLoadingPayments => _isLoadingPayments;

  List<Map<String, dynamic>> get filteredTransactions {
    if (_selectedWalletFilter.isEmpty) return transactions;
    final target = _selectedWalletFilter.toLowerCase();
    return _transactions
        .where((t) => (t['type']?.toString() ?? '').toLowerCase() == target)
        .toList();
  }

  void setWalletFilter(String filter) {
    if (_selectedWalletFilter != filter) {
      _selectedWalletFilter = filter;
      notifyListeners();
    }
  }

  void setPaymentStatusFilter(String status) {
    final normalized = status.toUpperCase();
    if (_selectedPaymentStatus != normalized) {
      _selectedPaymentStatus = normalized;
      notifyListeners();
    }
  }

  Future<void> fetchWallet({String? filter, bool silent = false}) async {
    if (!syncRemote) return;
    if (_isFetchingWallet) return;
    _isFetchingWallet = true;
    final effectiveFilter = filter ?? _selectedWalletFilter;
    var changed = false;

    if (!silent) {
      _isLoadingWallet = true;
      notifyListeners();
    }

    try {
      String endpoint = ApiConstants.wallet;
      if (effectiveFilter.isNotEmpty) {
        endpoint += '?type=$effectiveFilter';
      }

      final res = await ApiService.get(endpoint);
      if (res is Map) {
        final data = res['data'] ?? res;
        if (data is Map) {
          final balanceNum = data['balance'];
          if (balanceNum is num) {
            final nextBalance = balanceNum.toDouble();
            if (nextBalance != _balance) {
              _balance = nextBalance;
              changed = true;
            }
          }

          List<Map<String, dynamic>>? nextItems;
          final ledger = data['ledger'];
          if (ledger is Map && ledger['items'] is List) {
            nextItems = (ledger['items'] as List)
                .map((e) => Map<String, dynamic>.from(e is Map ? e : {}))
                .toList();
          } else if (data['items'] is List) {
            nextItems = (data['items'] as List)
                .map((e) => Map<String, dynamic>.from(e is Map ? e : {}))
                .toList();
          }

          if (nextItems != null && !jsonDataEquals(nextItems, _transactions)) {
            _transactions = nextItems;
            changed = true;
          }
        }
      }
    } catch (e) {
      debugPrint('[WalletProvider] fetchWallet error: $e');
    } finally {
      _isFetchingWallet = false;
      if (!silent) {
        _isLoadingWallet = false;
      }
      if (!silent || changed) {
        notifyListeners();
      }
    }
  }

  Future<void> topUpWallet(double amount, {bool? syncRemote}) async {
    final shouldSync = syncRemote ?? this.syncRemote;
    if (shouldSync) {
      try {
        await ApiService.post('/wallet/topup/order', {'amount': amount});
      } catch (e) {
        debugPrint('[WalletProvider] topUpWallet remote error: $e');
      }
    }

    _balance += amount;
    _transactions = [
      {
        'id': 'topup_${DateTime.now().millisecondsSinceEpoch}',
        'type': 'credit',
        'amount': amount,
        'description': 'Wallet Top-up',
        'createdAt': DateTime.now().toIso8601String(),
      },
      ..._transactions,
    ];
    notifyListeners();
  }

  Future<void> fetchPayments({String? status, bool silent = false}) async {
    if (!syncRemote) return;
    if (_isFetchingPayments) return;
    _isFetchingPayments = true;
    final effectiveStatus = (status ?? _selectedPaymentStatus).toUpperCase();
    var changed = false;

    if (!silent) {
      _isLoadingPayments = true;
      notifyListeners();
    }

    try {
      String endpoint = ApiConstants.payments;
      if (effectiveStatus.isNotEmpty) {
        endpoint += '?status=$effectiveStatus';
      }

      final res = await ApiService.get(endpoint);
      if (res is Map) {
        final data = res['data'] ?? res;
        List<dynamic>? rawList;
        if (data is Map && data['items'] is List) {
          rawList = data['items'];
        } else if (res['items'] is List) {
          rawList = res['items'];
        } else if (data is List) {
          rawList = data;
        }

        if (rawList != null) {
          final nextList = rawList
              .map((e) => Map<String, dynamic>.from(e is Map ? e : {}))
              .toList();
          if (!jsonDataEquals(nextList, _payments)) {
            _payments = nextList;
            changed = true;
          }
        }
      }
    } catch (e) {
      debugPrint('[WalletProvider] fetchPayments error: $e');
    } finally {
      _isFetchingPayments = false;
      if (!silent) {
        _isLoadingPayments = false;
      }
      if (!silent || changed) {
        notifyListeners();
      }
    }
  }

  void applyRealtimeWalletUpdate(
    Map<String, dynamic> payload, {
    bool? syncLedger,
  }) {
    var changed = false;
    final rawBalance = payload['balance'] ?? payload['availableBalance'];
    if (rawBalance is num) {
      final next = rawBalance.toDouble();
      if (next != _balance) {
        _balance = next;
        changed = true;
      }
    }
    if (payload['transaction'] is Map) {
      final tx = Map<String, dynamic>.from(payload['transaction'] as Map);
      final txId = tx['id']?.toString();
      if (txId == null || !_transactions.any((t) => t['id']?.toString() == txId)) {
        _transactions = [tx, ..._transactions];
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
    if ((syncLedger ?? true) && syncRemote) {
      fetchWallet(silent: true);
    }
  }

  void reset() {
    _balance = 0.0;
    _selectedWalletFilter = '';
    _transactions = [];
    _selectedPaymentStatus = '';
    _payments = [];
    _isLoadingWallet = false;
    _isLoadingPayments = false;
    notifyListeners();
  }
}
