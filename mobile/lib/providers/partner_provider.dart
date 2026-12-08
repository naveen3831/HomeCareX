import 'package:flutter/foundation.dart';
import '../core/constants/api_constants.dart';
import '../core/services/api_service.dart';
import '../core/utils/provider_lookup.dart';

class PartnerProvider extends ChangeNotifier {
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isOnline = false;
  bool? _onboardingApproved;
  bool syncRemote = true;
  String? _gateMessage;
  int _availabilityMutationEpoch = 0;

  Map<String, dynamic> _dashboard = {};
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _jobs = [];
  List<Map<String, dynamic>> _completedJobs = [];
  List<Map<String, dynamic>> _notifications = [];
  Map<String, dynamic> _partnerProfile = {};
  Map<String, dynamic> _serviceArea = {};

  final List<Map<String, dynamic>> _workingHours = defaultWorkingHours();
  final Set<String> _blackoutDates = {};
  List<Map<String, dynamic>> _blackoutItems = [];

  Map<String, dynamic> _earningsSummary = {};
  List<Map<String, dynamic>> _earningsItems = [];
  Map<String, dynamic> _earningsTotals = {};
  double _walletBalance = 0;

  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isOnline => _isOnline;
  bool? get onboardingApproved => _onboardingApproved;
  String? get gateMessage => _gateMessage;
  Map<String, dynamic> get dashboard => _dashboard;
  List<Map<String, dynamic>> get requests => _requests;
  List<Map<String, dynamic>> get jobs => _jobs;
  List<Map<String, dynamic>> get completedJobs => _completedJobs;
  List<Map<String, dynamic>> get notifications => _notifications;
  Map<String, dynamic> get partnerProfile => _partnerProfile;
  Map<String, dynamic> get serviceArea => _serviceArea;
  List<Map<String, dynamic>> get workingHours => _workingHours;
  Set<String> get blackoutDates => _blackoutDates;
  List<Map<String, dynamic>> get blackoutItems => List.unmodifiable(_blackoutItems);
  Map<String, dynamic> get earningsSummary => _earningsSummary;
  List<Map<String, dynamic>> get earningsItems => _earningsItems;
  Map<String, dynamic> get earningsTotals => _earningsTotals;
  double get walletBalance => _walletBalance;
  String get serviceAreaSummary =>
      extractServiceAreaSummary(_serviceArea, _partnerProfile);

  static List<Map<String, dynamic>> defaultWorkingHours() => [
        {'day': 'monday', 'label': 'Monday', 'short': 'MO', 'enabled': true, 'start': '09:00', 'end': '18:00'},
        {'day': 'tuesday', 'label': 'Tuesday', 'short': 'TU', 'enabled': true, 'start': '09:00', 'end': '18:00'},
        {'day': 'wednesday', 'label': 'Wednesday', 'short': 'WE', 'enabled': true, 'start': '09:00', 'end': '18:00'},
        {'day': 'thursday', 'label': 'Thursday', 'short': 'TH', 'enabled': true, 'start': '09:00', 'end': '18:00'},
        {'day': 'friday', 'label': 'Friday', 'short': 'FR', 'enabled': true, 'start': '09:00', 'end': '18:00'},
        {'day': 'saturday', 'label': 'Saturday', 'short': 'SA', 'enabled': true, 'start': '09:00', 'end': '18:00'},
        {'day': 'sunday', 'label': 'Sunday', 'short': 'SU', 'enabled': false, 'start': '09:00', 'end': '18:00'},
      ];

