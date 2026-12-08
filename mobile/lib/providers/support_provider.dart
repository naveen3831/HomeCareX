import 'package:flutter/foundation.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/provider_lookup.dart';

class SupportProvider extends ChangeNotifier {
  List<Map<String, dynamic>> _tickets = [];
  String _selectedStatus = 'All statuses';
  bool _isLoading = false;
  bool _isFetching = false;
  bool syncRemote = true;
  final Map<String, List<Map<String, dynamic>>> _messagesByTicket = {};

  List<Map<String, dynamic>> get tickets => List.unmodifiable(_tickets);
  String get selectedStatus => _selectedStatus;
  bool get isLoading => _isLoading;

  List<Map<String, dynamic>> messagesForTicket(String ticketId) {
    return List.unmodifiable(_messagesByTicket[ticketId] ?? const []);
  }

  void setSelectedStatus(String status) {
    if (_selectedStatus != status) {
      _selectedStatus = status;
      notifyListeners();
    }
  }

  Future<void> fetchTickets({bool silent = false}) async {
    if (!syncRemote) return;
    if (_isFetching) return;
    _isFetching = true;
    var changed = false;

    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final res = await ApiService.get(ApiConstants.tickets);
      List<dynamic>? rawItems;
      if (res is Map) {
        final items = res['items'] ?? res['data'];
        if (items is List) rawItems = items;
      } else if (res is List) {
        rawItems = res;
      }

      if (rawItems != null) {
        final nextTickets = rawItems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (!jsonDataEquals(nextTickets, _tickets)) {
          _tickets = nextTickets;
          changed = true;
        }
      }
    } catch (e) {
      debugPrint('[SupportProvider] fetchTickets error: $e');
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

  Future<bool> createTicket(Map<String, dynamic> payload) async {
    try {
      final res = await ApiService.post(ApiConstants.tickets, payload);
      if (res is Map) {
        final created = Map<String, dynamic>.from(
          res['ticket'] is Map ? res['ticket'] as Map : res,
        );
        _tickets = [created, ..._tickets];
        notifyListeners();
      } else {
        await fetchTickets(silent: true);
      }
      return true;
    } catch (e) {
      debugPrint('[SupportProvider] createTicket error: $e');
      return false;
    }
  }

  void applyRealtimeTicketUpdate(Map<String, dynamic> payload) {
    final ticketId = (payload['ticketId'] ?? payload['id'] ?? '').toString();
    if (ticketId.isEmpty) {
      fetchTickets(silent: true);
      return;
    }

    final idx = _tickets.indexWhere(
      (t) => (t['id'] ?? t['_id'] ?? '').toString() == ticketId,
    );
    if (idx != -1) {
      final updated = Map<String, dynamic>.from(_tickets[idx]);
      if (payload['status'] != null) updated['status'] = payload['status'];
      if (payload['updatedAt'] != null) {
        updated['updatedAt'] = payload['updatedAt'];
      }
      _tickets = List<Map<String, dynamic>>.from(_tickets)..[idx] = updated;
      notifyListeners();
    } else {
      fetchTickets(silent: true);
    }
  }

  void applyRealtimeTicketMessage(Map<String, dynamic> payload) {
    final ticketId = (payload['ticketId'] ?? '').toString();
    if (ticketId.isEmpty) return;

    final list = List<Map<String, dynamic>>.from(
      _messagesByTicket[ticketId] ?? const [],
    );
    final msgId = (payload['id'] ?? '').toString();
    if (msgId.isEmpty ||
        !list.any((m) => (m['id'] ?? '').toString() == msgId)) {
      list.add(Map<String, dynamic>.from(payload));
      _messagesByTicket[ticketId] = list;
      notifyListeners();
    }
  }

  void reset() {
    _tickets = [];
    _selectedStatus = 'All statuses';
    _isLoading = false;
    _messagesByTicket.clear();
    notifyListeners();
  }
}