  /// Normalizes backend `{ day, start, end, off }` (and legacy `isAvailable`/`startTime`/`endTime`)
  /// into UI working-hours maps.
  static List<Map<String, dynamic>> parseWorkingHours(
    List<Map<String, dynamic>> current,
    dynamic rawWorkingHours,
  ) {
    final nextHours = current.map((e) => Map<String, dynamic>.from(e)).toList();
    if (rawWorkingHours is! List || rawWorkingHours.isEmpty) {
      return nextHours;
    }
    final serverHours = rawWorkingHours.whereType<Map>().toList();
    for (final item in nextHours) {
      final match = serverHours.cast<Map?>().firstWhere(
            (s) =>
                s != null &&
                s['day']?.toString().toLowerCase() == item['day'],
            orElse: () => null,
          );
      if (match != null) {
        if (match.containsKey('off')) {
          item['enabled'] = match['off'] != true;
        } else {
          item['enabled'] =
              match['isAvailable'] ?? match['enabled'] ?? item['enabled'];
        }
        final start = match['start'] ?? match['startTime'];
        if (start != null && start.toString().isNotEmpty) {
          item['start'] = start.toString();
        }
        final end = match['end'] ?? match['endTime'];
        if (end != null && end.toString().isNotEmpty) {
          item['end'] = end.toString();
        }
      }
    }
    return nextHours;
  }

  /// Validates a 7-day working-hours schedule against backend rules.
  /// Returns `null` when valid or a user-facing error message.
  static String? validateWorkingHours(List<Map<String, dynamic>> hours) {
    if (hours.length != 7) {
      return 'All 7 days of the week are required.';
    }
    final days = hours.map((d) => d['day']?.toString()).toSet();
    if (days.length != 7) {
      return 'Each day must appear exactly once.';
    }
    final hhmmRegex = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    for (final w in hours) {
      final start = (w['start'] ?? '09:00').toString();
      final end = (w['end'] ?? '18:00').toString();
      if (!hhmmRegex.hasMatch(start) || !hhmmRegex.hasMatch(end)) {
        final label = (w['label'] ?? w['day'] ?? 'Day').toString();
        return '$label: Use valid 24-hour times.';
      }
      if (w['enabled'] == true) {
        final startMins = _hhmmToMinutes(start);
        final endMins = _hhmmToMinutes(end);
        if (endMins <= startMins) {
          final label = (w['label'] ?? w['day'] ?? 'Day').toString();
          return '$label: End time must be after start time.';
        }
      }
    }
    return null;
  }

  static int _hhmmToMinutes(String hhmm) {
    final parts = hhmm.split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '0') ?? 0;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
    return h * 60 + m;
  }

  void _replaceWorkingHours(List<Map<String, dynamic>> nextHours) {
    for (var i = 0; i < _workingHours.length && i < nextHours.length; i++) {
      _workingHours[i] = Map<String, dynamic>.from(nextHours[i]);
    }
  }

  /// Formats UI working hours into the strict backend `PATCH /partner/availability` schema.
  static List<Map<String, dynamic>> serializeWorkingHours(
    List<Map<String, dynamic>> hours,
  ) {
    return hours
        .map((w) => {
              'day': w['day'],
              'start': (w['start'] ?? '09:00').toString(),
              'end': (w['end'] ?? '18:00').toString(),
              'off': w['enabled'] != true,
            })
        .toList();
  }

  /// Parses `/partner/blackout-dates` response into normalized items and YYYY-MM-DD date set.
  static ({Set<String> dates, List<Map<String, dynamic>> items}) parseBlackouts(
    dynamic res,
  ) {
    final raw = _parseList(res, 'blackouts');
    final items = <Map<String, dynamic>>[];
    final dates = <String>{};
    for (final row in raw) {
      final dateStr = (row['date'] ?? '').toString().trim();
      if (dateStr.isEmpty) continue;
      final normalizedDate = dateStr.split('T').first;
      dates.add(normalizedDate);
      items.add({
        'id': (row['id'] ?? row['_id'] ?? '').toString(),
        'date': normalizedDate,
        'reason': (row['reason'] ?? '').toString(),
      });
    }
    items.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return (dates: dates, items: items);
  }

  /// Extracts partner wallet balance from `/partner/wallet` (`available`) or legacy payloads.
  static double extractWalletBalance(dynamic walletRes) {
    if (walletRes is! Map) return 0;
    return _numVal(
      walletRes['available'] ??
          walletRes['balance'] ??
          walletRes['availableBalance'],
    ).toDouble();
  }

  /// Resolves the best display summary for the partner's configured service area.
  static String extractServiceAreaSummary(
    Map<String, dynamic> serviceArea,
    Map<String, dynamic> partnerProfile,
  ) {
    final explicit = (partnerProfile['serviceArea'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;

    if (serviceArea.isNotEmpty) {
      final base = serviceArea['baseLocation'];
      final label = base is Map ? (base['label'] ?? '').toString().trim() : '';
      final cities = serviceArea['cities'] is List
          ? (serviceArea['cities'] as List)
              .map((c) => c.toString().trim())
              .where((c) => c.isNotEmpty)
              .toList()
          : <String>[];
      final radius = serviceArea['radiusKm'];
      if (label.isNotEmpty) {
        return radius != null ? '$label ($radius km)' : label;
      }
      if (cities.isNotEmpty) {
        return radius != null
            ? '${cities.join(', ')} ($radius km)'
            : cities.join(', ');
      }
    }

    final joined = partnerProfile['joined'];
    if (joined is Map && joined['address'] is Map) {
      final city = (joined['address']['city'] ?? '').toString().trim();
      if (city.isNotEmpty) return city;
    }
    return '';
  }

  void setOnboardingApproved(bool value) {
    if (_onboardingApproved != value) {
      _onboardingApproved = value;
      notifyListeners();
    }
  }

  Future<bool> checkOnboardingApproved() async {
    if (!syncRemote) return _onboardingApproved ?? true;
    try {
      final res = await ApiService.get(ApiConstants.partnerOnboarding);
      if (res is Map) {
        final approved = res['approved'] == true;
        _onboardingApproved = approved;
        return approved;
      }
    } catch (e) {
      debugPrint('[PartnerProvider] checkOnboardingApproved error: $e');
    }
    return false;
  }

  static List<Map<String, dynamic>> _parseList(dynamic res, [String? nestedKey]) {
    if (res is List) {
      return res
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (res is Map) {
      final candidate = nestedKey != null
          ? (res[nestedKey] ?? res['items'] ?? res['data'])
          : (res['items'] ?? res['jobs'] ?? res['requests'] ?? res['data']);
      if (candidate is List) {
        return candidate
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return [];
  }

  static num _numVal(dynamic v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? 0;
    return 0;
  }

  Future<void> fetchDashboardData({
    bool silent = false,
    bool isAuthenticated = true,
  }) async {
    if (!isAuthenticated || !syncRemote) {
      if (!silent) {
        _isLoading = false;
        _gateMessage = null;
        notifyListeners();
      }
      return;
    }
    if (_isRefreshing) return;

    _isRefreshing = true;
    final startAvailEpoch = _availabilityMutationEpoch;
    if (!silent) {
      _isLoading = true;
      _gateMessage = null;
      notifyListeners();
    }

    var changed = false;
    try {
      final results = await Future.wait([
        ApiService.get(ApiConstants.partnerDashboard),
        ApiService.get(ApiConstants.partnerJobRequests),
        ApiService.get(ApiConstants.partnerJobs),
        ApiService.get('${ApiConstants.partnerJobs}?scope=completed'),
        ApiService.get(ApiConstants.partnerProfile),
        ApiService.get(ApiConstants.partnerAvailability),
        ApiService.get(ApiConstants.partnerEarningsSummary),
        ApiService.get('${ApiConstants.partnerEarnings}?page=1&limit=50'),
        ApiService.get(ApiConstants.partnerWallet),
        ApiService.get(ApiConstants.partnerNotifications),
        ApiService.get(ApiConstants.partnerBlackoutDates),
        ApiService.get(ApiConstants.partnerServiceArea),
      ]);

      final dashRes = results[0];
      final reqRes = results[1];
      final jobsRes = results[2];
      final completedRes = results[3];
      final profileRes = results[4];
      final availRes = results[5];
      final earnSummaryRes = results[6];
      final earnLedgerRes = results[7];
      final walletRes = results[8];
      final notifRes = results[9];
      final blackoutRes = results[10];
      final areaRes = results[11];

      if (!silent) {
        _gateMessage = (dashRes == null && ApiService.lastError != null)
            ? ApiService.lastError
            : null;
      }

      if (dashRes is Map) {
        _onboardingApproved = true;
      }

      final nextDash = dashRes is Map ? Map<String, dynamic>.from(dashRes) : _dashboard;
      if (dashRes is Map && !jsonDataEquals(nextDash, _dashboard)) {
        _dashboard = nextDash;
        changed = true;
      }

      if (reqRes != null) {
        final nextReq = _parseList(reqRes, 'requests');
        if (!jsonDataEquals(nextReq, _requests)) {
          _requests = nextReq;
          changed = true;
        }
      }

      if (jobsRes != null) {
        final nextJobs = _parseList(jobsRes, 'jobs');
        if (!jsonDataEquals(nextJobs, _jobs)) {
          _jobs = nextJobs;
          changed = true;
        }
      }

      if (completedRes != null) {
        final nextCompleted = _parseList(completedRes, 'jobs');
        if (!jsonDataEquals(nextCompleted, _completedJobs)) {
          _completedJobs = nextCompleted;
          changed = true;
        }
      }

      if (notifRes is List) {
        final nextNotif = notifRes
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (!jsonDataEquals(nextNotif, _notifications)) {
          _notifications = nextNotif;
          changed = true;
        }
      }

      if (profileRes is Map) {
        final nextProfile = Map<String, dynamic>.from(profileRes);
        if (!jsonDataEquals(nextProfile, _partnerProfile)) {
          _partnerProfile = nextProfile;
          changed = true;
        }
      }

      if (earnSummaryRes is Map) {
        final nextSummary = Map<String, dynamic>.from(earnSummaryRes);
        if (!jsonDataEquals(nextSummary, _earningsSummary)) {
          _earningsSummary = nextSummary;
          changed = true;
        }
      }

      if (earnLedgerRes is Map) {
        final nextItems = earnLedgerRes['items'] is List
            ? (earnLedgerRes['items'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];
        final nextTotals = earnLedgerRes['totals'] is Map
            ? Map<String, dynamic>.from(earnLedgerRes['totals'])
            : <String, dynamic>{};
        if (!jsonDataEquals(nextItems, _earningsItems) ||
            !jsonDataEquals(nextTotals, _earningsTotals)) {
          _earningsItems = nextItems;
          _earningsTotals = nextTotals;
          changed = true;
        }
      }

      if (walletRes is Map) {
        final nextBal = extractWalletBalance(walletRes);
        if (nextBal != _walletBalance) {
          _walletBalance = nextBal;
          changed = true;
        }
      }

      if (availRes is Map && _availabilityMutationEpoch == startAvailEpoch) {
        final nextOnline = availRes['isOnline'] == true ||
            availRes['online'] == true ||
            availRes['available'] == true;
        if (nextOnline != _isOnline) {
          _isOnline = nextOnline;
          changed = true;
        }
        if (availRes['workingHours'] is List &&
            (availRes['workingHours'] as List).isNotEmpty) {
          final nextHours =
              parseWorkingHours(_workingHours, availRes['workingHours']);
          if (!jsonDataEquals(nextHours, _workingHours)) {
            _replaceWorkingHours(nextHours);
            changed = true;
          }
        }
      }

      if (blackoutRes != null) {
        final parsed = parseBlackouts(blackoutRes);
        if (!jsonDataEquals(parsed.items, _blackoutItems)) {
          _blackoutItems = parsed.items;
          _blackoutDates
            ..clear()
            ..addAll(parsed.dates);
          changed = true;
        }
      }

      if (areaRes is Map) {
        final nextArea = Map<String, dynamic>.from(areaRes);
        if (!jsonDataEquals(nextArea, _serviceArea)) {
          _serviceArea = nextArea;
          changed = true;
        }
      }
    } catch (e) {
      debugPrint('[PartnerProvider] fetchDashboardData error: $e');
    } finally {
      _isRefreshing = false;
      if (!silent) {
        _isLoading = false;
      }
      if (!silent || changed) {
        notifyListeners();
      }
    }
  }

  void setOnlineLocally(bool value) {
    _availabilityMutationEpoch++;
    if (_isOnline != value) {
      _isOnline = value;
      notifyListeners();
    }
  }

  Future<String?> toggleOnline(
    bool value, {
    required bool isAuthenticated,
  }) async {
    final prev = _isOnline;
    _availabilityMutationEpoch++;
    _isOnline = value;
    notifyListeners();

    if (!isAuthenticated || !syncRemote) return null;

    final res = await ApiService.patch(ApiConstants.partnerAvailability, {
      'isOnline': value,
    });
    if (res == null) {
      _availabilityMutationEpoch++;
      _isOnline = prev;
      notifyListeners();
      return ApiService.lastError ?? 'Could not update online status.';
    }

    if (res is Map) {
      final serverOnline = res['isOnline'] ?? res['online'] ?? res['available'];
      if (serverOnline is bool && serverOnline != _isOnline) {
        _isOnline = serverOnline;
      }
      if (res['workingHours'] is List &&
          (res['workingHours'] as List).isNotEmpty) {
        _replaceWorkingHours(
          parseWorkingHours(_workingHours, res['workingHours']),
        );
      }
      notifyListeners();
    }
    return null;
  }

  Future<String?> toggleWorkingDay(
    int index, {
    required bool isAuthenticated,
  }) async {
    if (index < 0 || index >= _workingHours.length) return null;
    final prev = _workingHours[index]['enabled'] == true;
    _availabilityMutationEpoch++;
    _workingHours[index]['enabled'] = !prev;
    notifyListeners();

    if (!isAuthenticated || !syncRemote) return null;

    final res = await ApiService.patch(ApiConstants.partnerAvailability, {
      'workingHours': serializeWorkingHours(_workingHours),
    });
    if (res == null) {
      _availabilityMutationEpoch++;
      _workingHours[index]['enabled'] = prev;
      notifyListeners();
      return ApiService.lastError ?? 'Could not update working hours.';
    }
    if (res is Map && res['workingHours'] is List) {
      _replaceWorkingHours(
        parseWorkingHours(_workingHours, res['workingHours']),
      );
      notifyListeners();
    }
    return null;
  }

  Future<String?> saveWorkingHours(
    List<Map<String, dynamic>> nextHours, {
    required bool isAuthenticated,
  }) async {
    final validationError = validateWorkingHours(nextHours);
    if (validationError != null) return validationError;

    final snapshot =
        _workingHours.map((e) => Map<String, dynamic>.from(e)).toList();
    _availabilityMutationEpoch++;
    _replaceWorkingHours(nextHours);
    notifyListeners();

    if (!isAuthenticated || !syncRemote) return null;

    final res = await ApiService.patch(ApiConstants.partnerAvailability, {
      'workingHours': serializeWorkingHours(_workingHours),
    });
    if (res == null) {
      _availabilityMutationEpoch++;
      _replaceWorkingHours(snapshot);
      notifyListeners();
      return ApiService.lastError ?? 'Could not update working hours.';
    }
    if (res is Map && res['workingHours'] is List) {
      _replaceWorkingHours(
        parseWorkingHours(_workingHours, res['workingHours']),
      );
      notifyListeners();
    }
    return null;
  }

  Future<String?> addBlackoutDate(
    String date,
    String reason, {
    required bool isAuthenticated,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      return 'Please enter a reason for the day off.';
    }
    if (!isAuthenticated || !syncRemote) {
      _blackoutDates.add(date);
      _blackoutItems = [
        ..._blackoutItems.where((b) => b['date'] != date),
        {'id': '', 'date': date, 'reason': trimmedReason},
      ]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
      notifyListeners();
      return null;
    }

    final res = await ApiService.post(ApiConstants.partnerBlackoutDates, {
      'date': date,
      'reason': trimmedReason,
    });
    if (res is Map) {
      final nextDate = (res['date'] ?? date).toString().split('T').first;
      _blackoutDates.add(nextDate);
      _blackoutItems = [
        ..._blackoutItems.where((b) => b['date'] != nextDate),
        {
          'id': (res['id'] ?? res['_id'] ?? '').toString(),
          'date': nextDate,
          'reason': (res['reason'] ?? trimmedReason).toString(),
        },
      ]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
      notifyListeners();
      return null;
    }
    return ApiService.lastError ?? 'Could not add day off.';
  }

  Future<String?> removeBlackoutDate(
    String date, {
    String? id,
    required bool isAuthenticated,
  }) async {
    if (isAuthenticated && syncRemote && id != null && id.isNotEmpty) {
      final res = await ApiService.delete(
        '${ApiConstants.partnerBlackoutDates}/$id',
      );
      if (res == null) {
        return ApiService.lastError ?? 'Could not remove day off.';
      }
    }
    _blackoutDates.remove(date);
    _blackoutItems = _blackoutItems
        .where((b) => b['date'] != date && (id == null || id.isEmpty || b['id'] != id))
        .toList();
    notifyListeners();
    return null;
  }

  Future<String?> updateProfile({
    required String name,
    required String phone,
    required bool isAuthenticated,
  }) async {
    if (isAuthenticated && syncRemote) {
      final res = await ApiService.patch(ApiConstants.partnerProfile, {
        'name': name,
        'phone': phone,
      });
      if (res == null) {
        return ApiService.lastError ?? 'Could not update profile.';
      }
      if (res is Map) {
        _partnerProfile = {
          ..._partnerProfile,
          ...Map<String, dynamic>.from(res),
        };
      }
    }
    _partnerProfile = {
      ..._partnerProfile,
      'name': name,
      'phone': phone,
    };
    notifyListeners();
    return null;
  }

  void setServiceAreaSummary(String summary, [Map<String, dynamic>? areaData]) {
    _partnerProfile = {
      ..._partnerProfile,
      'serviceArea': summary,
    };
    if (areaData != null) {
      _serviceArea = Map<String, dynamic>.from(areaData);
    }
    notifyListeners();
  }

  Future<void> markNotificationRead(String id) async {
    final nowIso = DateTime.now().toIso8601String();
    _notifications = _notifications.map((n) {
      if ((n['id'] ?? n['_id']).toString() == id) {
        return {...n, 'readAt': nowIso};
      }
      return n;
    }).toList();
    notifyListeners();
    if (syncRemote) {
      await ApiService.patch('${ApiConstants.partnerNotifications}/$id/read', {});
    }
  }

  Future<void> markAllNotificationsRead() async {
    final nowIso = DateTime.now().toIso8601String();
    _notifications = _notifications
        .map((n) => n['readAt'] == null ? {...n, 'readAt': nowIso} : n)
        .toList();
    notifyListeners();
    if (syncRemote) {
      await ApiService.patch('${ApiConstants.partnerNotifications}/read-all', {});
    }
  }

  void applyRealtimeJobsUpdate(Map<String, dynamic> payload) {
    fetchDashboardData(silent: true);
  }

  void applyRealtimeWalletUpdate(Map<String, dynamic> payload) {
    final bal =
        payload['available'] ?? payload['balance'] ?? payload['availableBalance'];
    if (bal != null) {
      final next = _numVal(bal).toDouble();
      if (next != _walletBalance) {
        _walletBalance = next;
        notifyListeners();
      }
    }
    fetchDashboardData(silent: true);
  }

  void applyRealtimeNotification(Map<String, dynamic> payload) {
    final id = payload['id']?.toString();
    if (id == null ||
        !_notifications.any((n) => n['id']?.toString() == id)) {
      _notifications = [Map<String, dynamic>.from(payload), ..._notifications];
      notifyListeners();
    }
  }

  void reset() {
    _isLoading = false;
    _isRefreshing = false;
    _isOnline = false;
    _onboardingApproved = null;
    _availabilityMutationEpoch++;
    _gateMessage = null;
    _dashboard = {};
    _requests = [];
    _jobs = [];
    _completedJobs = [];
    _notifications = [];
    _partnerProfile = {};
    _serviceArea = {};
    _replaceWorkingHours(defaultWorkingHours());
    _blackoutDates.clear();
    _blackoutItems = [];
    _earningsSummary = {};
    _earningsItems = [];
    _earningsTotals = {};
    _walletBalance = 0;
    notifyListeners();
  }
}
