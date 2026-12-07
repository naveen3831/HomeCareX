import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/booking_chat_sheet.dart';
import '../auth/login_screen.dart';
import '../settings/server_connection_screen.dart';
import 'partner_services_screen.dart';
import 'partner_service_area_screen.dart';

class PartnerDashboardScreen extends StatefulWidget {
  final bool skipInitialFetch;

  const PartnerDashboardScreen({
    super.key,
    this.skipInitialFetch = false,
  });

  @override
  State<PartnerDashboardScreen> createState() => _PartnerDashboardScreenState();
}

class _PartnerDashboardScreenState extends State<PartnerDashboardScreen>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  bool _isLoading = true;
  bool _isRefreshing = false;
  Timer? _pollTimer;
  bool _isOnline = false;
  bool _togglingOnline = false;
  String? _gateMessage;

  Map<String, dynamic> _dashboard = {};
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _jobs = [];
  List<Map<String, dynamic>> _completedJobs = [];
  List<Map<String, dynamic>> _notifications = [];
  Map<String, dynamic> _partnerProfile = {};

  final List<Map<String, dynamic>> _workingHours = [
    {'day': 'monday', 'label': 'Monday', 'short': 'MO', 'enabled': true, 'start': '09:00', 'end': '18:00'},
    {'day': 'tuesday', 'label': 'Tuesday', 'short': 'TU', 'enabled': true, 'start': '09:00', 'end': '18:00'},
    {'day': 'wednesday', 'label': 'Wednesday', 'short': 'WE', 'enabled': true, 'start': '09:00', 'end': '18:00'},
    {'day': 'thursday', 'label': 'Thursday', 'short': 'TH', 'enabled': true, 'start': '09:00', 'end': '18:00'},
    {'day': 'friday', 'label': 'Friday', 'short': 'FR', 'enabled': true, 'start': '09:00', 'end': '18:00'},
    {'day': 'saturday', 'label': 'Saturday', 'short': 'SA', 'enabled': true, 'start': '09:00', 'end': '18:00'},
    {'day': 'sunday', 'label': 'Sunday', 'short': 'SU', 'enabled': false, 'start': '09:00', 'end': '18:00'},
  ];
  final Set<String> _blackoutDates = {};

  int _jobsFilterIndex = 1; // 0: Requests, 1: Upcoming, 2: Active, 3: Completed
  final TextEditingController _jobsSearchController = TextEditingController();
  String _jobsSearchQuery = '';
  String _jobsSortBy = 'newest';
  String? _mutatingJobId;

  Map<String, dynamic> _earningsSummary = {};
  List<Map<String, dynamic>> _earningsItems = [];
  Map<String, dynamic> _earningsTotals = {};
  double _walletBalance = 0;
  String _earningsPeriod = 'month'; // 'today', 'week', 'month', 'all', 'custom'
  String _earningsStatus = 'all'; // 'all', 'pending', 'settled'
  DateTimeRange? _customEarningsRange;

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _jobsSearchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.skipInitialFetch) {
      _isLoading = false;
    } else {
      _loadDashboardData();
      _pollTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _loadDashboardData(silent: true),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !widget.skipInitialFetch) {
      _loadDashboardData(silent: true);
    }
  }

  Future<void> _loadDashboardData({bool silent = false}) async {
    if (!mounted) return;
    if (_isRefreshing) return;
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) {
      if (!silent) {
        setState(() {
          _isLoading = false;
          _gateMessage = null;
        });
      }
      return;
    }

    _isRefreshing = true;
    if (!silent) {
      setState(() {
        _isLoading = true;
        _gateMessage = null;
      });
    }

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
        ApiService.get(ApiConstants.wallet),
        ApiService.get(ApiConstants.partnerNotifications),
      ]);

      if (!mounted) return;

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

      String? gateMsg;
      if (dashRes == null && ApiService.lastError != null) {
        gateMsg = ApiService.lastError;
      }

      setState(() {
        _dashboard = dashRes is Map ? Map<String, dynamic>.from(dashRes) : {};
        _requests = _parseJobList(reqRes);
        _jobs = _parseJobList(jobsRes);
        _completedJobs = _parseJobList(completedRes);
        if (notifRes is List) {
          _notifications = notifRes
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        _partnerProfile = profileRes is Map ? Map<String, dynamic>.from(profileRes) : {};
        _earningsSummary = earnSummaryRes is Map ? Map<String, dynamic>.from(earnSummaryRes) : {};
        if (earnLedgerRes is Map) {
          _earningsItems = earnLedgerRes['items'] is List
              ? (earnLedgerRes['items'] as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
              : [];
          _earningsTotals = earnLedgerRes['totals'] is Map
              ? Map<String, dynamic>.from(earnLedgerRes['totals'])
              : {};
        }
        if (walletRes is Map) {
          _walletBalance = _numVal(walletRes['balance'] ?? walletRes['availableBalance']).toDouble();
        }
        if (availRes is Map) {
          _isOnline = availRes['isOnline'] == true ||
              availRes['online'] == true ||
              availRes['available'] == true;
          if (availRes['workingHours'] is List && (availRes['workingHours'] as List).isNotEmpty) {
            final serverHours = (availRes['workingHours'] as List).whereType<Map>().toList();
            for (final item in _workingHours) {
              final match = serverHours.cast<Map?>().firstWhere(
                    (s) => s != null && s['day']?.toString().toLowerCase() == item['day'],
                    orElse: () => null,
                  );
              if (match != null) {
                item['enabled'] = match['isAvailable'] ?? match['enabled'] ?? item['enabled'];
                if (match['startTime'] != null) item['start'] = match['startTime'].toString();
                if (match['endTime'] != null) item['end'] = match['endTime'].toString();
              }
            }
          }
        }
        if (!silent) {
          _gateMessage = gateMsg;
          _isLoading = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _gateMessage = ApiService.lastError ?? 'Could not load partner dashboard.';
          _isLoading = false;
        });
      }
    } finally {
      _isRefreshing = false;
    }
  }

  List<Map<String, dynamic>> _parseJobList(dynamic raw) {
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (raw is Map && raw['jobs'] is List) {
      return (raw['jobs'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  Future<void> _toggleOnline(bool value) async {
    final isAuthenticated = context.read<AuthProvider>().isAuthenticated;
    if (!isAuthenticated) {
      setState(() => _isOnline = value);
      return;
    }

    setState(() {
      _togglingOnline = true;
      _isOnline = value;
    });

    final res = await ApiService.patch(ApiConstants.partnerAvailability, {
      'isOnline': value,
    });

    if (!mounted) return;
    setState(() => _togglingOnline = false);
    if (res == null && ApiService.lastError != null) {
      setState(() => _isOnline = !value);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiService.lastError!),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Future<void> _acceptJob(String jobId) async {
    setState(() => _mutatingJobId = jobId);
    final res = await ApiService.post('${ApiConstants.partnerJobs}/$jobId/accept', {});
    if (!mounted) return;
    setState(() => _mutatingJobId = null);

    if (res != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Job accepted! Added to your upcoming schedule.'),
          backgroundColor: Color(0xFF059669),
        ),
      );
      await _loadDashboardData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiService.lastError ?? 'Could not accept job.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Future<void> _rejectJob(String jobId) async {
    setState(() => _mutatingJobId = jobId);
    final res = await ApiService.post('${ApiConstants.partnerJobs}/$jobId/reject', {
      'reason': 'Unavailable at requested slot',
    });
    if (!mounted) return;
    setState(() => _mutatingJobId = null);

    if (res != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Job request declined.'),
          backgroundColor: Color(0xFF475569),
        ),
      );
      await _loadDashboardData();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiService.lastError ?? 'Could not decline job.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Future<void> _handleLogout() async {
    final auth = context.read<AuthProvider>();
    if (auth.isAuthenticated && _isOnline) {
      await ApiService.patch(ApiConstants.partnerAvailability, {
        'isOnline': false,
      });
    }
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _formatInr(num? value) {
    final v = (value ?? 0).round();
    return '₹$v';
  }

  num _numVal(dynamic v, [num fallback = 0]) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? fallback;
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final firstName = (auth.user?.name.trim().isNotEmpty == true)
        ? auth.user!.name.trim().split(' ').first
        : 'Partner';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  _buildDashboardTab(firstName),
                  _buildJobsTab(),
                  _buildAvailabilityTab(),
                  _buildEarningsTab(),
                  _buildProfileTab(auth),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildTopBar() {
    if (_tabIndex >= 1 && _tabIndex <= 4) {
      final title = switch (_tabIndex) {
        1 => 'My Jobs',
        2 => 'Availability',
        3 => 'Earnings',
        _ => 'Profile',
      };
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () => setState(() => _tabIndex = 0),
              icon: const Icon(Icons.arrow_back_rounded, size: 22, color: Color(0xFF0F172A)),
              padding: const EdgeInsets.all(6),
              constraints: const BoxConstraints(),
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF4338CA),
              ),
            ),
            if (_tabIndex == 4) ...[
              const Spacer(),
              IconButton(
                onPressed: () => _showProfileDetailSheet(
                  'Notifications',
                  'You are up to date with all partner notifications.',
                ),
                icon: const Icon(
                  Icons.notifications_none,
                  color: Color(0xFFF97316),
                  size: 22,
                ),
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(),
              ),
            ],
          ],
        ),
      );
    }

    final joined = _partnerProfile['joined'] is Map
        ? Map<String, dynamic>.from(_partnerProfile['joined'])
        : <String, dynamic>{};
    final addr = joined['address'] is Map
        ? Map<String, dynamic>.from(joined['address'])
        : <String, dynamic>{};
    final city = (addr['city'] ?? '').toString().trim();
    final serviceAreaText = city.isNotEmpty ? city : 'Set your service area';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _tabIndex = 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/images/logo.png',
                    height: 24,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.home_rounded, color: Color(0xFFFF9548), size: 22),
                        SizedBox(width: 4),
                        Text(
                          'HOMECAREX',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 12,
                        color: Color(0xFFEA580C),
                      ),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          serviceAreaText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: _togglingOnline ? null : () => _toggleOnline(!_isOnline),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                decoration: BoxDecoration(
                  color: _isOnline ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _isOnline ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _isOnline ? 'Online' : 'Offline',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _isOnline ? const Color(0xFF047857) : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 34,
                      height: 20,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: _isOnline ? const Color(0xFF10B981) : const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AnimatedAlign(
                        duration: const Duration(milliseconds: 200),
                        alignment: _isOnline ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x1F000000),
                                blurRadius: 2,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                onPressed: _showNotificationsSheet,
                tooltip: 'Notifications',
                icon: const Icon(Icons.notifications_none_rounded, size: 22, color: Color(0xFFEA580C)),
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(),
              ),
              if (_unreadNotificationsCount > 0)
                Positioned(
                  right: 2,
                  top: 2,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                      child: Text(
                        _unreadNotificationsCount > 9 ? '9+' : '$_unreadNotificationsCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardTab(String firstName) {
    final earningsMap = _dashboard['earnings'] is Map
        ? Map<String, dynamic>.from(_dashboard['earnings'])
        : <String, dynamic>{};
    final perfMap = _dashboard['performance'] is Map
        ? Map<String, dynamic>.from(_dashboard['performance'])
        : <String, dynamic>{};

    final todayEarn = _numVal(earningsMap['today'] ?? _dashboard['todayEarnings']);
    final weekEarn = _numVal(earningsMap['week']);
    final monthEarn = _numVal(earningsMap['month']);
    final pendingEarn = earningsMap['pending'] != null ? _numVal(earningsMap['pending']) : null;

    final ratingRaw = perfMap['rating'] ?? _dashboard['rating'];
    final rating = ratingRaw != null && _numVal(ratingRaw) > 0 ? _numVal(ratingRaw).toDouble() : null;
    final ratingCount = _numVal(perfMap['ratingCount']).toInt();
    final acceptance = perfMap['acceptanceRate'] ?? _dashboard['acceptanceRate'];
    final completion = perfMap['completionRate'] ?? _dashboard['completionRate'];
    final onTime = perfMap['onTimeRate'];

    final last7Days = (_dashboard['last7Days'] is List)
        ? (_dashboard['last7Days'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_greeting()}, $firstName',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),

            if (!_isOnline)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: Color(0xFFEA580C), size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Go online to receive new job requests.',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF9A3412),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (_gateMessage != null && _dashboard.isEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFC7D2FE)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.verified_user_outlined, color: Color(0xFF4338CA), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _gateMessage!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF312E81),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_notifications.isNotEmpty) ...[
              _buildHomeNotificationsCard(),
              const SizedBox(height: 14),
            ],

            // 1. Incoming Job Request
              if (_requests.isNotEmpty) ...[
                _buildRequestCard(_requests.first),
                if (_requests.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 12),
                    child: InkWell(
                      onTap: () => setState(() {
                        _tabIndex = 1;
                        _jobsFilterIndex = 0;
                      }),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${_requests.length - 1} more pending ${_requests.length - 1 == 1 ? 'request' : 'requests'}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFC2410C),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 12),
              ],

              // 2. Today's Schedule
              _buildSectionCard(
                title: "Today's schedule",
                actionLabel: 'All jobs',
                onAction: () => setState(() {
                  _tabIndex = 1;
                  _jobsFilterIndex = 1;
                }),
                child: _jobs.isEmpty
                    ? Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Nothing booked for today.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                        ),
                      )
                    : Column(
                        children: _jobs.take(3).map((job) => _buildJobListTile(job)).toList(),
                      ),
              ),
              const SizedBox(height: 12),

              // 3. Need help? (SOS + Help)
              _buildHelpSafetyCard(),
              const SizedBox(height: 12),

              // 4. Earnings Summary
              _buildSectionCard(
                title: 'Earnings',
                actionLabel: 'Details',
                onAction: () => setState(() => _tabIndex = 3),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _buildStatBox(
                            label: 'Today',
                            value: _formatInr(todayEarn),
                            highlighted: true,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildStatBox(
                            label: 'This week',
                            value: _formatInr(weekEarn),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildStatBox(
                            label: 'This month',
                            value: _formatInr(monthEarn),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Payout pending',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                          Text(
                            _formatInr(pendingEarn ?? 0),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (last7Days.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _buildMiniEarningsChart(last7Days),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 4. Performance Card
              _buildSectionCard(
                title: 'Performance',
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.star_rounded, color: Color(0xFFF97316), size: 22),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rating == null ? 'No reviews yet' : '${rating.toStringAsFixed(1)} / 5',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              if (rating != null && ratingCount > 0)
                                Text(
                                  '$ratingCount ${ratingCount == 1 ? 'review' : 'reviews'}',
                                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildProgressMeter('Acceptance', acceptance, const Color(0xFF4338CA)),
                    const SizedBox(height: 10),
                    _buildProgressMeter('Completion', completion, const Color(0xFF10B981)),
                    const SizedBox(height: 10),
                    _buildProgressMeter('On time', onTime, const Color(0xFFF97316)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRequestCard(Map<String, dynamic> job) {
    final id = (job['id'] ?? job['_id'] ?? '').toString();
    final service = (job['service'] ?? job['serviceName'] ?? 'Service Request').toString();
    final customer = (job['customer'] ?? job['customerName'] ?? 'Customer').toString();
    final location = (job['location'] ?? job['address'] ?? 'Hyderabad').toString();
    final amount = _numVal(job['amount'] ?? job['partnerEarning']);
    final busy = _mutatingJobId == id;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFED7AA), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFEA580C).withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'NEW JOB REQUEST',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFEA580C),
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              if (amount > 0)
                Text(
                  _formatInr(amount),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            service,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$customer • $location',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => _rejectJob(id),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF475569),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Decline', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: busy ? null : () => _acceptJob(id),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4338CA),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Accept Job', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _extractJobServiceName(Map<String, dynamic> job) {
    final s = job['service'];
    if (s is Map && s['name'] != null) {
      return s['name'].toString();
    }
    return (s ?? job['serviceName'] ?? 'Service').toString();
  }

  String _formatJobSchedule(Map<String, dynamic> job) {
    final raw = (job['scheduledAt'] ?? job['date'] ?? '').toString();
    final slot = (job['slot'] ?? '').toString();
    if (raw.isEmpty) return slot.isNotEmpty ? slot : 'Scheduled';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return slot.isNotEmpty ? '$raw, $slot' : raw;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diffDays = target.difference(today).inDays;

    final String dayLabel;
    if (diffDays == 0) {
      dayLabel = 'Today';
    } else if (diffDays == 1) {
      dayLabel = 'Tomorrow';
    } else {
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      dayLabel = '${dt.day} ${months[dt.month - 1]}';
    }

    final hour24 = dt.hour;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = hour24 >= 12 ? 'pm' : 'am';
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    return '$dayLabel, $hour12:$minute $period';
  }

  String? _resolveJobImageUrl(Map<String, dynamic> job) {
    final raw = (job['imageUrl'] ?? job['image'] ?? '').toString().trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    final origin = ApiConstants.baseUrl.replaceFirst(RegExp(r'/api/v1/?$'), '');
    return raw.startsWith('/') ? '$origin$raw' : '$origin/$raw';
  }

  ({String label, Color bg, Color fg}) _jobStatusStyle(String rawStatus) {
    switch (rawStatus.trim().toLowerCase()) {
      case 'assigned':
      case 'confirmed':
        return (
          label: 'Upcoming',
          bg: const Color(0xFFEFF6FF),
          fg: const Color(0xFF1D4ED8),
        );
      case 'en_route':
        return (
          label: 'En Route',
          bg: const Color(0xFFFFF7ED),
          fg: const Color(0xFFC2410C),
        );
      case 'arrived':
        return (
          label: 'Arrived',
          bg: const Color(0xFFFEF3C7),
          fg: const Color(0xFFB45309),
        );
      case 'in_progress':
      case 'started':
        return (
          label: 'In Progress',
          bg: const Color(0xFFEEF2FF),
          fg: const Color(0xFF4338CA),
        );
      case 'completed':
      case 'rated':
        return (
          label: 'Completed',
          bg: const Color(0xFFECFDF5),
          fg: const Color(0xFF047857),
        );
      default:
        return (
          label: rawStatus.isEmpty
              ? 'Upcoming'
              : rawStatus.replaceAll('_', ' '),
          bg: const Color(0xFFF1F5F9),
          fg: const Color(0xFF475569),
        );
    }
  }

  Widget _buildJobListTile(Map<String, dynamic> job) {
    final service = _extractJobServiceName(job);
    final customer = (job['customer'] ?? job['customerName'] ?? 'Customer').toString();
    final location = (job['location'] ?? job['address'] ?? '').toString();
    final amount = _numVal(job['amount'] ?? job['partnerEarning']);
    final status = (job['status'] ?? '').toString();
    final scheduleText = _formatJobSchedule(job);
    final imageUrl = _resolveJobImageUrl(job);
    final badge = _jobStatusStyle(status);

    return InkWell(
      onTap: () => _openPartnerJobSheet(job),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 68,
              height: 68,
              color: const Color(0xFFEEF2FF),
              child: imageUrl != null
                  ? Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.work_outline_rounded,
                        color: Color(0xFF4338CA),
                        size: 26,
                      ),
                    )
                  : const Icon(
                      Icons.work_outline_rounded,
                      color: Color(0xFF4338CA),
                      size: 26,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        service,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          height: 1.25,
                        ),
                      ),
                    ),
                    if (amount > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        _formatInr(amount),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF4338CA),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 13,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        scheduleText,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                if (location.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.location_on_outlined,
                          size: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          location,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(
                      Icons.person_outline_rounded,
                      size: 13,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        customer,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: badge.bg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: badge.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Future<void> _openPartnerJobSheet(Map<String, dynamic> initialJob) async {
    final jobId = (initialJob['id'] ?? initialJob['_id'] ?? '').toString();
    if (jobId.isEmpty) return;

    Map<String, dynamic> currentJob = Map<String, dynamic>.from(initialJob);
    final otpController = TextEditingController();
    bool submitting = false;
    String? actionError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final status = (currentJob['status'] ?? '').toString().toLowerCase();
            final service = _extractJobServiceName(currentJob);
            final customer =
                (currentJob['customer'] ?? currentJob['customerName'] ?? 'Customer')
                    .toString();
            final location =
                (currentJob['location'] ?? currentJob['address'] ?? '').toString();
            final amount = _numVal(currentJob['amount'] ?? currentJob['partnerEarning']);
            final scheduleText = _formatJobSchedule(currentJob);
            final badge = _jobStatusStyle(status);

            Future<void> runStatusAction({
              required String method,
              required String endpoint,
              required Map<String, dynamic> body,
              required String successMessage,
            }) async {
              setSheetState(() {
                submitting = true;
                actionError = null;
              });

              final dynamic res = method == 'PATCH'
                  ? await ApiService.patch(endpoint, body)
                  : await ApiService.post(endpoint, body);

              if (!mounted || !ctx.mounted) return;

              if (res != null) {
                if (res is Map) {
                  currentJob = Map<String, dynamic>.from(res);
                }
                setSheetState(() => submitting = false);
                await _loadDashboardData(silent: true);
                if (!mounted || !ctx.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(successMessage),
                    backgroundColor: const Color(0xFF15803D),
                  ),
                );
              } else {
                setSheetState(() {
                  submitting = false;
                  actionError = ApiService.lastError ?? 'Could not update job status.';
                });
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          service,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: badge.bg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badge.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: badge.fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.person_outline_rounded, size: 16, color: Color(0xFF64748B)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          customer,
                          style: const TextStyle(fontSize: 13.5, color: Color(0xFF334155)),
                        ),
                      ),
                      if (amount > 0)
                        Text(
                          _formatInr(amount),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined, size: 15, color: Color(0xFF64748B)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          scheduleText,
                          style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  ),
                  if (location.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on_outlined, size: 16, color: Color(0xFF64748B)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            location,
                            style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (actionError != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        actionError!,
                        style: const TextStyle(fontSize: 12.5, color: Color(0xFFDC2626)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  if (status == 'assigned' || status == 'confirmed')
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: submitting
                            ? null
                            : () => runStatusAction(
                                  method: 'PATCH',
                                  endpoint: '/bookings/$jobId/status',
                                  body: {'status': 'en_route'},
                                  successMessage: 'Status updated: On the way to customer.',
                                ),
                        icon: const Icon(Icons.directions_car_outlined),
                        label: Text(submitting ? 'Updating...' : 'On the way to customer'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4338CA),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    )
                  else if (status == 'en_route')
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: submitting
                            ? null
                            : () => runStatusAction(
                                  method: 'PATCH',
                                  endpoint: '/bookings/$jobId/status',
                                  body: {'status': 'arrived'},
                                  successMessage: 'Status updated: Arrived at customer location.',
                                ),
                        icon: const Icon(Icons.where_to_vote_outlined),
                        label: Text(submitting ? 'Updating...' : 'Mark as Arrived'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4338CA),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    )
                  else if (status == 'arrived') ...[
                    TextField(
                      controller: otpController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: InputDecoration(
                        labelText: 'Customer Start Code (OTP)',
                        hintText: 'Enter code from customer',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: submitting
                            ? null
                            : () {
                                final otp = otpController.text.trim();
                                if (otp.isEmpty) {
                                  setSheetState(() {
                                    actionError = 'Please enter the customer start code.';
                                  });
                                  return;
                                }
                                runStatusAction(
                                  method: 'POST',
                                  endpoint: '${ApiConstants.partnerJobs}/$jobId/verify-start',
                                  body: {'otp': otp},
                                  successMessage: 'Service started.',
                                );
                              },
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(submitting ? 'Starting...' : 'Verify OTP & Start Job'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4338CA),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ] else if (status == 'in_progress' || status == 'started')
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: submitting
                            ? null
                            : () => runStatusAction(
                                  method: 'POST',
                                  endpoint: '${ApiConstants.partnerJobs}/$jobId/complete',
                                  body: {},
                                  successMessage: 'Job marked as completed.',
                                ),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: Text(submitting ? 'Completing...' : 'Complete Job'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        BookingChatSheet.show(
                          ctx,
                          bookingId: jobId,
                          peerName: customer,
                          serviceName: service,
                        );
                      },
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                      label: const Text('Chat with customer'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4338CA),
                        side: const BorderSide(color: Color(0xFFC7D2FE)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    otpController.dispose();
  }

  Widget _buildJobsTab() {
    const activeStatuses = {'en_route', 'arrived', 'in_progress', 'started'};
    final activeJobs = _jobs
        .where((j) => activeStatuses.contains((j['status'] ?? '').toString().toLowerCase()))
        .toList();
    final upcomingJobs = _jobs
        .where((j) => !activeStatuses.contains((j['status'] ?? '').toString().toLowerCase()))
        .toList();

    final List<Map<String, dynamic>> rawList = _jobsFilterIndex == 0
        ? _requests
        : _jobsFilterIndex == 1
            ? upcomingJobs
            : _jobsFilterIndex == 2
                ? activeJobs
                : _completedJobs;

    final q = _jobsSearchQuery.trim().toLowerCase();
    final currentList = rawList.where((j) {
      if (q.isEmpty) return true;
      final service = _extractJobServiceName(j).toLowerCase();
      final customer = (j['customer'] ?? j['customerName'] ?? '').toString().toLowerCase();
      final id = (j['id'] ?? j['_id'] ?? '').toString().toLowerCase();
      return service.contains(q) || customer.contains(q) || id.contains(q);
    }).toList();

    if (_jobsSortBy == 'highest') {
      currentList.sort((a, b) => _numVal(b['amount'] ?? b['partnerEarning']).compareTo(_numVal(a['amount'] ?? a['partnerEarning'])));
    }

    final String emptyTitle = _jobsFilterIndex == 0
        ? 'No job requests found'
        : _jobsFilterIndex == 1
            ? 'No upcoming jobs found'
            : _jobsFilterIndex == 2
                ? 'No active jobs found'
                : 'No completed jobs found';

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          // Search input + Filter icon button
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: TextField(
                    controller: _jobsSearchController,
                    onChanged: (val) => setState(() => _jobsSearchQuery = val),
                    style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
                    decoration: InputDecoration(
                      hintText: 'Search by service, customer or ID',
                      hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                      prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF94A3B8)),
                      suffixIcon: _jobsSearchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 17, color: Color(0xFF94A3B8)),
                              onPressed: () {
                                _jobsSearchController.clear();
                                setState(() => _jobsSearchQuery = '');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _showJobsFilterSheet,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _jobsSortBy != 'newest'
                            ? const Color(0xFF4338CA)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Icon(
                      Icons.filter_alt_outlined,
                      size: 20,
                      color: _jobsSortBy != 'newest'
                          ? const Color(0xFF4338CA)
                          : const Color(0xFF475569),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 4-tab segmented pill bar: Requests | Upcoming | Active | Completed
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                _buildFilterChip('Requests', 0),
                _buildFilterChip('Upcoming', 1),
                _buildFilterChip('Active', 2),
                _buildFilterChip('Completed', 3),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (currentList.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEEF2FF),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.access_time_rounded,
                      color: Color(0xFF4338CA),
                      size: 22,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    emptyTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'There are no jobs in this category yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            )
          else
            ...currentList.map((job) {
              if (_jobsFilterIndex == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildRequestCard(job),
                );
              }
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: _buildJobListTile(job),
              );
            }),
        ],
      ),
    );
  }

  void _showJobsFilterSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sort & Filter Jobs',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _jobsSortBy == 'newest' ? Icons.radio_button_checked : Icons.radio_button_off,
                color: const Color(0xFF4338CA),
              ),
              title: const Text('Newest first', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              onTap: () {
                setState(() => _jobsSortBy = 'newest');
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _jobsSortBy == 'highest' ? Icons.radio_button_checked : Icons.radio_button_off,
                color: const Color(0xFF4338CA),
              ),
              title: const Text('Highest earning first', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              onTap: () {
                setState(() => _jobsSortBy = 'highest');
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, int index) {
    final selected = _jobsFilterIndex == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _jobsFilterIndex = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF4338CA) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }

  String get _earningsPeriodLabel {
    switch (_earningsPeriod) {
      case 'today':
        return 'Today';
      case 'week':
        return 'This week';
      case 'month':
        return 'This month';
      case 'custom':
        if (_customEarningsRange != null) {
          final s = _customEarningsRange!.start;
          final e = _customEarningsRange!.end;
          return '${s.day}/${s.month} - ${e.day}/${e.month}';
        }
        return 'Custom';
      case 'all':
      default:
        return 'All time';
    }
  }

  List<Map<String, dynamic>> get _filteredEarningsItems {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(Duration(days: now.weekday - 1));
    final monthStart = DateTime(now.year, now.month, 1);

    return _earningsItems.where((item) {
      final status = (item['status'] ?? '').toString().toLowerCase();
      if (_earningsStatus == 'pending' && status != 'pending') return false;
      if (_earningsStatus == 'settled' && status != 'settled' && status != 'paid' && status != 'paid_out') {
        return false;
      }

      final rawDate = item['earnedAt']?.toString();
      final dt = rawDate != null ? DateTime.tryParse(rawDate)?.toLocal() : null;
      if (_earningsPeriod == 'today' && dt != null && dt.isBefore(todayStart)) {
        return false;
      }
      if (_earningsPeriod == 'week' && dt != null && dt.isBefore(weekStart)) {
        return false;
      }
      if (_earningsPeriod == 'month' && dt != null && dt.isBefore(monthStart)) {
        return false;
      }
      if (_earningsPeriod == 'custom' && _customEarningsRange != null && dt != null) {
        final start = DateTime(
          _customEarningsRange!.start.year,
          _customEarningsRange!.start.month,
          _customEarningsRange!.start.day,
        );
        final end = DateTime(
          _customEarningsRange!.end.year,
          _customEarningsRange!.end.month,
          _customEarningsRange!.end.day,
          23,
          59,
          59,
        );
        if (dt.isBefore(start) || dt.isAfter(end)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _pickCustomEarningsRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: _customEarningsRange ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: now,
          ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customEarningsRange = picked;
      _earningsPeriod = 'custom';
    });
  }

  void _showEarningsInfoSheet({
    required String title,
    required String amount,
    required String subtitle,
    required Color accentColor,
  }) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              amount,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: accentColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEarningsTab() {
    final earningsMap = _dashboard['earnings'] is Map
        ? Map<String, dynamic>.from(_dashboard['earnings'])
        : <String, dynamic>{};
    final todayEarn = _numVal(
      _earningsSummary['today'] ?? earningsMap['today'] ?? _dashboard['todayEarnings'],
    );
    final weekEarn = _numVal(_earningsSummary['week'] ?? earningsMap['week']);
    final monthEarn = _numVal(_earningsSummary['month'] ?? earningsMap['month']);
    final totalEarn = _numVal(_earningsSummary['total'] ?? earningsMap['total']);
    final pendingEarn = _numVal(_earningsSummary['pending'] ?? earningsMap['pending']);

    final filteredItems = _filteredEarningsItems;
    double filteredNet = 0;
    double filteredGross = 0;
    double filteredFees = 0;
    for (final item in filteredItems) {
      filteredNet += _numVal(item['net']);
      filteredGross += _numVal(item['gross']);
      filteredFees += _numVal(item['commission']);
    }
    if (filteredItems.isEmpty && _earningsPeriod == 'all' && _earningsStatus == 'all') {
      filteredNet = _numVal(_earningsTotals['net']).toDouble();
      filteredGross = _numVal(_earningsTotals['gross']).toDouble();
      filteredFees = _numVal(_earningsTotals['commission']).toDouble();
    }
    final filteredCount = filteredItems.isNotEmpty
        ? filteredItems.length
        : (_earningsPeriod == 'all' && _earningsStatus == 'all'
            ? (_earningsTotals['count'] as num?)?.toInt() ?? 0
            : 0);

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          // Hero Total earned card
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF4F46E5).withValues(alpha: 0.22),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -18,
                  top: -22,
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                Positioned(
                  right: 36,
                  bottom: -34,
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Total earned',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _formatInr(totalEarn),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'All time, after commission',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Wallet + Payouts cards
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _showEarningsInfoSheet(
                    title: 'Wallet',
                    amount: _formatInr(_walletBalance),
                    subtitle: 'Available balance ready for withdrawal.',
                    accentColor: const Color(0xFF059669),
                  ),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF10B981), Color(0xFF0D9488)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.account_balance_wallet_outlined,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                            Icon(
                              Icons.north_east,
                              size: 15,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Wallet',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatInr(_walletBalance),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Available balance',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () => _showEarningsInfoSheet(
                    title: 'Payouts',
                    amount: _formatInr(pendingEarn),
                    subtitle: pendingEarn > 0
                        ? 'Pending settlement for recent completed jobs.'
                        : 'No payout due right now.',
                    accentColor: const Color(0xFFEA580C),
                  ),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF97316), Color(0xFFEA580C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.account_balance_outlined,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                            Icon(
                              Icons.north_east,
                              size: 15,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Payouts',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatInr(pendingEarn),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          pendingEarn > 0 ? 'Pending payout' : 'No payout due',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 3 small stat cards: Today, This week, This month
          Row(
            children: [
              Expanded(
                child: _buildEarningsPeriodStatCard(
                  label: 'Today',
                  value: _formatInr(todayEarn),
                  bgColor: const Color(0xFFFFF7ED),
                  borderColor: const Color(0xFFFFEDD5),
                  iconColor: const Color(0xFFEA580C),
                  icon: Icons.currency_rupee,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildEarningsPeriodStatCard(
                  label: 'This week',
                  value: _formatInr(weekEarn),
                  bgColor: const Color(0xFFECFDF5),
                  borderColor: const Color(0xFFD1FAE5),
                  iconColor: const Color(0xFF059669),
                  icon: Icons.calendar_view_week_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildEarningsPeriodStatCard(
                  label: 'This month',
                  value: _formatInr(monthEarn),
                  bgColor: const Color(0xFFEEF2FF),
                  borderColor: const Color(0xFFE0E7FF),
                  iconColor: const Color(0xFF4F46E5),
                  icon: Icons.calendar_today_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          // Earnings statement section
          const Row(
            children: [
              Icon(Icons.receipt_long_outlined, size: 18, color: Color(0xFF4F46E5)),
              SizedBox(width: 6),
              Text(
                'Earnings statement',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Period filter pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildEarningsPeriodChip('today', 'Today'),
                const SizedBox(width: 8),
                _buildEarningsPeriodChip('week', 'This week'),
                const SizedBox(width: 8),
                _buildEarningsPeriodChip('month', 'This month'),
                const SizedBox(width: 8),
                _buildEarningsPeriodChip('all', 'All time'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Status segmented control + Custom date picker
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildEarningsStatusChip('all', 'All'),
                    _buildEarningsStatusChip('pending', 'Pending'),
                    _buildEarningsStatusChip('settled', 'Paid out'),
                  ],
                ),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _pickCustomEarningsRange,
                icon: const Icon(Icons.date_range_outlined, size: 15),
                label: Text(
                  _earningsPeriod == 'custom' ? _earningsPeriodLabel : 'Custom',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _earningsPeriod == 'custom'
                      ? const Color(0xFF4338CA)
                      : const Color(0xFF334155),
                  side: BorderSide(
                    color: _earningsPeriod == 'custom'
                        ? const Color(0xFF4F46E5)
                        : const Color(0xFFE2E8F0),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Period statement summary card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF5F3FF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE0E7FF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$_earningsPeriodLabel · You earned',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatInr(filteredNet),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF4338CA),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _buildStatementMiniBox('Jobs', '$filteredCount'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatementMiniBox('Gross', _formatInr(filteredGross)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatementMiniBox('Fees', _formatInr(filteredFees)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            filteredCount == 0
                                ? 'No transactions to export for $_earningsPeriodLabel.'
                                : 'Statement ready for $_earningsPeriodLabel ($filteredCount entries).',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.download_outlined, size: 17),
                    label: const Text(
                      'Download statement (PDF)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: filteredCount > 0
                          ? const Color(0xFF4F46E5)
                          : const Color(0xFFA5B4FC),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Transactions header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Transactions',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              Text(
                '${filteredItems.length} entries',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (filteredItems.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEEF2FF),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.receipt_long_outlined,
                      size: 20,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No earnings found',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Try another date range or status. New jobs appear here once they are completed.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            )
          else
            ...filteredItems.map(_buildEarningTransactionCard),
        ],
      ),
    );
  }

  Widget _buildEarningsPeriodStatCard({
    required String label,
    required String value,
    required Color bgColor,
    required Color borderColor,
    required Color iconColor,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14, color: iconColor),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsPeriodChip(String value, String label) {
    final selected = _earningsPeriod == value;
    return InkWell(
      onTap: () => setState(() => _earningsPeriod = value),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF4F46E5) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? const Color(0xFF4F46E5) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }

  Widget _buildEarningsStatusChip(String value, String label) {
    final selected = _earningsStatus == value;
    return InkWell(
      onTap: () => setState(() => _earningsStatus = value),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? const Color(0xFF0F172A) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  Widget _buildStatementMiniBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEarningTransactionCard(Map<String, dynamic> item) {
    final serviceName = item['serviceName']?.toString() ?? 'Service Job';
    final status = (item['status'] ?? 'pending').toString();
    final isSettled = status == 'settled';
    final net = _numVal(item['net']);
    final gross = _numVal(item['gross']);
    final earnedAt = item['earnedAt']?.toString() ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  serviceName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  earnedAt.isNotEmpty ? earnedAt.split('T').first : 'Completed job',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatInr(net),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isSettled ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isSettled ? 'Paid out' : 'Pending · Gross ${_formatInr(gross)}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isSettled ? const Color(0xFF15803D) : const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showEditProfileSheet(
    AuthProvider auth,
    String currentName,
    String currentPhone,
    String email,
  ) async {
    final nameController = TextEditingController(text: currentName);
    final phoneController = TextEditingController(
      text: currentPhone.replaceFirst(RegExp(r'^\+91\s*'), ''),
    );
    String? nameError;
    String? phoneError;
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Edit profile',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Update the details customers and support see.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Full name',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameController,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      hintText: 'Enter full name',
                      errorText: nameError,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Mobile number',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      hintText: '10-digit mobile number',
                      errorText: phoneError,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                      children: [
                        const TextSpan(text: 'Email '),
                        TextSpan(
                          text: email,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                        const TextSpan(text: " can't be changed here."),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  final trimmedName = nameController.text.trim();
                                  final trimmedPhone = phoneController.text.trim();
                                  String? nextNameErr;
                                  String? nextPhoneErr;
                                  if (trimmedName.length < 2) {
                                    nextNameErr = 'Enter your full name (at least 2 characters).';
                                  } else if (trimmedName.length > 60) {
                                    nextNameErr = 'Name is too long (max 60 characters).';
                                  }
                                  if (trimmedPhone.isNotEmpty &&
                                      !RegExp(r'^[6-9]\d{9}$').hasMatch(trimmedPhone)) {
                                    nextPhoneErr = 'Enter a valid 10-digit mobile number.';
                                  }
                                  if (nextNameErr != null || nextPhoneErr != null) {
                                    setSheetState(() {
                                      nameError = nextNameErr;
                                      phoneError = nextPhoneErr;
                                    });
                                    return;
                                  }

                                  setSheetState(() {
                                    nameError = null;
                                    phoneError = null;
                                    isSaving = true;
                                  });

                                  if (auth.isAuthenticated) {
                                    await ApiService.patch(
                                      ApiConstants.partnerProfile,
                                      {
                                        'name': trimmedName,
                                        'phone': trimmedPhone,
                                      },
                                    );
                                  }

                                  if (!mounted) return;
                                  setState(() {
                                    _partnerProfile['name'] = trimmedName;
                                    _partnerProfile['phone'] = trimmedPhone;
                                  });
                                  if (ctx.mounted) {
                                    Navigator.of(ctx).pop();
                                  }
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Profile updated.'),
                                      backgroundColor: Color(0xFF15803D),
                                    ),
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  'Save',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    nameController.dispose();
    phoneController.dispose();
  }

  void _showProfileDetailSheet(String title, String body) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              body,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: Color(0xFF475569),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileTab(AuthProvider auth) {
    final user = auth.user;
    final joined = _partnerProfile['joined'] is Map
        ? Map<String, dynamic>.from(_partnerProfile['joined'])
        : <String, dynamic>{};
    final skills = joined['skills'] is List
        ? (joined['skills'] as List).map((e) => e.toString()).toList()
        : <String>[];
    final categories = joined['categories'] is List
        ? (joined['categories'] as List).map((e) => e.toString()).toList()
        : <String>[];
    final bank = _partnerProfile['bankDetails'] is Map
        ? Map<String, dynamic>.from(_partnerProfile['bankDetails'])
        : (joined['bankDetails'] is Map
            ? Map<String, dynamic>.from(joined['bankDetails'])
            : (joined['bank'] is Map
                ? Map<String, dynamic>.from(joined['bank'])
                : <String, dynamic>{}));

    final displayName = (_partnerProfile['name']?.toString().trim().isNotEmpty == true)
        ? _partnerProfile['name'].toString().trim()
        : (user?.name.isNotEmpty == true ? user!.name : 'Service Partner');
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'P';
    final kycStatusStr = (_partnerProfile['kycStatus'] ?? joined['kycStatus'] ?? '')
        .toString()
        .toLowerCase();
    final isVerified = _partnerProfile.isEmpty ||
        _partnerProfile['isVerified'] == true ||
        kycStatusStr == 'approved' ||
        _partnerProfile['verificationStatus']?.toString().toLowerCase() == 'verified' ||
        joined['verificationStatus']?.toString().toLowerCase() == 'verified';

    final ratingNum = _numVal(_partnerProfile['rating'] ?? _dashboard['rating']);
    final ratingDisplay = ratingNum > 0 ? ratingNum.toStringAsFixed(1) : 'New';
    final jobsDone = (_partnerProfile['completedJobs'] as num?)?.toInt() ??
        (_dashboard['completedJobs'] as num?)?.toInt() ??
        _completedJobs.length;

    final phone = (_partnerProfile['phone']?.toString().trim().isNotEmpty == true)
        ? _partnerProfile['phone'].toString().trim()
        : (user?.phone.isNotEmpty == true ? user!.phone : 'Not set');
    final email = (user?.email.isNotEmpty == true)
        ? user!.email
        : (_partnerProfile['email']?.toString() ?? 'Not set');
    final joinedAddr = joined['address'] is Map
        ? [
            joined['address']['street'],
            joined['address']['line1'],
            joined['address']['area'],
            joined['address']['city'],
            joined['address']['state'],
            joined['address']['pincode'],
          ]
            .where((e) => e != null && e.toString().trim().isNotEmpty)
            .map((e) => e.toString().trim())
            .join(', ')
        : '';
    final address = (_partnerProfile['serviceArea']?.toString().isNotEmpty == true)
        ? _partnerProfile['serviceArea'].toString()
        : (_partnerProfile['address']?.toString().isNotEmpty == true
            ? _partnerProfile['address'].toString()
            : (joinedAddr.isNotEmpty ? joinedAddr : 'Set your service area'));
    final servicesText = skills.isNotEmpty
        ? skills.join(', ')
        : (categories.isNotEmpty ? categories.join(', ') : 'General Service');

    final accountNum = bank['accountNumber']?.toString() ?? '';
    final last4 = (bank['last4']?.toString().isNotEmpty == true)
        ? bank['last4'].toString()
        : (bank['accountLast4']?.toString().isNotEmpty == true
            ? bank['accountLast4'].toString()
            : (accountNum.length >= 4
                ? accountNum.substring(accountNum.length - 4)
                : ''));
    final payoutText = last4.isNotEmpty
        ? '$displayName · Account ending $last4'
        : 'Not configured';

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          // Profile Summary Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: const Color(0xFF4338CA),
                      child: Text(
                        initial,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 1),
                          const Text(
                            'HomeCareX partner',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isVerified
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isVerified ? Icons.verified_outlined : Icons.hourglass_top,
                                  size: 12,
                                  color: isVerified
                                      ? const Color(0xFF15803D)
                                      : const Color(0xFFB45309),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isVerified ? 'Verified' : 'Pending',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isVerified
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => _showEditProfileSheet(
                        auth,
                        displayName,
                        phone == 'Not set' ? '' : phone,
                        email,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4338CA),
                        side: const BorderSide(color: Color(0xFFC7D2FE)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      child: const Text(
                        'Edit',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              ratingDisplay,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Rating',
                              style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              '$jobsDone',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Jobs done',
                              style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Contact / Details Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                _buildProfileInfoRow(Icons.phone_outlined, 'Mobile', phone),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                _buildProfileInfoRow(Icons.email_outlined, 'Email', email),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                _buildProfileInfoRow(Icons.location_on_outlined, 'Address', address),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                _buildProfileInfoRow(Icons.build_outlined, 'Services', servicesText),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                _buildProfileInfoRow(Icons.account_balance_wallet_outlined, 'Payout', payoutText),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                InkWell(
                  onTap: () => _showProfileDetailSheet(
                    'ID and address proof',
                    '• Government ID proof — Verified\n• Address proof — Verified',
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.description_outlined,
                            size: 16,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'ID and address proof',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isVerified
                                    ? '2 documents · verified'
                                    : '2 documents · pending review',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isVerified
                                      ? const Color(0xFF0D9488)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // MY PROFILE
          _buildProfileSectionLabel('MY PROFILE'),
          _buildProfileMenuCard([
            _ProfileMenuItem(
              icon: Icons.handyman_outlined,
              title: 'My services',
              subtitle: 'What you offer and your training',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PartnerServicesScreen(
                      initialSkills: skills.isNotEmpty ? skills : const ['General Service'],
                    ),
                  ),
                );
              },
            ),
            _ProfileMenuItem(
              icon: Icons.location_on_outlined,
              title: 'Service area',
              subtitle: 'Cities and distance you cover',
              onTap: () async {
                final updated = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => PartnerServiceAreaScreen(
                      initialAddress: address,
                    ),
                  ),
                );
                if (updated != null && updated.isNotEmpty && mounted) {
                  setState(() {
                    _partnerProfile['serviceArea'] = updated;
                  });
                }
              },
            ),
            _ProfileMenuItem(
              icon: Icons.tune_outlined,
              title: 'Preferences',
              subtitle: 'Language and job preferences',
              onTap: () => _showProfileDetailSheet(
                'Preferences',
                'Language: English\nInstant job alerts: Enabled',
              ),
            ),
          ]),
          const SizedBox(height: 14),
          // MY WORK
          _buildProfileSectionLabel('MY WORK'),
          _buildProfileMenuCard([
            _ProfileMenuItem(
              icon: Icons.work_outline,
              title: 'My jobs',
              subtitle: 'Requests, upcoming and past jobs',
              onTap: () => setState(() => _tabIndex = 1),
            ),
            _ProfileMenuItem(
              icon: Icons.trending_up,
              title: 'Performance',
              subtitle: 'Ratings, reviews, improvement tips',
              onTap: () => _showProfileDetailSheet(
                'Performance',
                'Rating: $ratingDisplay\nCompleted jobs: $jobsDone',
              ),
            ),
          ]),
          const SizedBox(height: 14),
          // HELP AND SAFETY
          _buildProfileSectionLabel('HELP AND SAFETY'),
          _buildProfileMenuCard([
            _ProfileMenuItem(
              icon: Icons.support_agent_outlined,
              title: 'Support',
              subtitle: 'Raise a ticket and track replies',
              onTap: () => _showProfileDetailSheet(
                'Partner Support',
                'Email support@homecarex.in or call our partner helpline for assistance.',
              ),
            ),
            _ProfileMenuItem(
              icon: Icons.shield_outlined,
              title: 'Safety and SOS',
              subtitle: 'Emergency help and safety tips',
              onTap: () => _showProfileDetailSheet(
                'Safety and SOS',
                'In an emergency, call 112 immediately or trigger SOS from the Home tab.',
              ),
            ),
            _ProfileMenuItem(
              icon: Icons.help_outline,
              title: 'Help center',
              subtitle: 'Answers to common questions',
              onTap: () => _showProfileDetailSheet(
                'Help center',
                'Browse FAQs about payouts, availability, and job completion in the partner portal.',
              ),
            ),
          ]),
          const SizedBox(height: 14),
          // ACCOUNT
          _buildProfileSectionLabel('ACCOUNT'),
          _buildProfileMenuCard([
            _ProfileMenuItem(
              icon: Icons.verified_user_outlined,
              title: 'Account security',
              subtitle: 'Password, sessions and devices',
              onTap: () => _showProfileDetailSheet(
                'Account security',
                'Your session is secured with token authentication.',
              ),
            ),
            _ProfileMenuItem(
              icon: Icons.settings_outlined,
              title: 'Settings',
              subtitle: 'Notifications and app settings',
              onTap: () => _showProfileDetailSheet(
                'Settings',
                'Push notifications and availability reminders are active.',
              ),
            ),
            _ProfileMenuItem(
              icon: Icons.dns_outlined,
              title: 'Backend Server',
              subtitle: 'Configure server IP & test connection',
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ServerConnectionScreen(),
                  ),
                );
              },
            ),
          ]),
          const SizedBox(height: 16),
          // Log out button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: _handleLogout,
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text(
                'Log out',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFFDC2626),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: const Color(0xFF4F46E5)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileSectionLabel(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: Color(0xFF64748B),
        ),
      ),
    );
  }

  Widget _buildProfileMenuCard(List<_ProfileMenuItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFF1F5F9)),
            InkWell(
              onTap: items[i].onTap,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? const Radius.circular(16) : Radius.zero,
                bottom: i == items.length - 1 ? const Radius.circular(16) : Radius.zero,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(items[i].icon, size: 17, color: const Color(0xFF4F46E5)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items[i].title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            items[i].subtitle,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: 18, color: Color(0xFF94A3B8)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    String? actionLabel,
    VoidCallback? onAction,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (actionLabel != null && onAction != null)
                GestureDetector(
                  onTap: onAction,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        actionLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4338CA),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF4338CA)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildStatBox({
    required String label,
    required String value,
    bool highlighted = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: highlighted ? const Color(0xFF4338CA) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: highlighted ? const Color(0xFFE0E7FF) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: highlighted ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniEarningsChart(List<Map<String, dynamic>> days) {
    num maxAmt = 1;
    for (final d in days) {
      final amt = _numVal(d['amount']);
      if (amt > maxAmt) maxAmt = amt;
    }

    return SizedBox(
      height: 72,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(days.length, (i) {
          final amt = _numVal(days[i]['amount']);
          final ratio = (amt / maxAmt).clamp(0.08, 1.0);
          final isLast = i == days.length - 1;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Container(
                height: 60 * ratio,
                decoration: BoxDecoration(
                  color: isLast ? const Color(0xFFF97316) : const Color(0xFFC7D2FE),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildProgressMeter(String label, dynamic rawVal, Color barColor) {
    final num? val = rawVal == null ? null : _numVal(rawVal);
    final int? pct = val?.round().clamp(0, 100);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            Text(
              pct == null ? 'No data' : '$pct%',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct == null ? 0 : pct / 100.0,
            minHeight: 6,
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }

  Widget _buildHelpSafetyCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Need help?',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              RichText(
                text: const TextSpan(
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  children: [
                    TextSpan(text: 'Emergency? Call '),
                    TextSpan(
                      text: '112',
                      style: TextStyle(
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _showSosConfirmDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text(
                      'SOS',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed: _showHelpDialog,
                    icon: const Icon(Icons.headset_mic_rounded, size: 17),
                    label: const Text(
                      'Help',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showSosConfirmDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Text('Send SOS Alert?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ],
        ),
        content: const Text(
          'This notifies HomeCareX Safety Support immediately. For life-threatening emergencies, call 112.',
          style: TextStyle(fontSize: 13, color: Color(0xFF475569), height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ApiService.post('/partner/safety/sos', {});
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('SOS alert sent to HomeCareX Safety Team.'),
                  backgroundColor: Color(0xFFDC2626),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Trigger SOS'),
          ),
        ],
      ),
    );
  }

  void _showHelpDialog() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Partner Help & Support',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 10),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.phone_in_talk_rounded, color: Color(0xFF4338CA)),
              title: Text('Partner Support Line', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: Text('Call 9390212000 (9 AM – 8 PM)'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.mail_outline_rounded, color: Color(0xFF4338CA)),
              title: Text('Email Support', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: Text('support@homecarex.in'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4338CA),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int get _unreadNotificationsCount =>
      _notifications.where((n) => n['readAt'] == null).length;

  String _notificationTitle(Map<String, dynamic> n) {
    final payload = n['payload'];
    if (payload is Map) {
      final t = payload['title'] ?? payload['message'];
      if (t != null && t.toString().trim().isNotEmpty) {
        return t.toString().trim();
      }
    }
    return (n['title'] ?? n['message'] ?? 'Notification').toString();
  }

  String _formatRelativeNotificationTime(dynamic raw) {
    if (raw == null) return '';
    final dt = DateTime.tryParse(raw.toString())?.toLocal();
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hr ago';
    return '${diff.inDays} d ago';
  }

  Future<void> _markNotificationRead(String id) async {
    final nowIso = DateTime.now().toIso8601String();
    setState(() {
      for (final n in _notifications) {
        if ((n['id'] ?? n['_id']).toString() == id) {
          n['readAt'] = nowIso;
        }
      }
    });
    await ApiService.patch('${ApiConstants.partnerNotifications}/$id/read', {});
  }

  Future<void> _markAllNotificationsRead() async {
    final nowIso = DateTime.now().toIso8601String();
    setState(() {
      for (final n in _notifications) {
        n['readAt'] ??= nowIso;
      }
    });
    await ApiService.patch('${ApiConstants.partnerNotifications}/read-all', {});
  }

  Widget _buildHomeNotificationsCard() {
    final unreadFirst = [
      ..._notifications.where((n) => n['readAt'] == null),
      ..._notifications.where((n) => n['readAt'] != null),
    ];
    final visible = unreadFirst.take(2).toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Notifications',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (_unreadNotificationsCount > 0)
                InkWell(
                  onTap: _markAllNotificationsRead,
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.done_all_rounded,
                          size: 15,
                          color: Color(0xFF4338CA),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Mark all as read',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...visible.asMap().entries.map((entry) {
            final idx = entry.key;
            final n = entry.value;
            final isUnread = n['readAt'] == null;
            final title = _notificationTitle(n);
            final timeText = _formatRelativeNotificationTime(n['createdAt']);
            final id = (n['id'] ?? n['_id'] ?? '').toString();

            return InkWell(
              onTap: () {
                if (id.isNotEmpty && isUnread) {
                  _markNotificationRead(id);
                }
                setState(() {
                  _tabIndex = 1;
                  _jobsFilterIndex = 1;
                });
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: EdgeInsets.only(
                  top: idx == 0 ? 4 : 10,
                  bottom: idx == visible.length - 1 ? 6 : 10,
                ),
                decoration: idx < visible.length - 1
                    ? const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Color(0xFFF1F5F9)),
                        ),
                      )
                    : null,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: isUnread
                              ? const Color(0xFFF97316)
                              : const Color(0xFFCBD5E1),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight:
                                  isUnread ? FontWeight.w700 : FontWeight.w500,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          if (timeText.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              timeText,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                setState(() {
                  _tabIndex = 1;
                  _jobsFilterIndex = _requests.isNotEmpty ? 0 : 1;
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4338CA),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'View job details',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showNotificationsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Notifications',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  if (_unreadNotificationsCount > 0)
                    TextButton.icon(
                      onPressed: () {
                        _markAllNotificationsRead();
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.done_all_rounded, size: 16),
                      label: const Text('Mark all as read'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (_notifications.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'You are all caught up. New job notifications will appear here.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _notifications.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    itemBuilder: (_, i) {
                      final n = _notifications[i];
                      final isUnread = n['readAt'] == null;
                      final id = (n['id'] ?? n['_id'] ?? '').toString();
                      final title = _notificationTitle(n);
                      final timeText = _formatRelativeNotificationTime(n['createdAt']);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isUnread ? const Color(0xFFF97316) : const Color(0xFFCBD5E1),
                            shape: BoxShape.circle,
                          ),
                        ),
                        title: Text(
                          title,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isUnread ? FontWeight.w700 : FontWeight.w500,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        subtitle: timeText.isNotEmpty
                            ? Text(
                                timeText,
                                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                              )
                            : null,
                        onTap: () {
                          if (id.isNotEmpty && isUnread) {
                            _markNotificationRead(id);
                          }
                          Navigator.pop(ctx);
                          setState(() {
                            _tabIndex = 1;
                            _jobsFilterIndex = _requests.isNotEmpty ? 0 : 1;
                          });
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _tabIndex = 1;
                      _jobsFilterIndex = _requests.isNotEmpty ? 0 : 1;
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4338CA),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('View job details'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _format12h(String hhmm) {
    final parts = hhmm.split(':');
    final h = int.tryParse(parts.isNotEmpty ? parts[0] : '9') ?? 9;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
    final suffix = h >= 12 ? 'PM' : 'AM';
    final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return '${h12.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} $suffix';
  }

  int _hoursBetween(String start, String end) {
    final sParts = start.split(':');
    final eParts = end.split(':');
    final sh = int.tryParse(sParts.isNotEmpty ? sParts[0] : '9') ?? 9;
    final eh = int.tryParse(eParts.isNotEmpty ? eParts[0] : '18') ?? 18;
    return (eh - sh).clamp(0, 24);
  }

  Future<void> _toggleWorkingDay(int index) async {
    setState(() {
      _workingHours[index]['enabled'] = !(_workingHours[index]['enabled'] == true);
    });
    if (context.read<AuthProvider>().isAuthenticated) {
      await ApiService.patch(ApiConstants.partnerAvailability, {
        'workingHours': _workingHours
            .map((w) => {
                  'day': w['day'],
                  'isAvailable': w['enabled'] == true,
                  'startTime': w['start'],
                  'endTime': w['end'],
                })
            .toList(),
      });
    }
  }

  Widget _buildAvailabilityTab() {
    final weekdayIndex = (DateTime.now().weekday - 1).clamp(0, 6);
    final todaySlot = _workingHours[weekdayIndex];
    final todayEnabled = todaySlot['enabled'] == true;
    final todayRange = todayEnabled
        ? '${_format12h(todaySlot['start'].toString())} – ${_format12h(todaySlot['end'].toString())}'
        : 'Day off';

    int totalWeeklyHours = 0;
    for (final w in _workingHours) {
      if (w['enabled'] == true) {
        totalWeeklyHours += _hoursBetween(w['start'].toString(), w['end'].toString());
      }
    }

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          // 1. Your status card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _isOnline ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.power_settings_new_rounded,
                        size: 20,
                        color: _isOnline ? const Color(0xFF10B981) : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Your status',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          _isOnline ? 'You are Online' : 'You are Offline',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _isOnline
                      ? "Customers can see you and you'll receive new job requests."
                      : "Customers can't see you, so you won't get new jobs.",
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _togglingOnline ? null : () => _toggleOnline(!_isOnline),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isOnline ? const Color(0xFFFEF2F2) : const Color(0xFF4F46E5),
                      foregroundColor: _isOnline ? const Color(0xFFDC2626) : Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: _isOnline
                            ? const BorderSide(color: Color(0xFFFCA5A5))
                            : BorderSide.none,
                      ),
                    ),
                    child: Text(
                      _isOnline ? 'Go Offline' : 'Go Online',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. Today you work card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Today you work',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.access_time_rounded, size: 18, color: Color(0xFF4338CA)),
                    const SizedBox(width: 8),
                    Text(
                      todayRange,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                if (!_isOnline) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFED7AA)),
                    ),
                    child: const Text(
                      'These are your working hours, but you are offline. Tap Go Online to get jobs.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF9A3412),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. My working hours card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'My working hours',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '$totalWeeklyHours hrs / week',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4338CA),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...List.generate(_workingHours.length, (i) {
                  final w = _workingHours[i];
                  final enabled = w['enabled'] == true;
                  final isTodayRow = i == weekdayIndex;
                  final hrs = enabled
                      ? _hoursBetween(w['start'].toString(), w['end'].toString())
                      : 0;
                  final rangeText = enabled
                      ? '${_format12h(w['start'].toString())} – ${_format12h(w['end'].toString())}'
                      : 'Day off';

                  return InkWell(
                    onTap: () => _toggleWorkingDay(i),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      decoration: BoxDecoration(
                        color: isTodayRow ? const Color(0xFFEEF2FF).withValues(alpha: 0.7) : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        border: !isTodayRow && i < _workingHours.length - 1
                            ? const Border(bottom: BorderSide(color: Color(0xFFF1F5F9)))
                            : null,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: isTodayRow
                                  ? Colors.white
                                  : (enabled ? const Color(0xFFEEF2FF) : const Color(0xFFF1F5F9)),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                w['short'].toString(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: enabled ? const Color(0xFF4338CA) : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      w['label'].toString(),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: enabled ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
                                      ),
                                    ),
                                    if (isTodayRow) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFC7D2FE),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'TODAY',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF3730A3),
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  rangeText,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: enabled ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            enabled ? '${hrs}h' : 'Off',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: enabled ? const Color(0xFF4338CA) : const Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed: _showEditWorkingHoursSheet,
                    icon: const Icon(Icons.access_time_rounded, size: 17),
                    label: const Text(
                      'Change working hours',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 4. Two quick cards: Days I can't work | My schedule
          Row(
            children: [
              Expanded(
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _pickBlackoutDate,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFF7ED),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.block_rounded, size: 17, color: Color(0xFFEA580C)),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            "Days I can't work",
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _blackoutDates.isEmpty
                                ? 'None coming up'
                                : '${_blackoutDates.length} day${_blackoutDates.length == 1 ? '' : 's'} off',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Add a day off ›',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFEA580C),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() {
                      _tabIndex = 1;
                      _jobsFilterIndex = 1;
                    }),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: Color(0xFFEEF2FF),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.calendar_today_outlined,
                              size: 16,
                              color: Color(0xFF4338CA),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'My schedule',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Month view with jobs',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Open ›',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF4338CA),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 5. Next 30 days card
          _buildNext30DaysCard(),
        ],
      ),
    );
  }

  Widget _buildNext30DaysCard() {
    int workingDays = 0;
    int weeklyOffDays = 0;
    int blockedDays = 0;
    final now = DateTime.now();

    for (int offset = 0; offset < 30; offset++) {
      final d = now.add(Duration(days: offset));
      final key =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final dayIdx = (d.weekday - 1).clamp(0, 6);
      final dayEnabled = _workingHours[dayIdx]['enabled'] == true;

      if (_blackoutDates.contains(key)) {
        blockedDays++;
      } else if (!dayEnabled) {
        weeklyOffDays++;
      } else {
        workingDays++;
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Next 30 days',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  if (workingDays > 0)
                    Expanded(
                      flex: workingDays,
                      child: Container(color: const Color(0xFF4F46E5)),
                    ),
                  if (weeklyOffDays > 0)
                    Expanded(
                      flex: weeklyOffDays,
                      child: Container(color: const Color(0xFFCBD5E1)),
                    ),
                  if (blockedDays > 0)
                    Expanded(
                      flex: blockedDays,
                      child: Container(color: const Color(0xFFEA580C)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildDayCountStat(
                  count: workingDays,
                  label: 'Working',
                  dotColor: const Color(0xFF4F46E5),
                  countColor: const Color(0xFF4338CA),
                ),
              ),
              Expanded(
                child: _buildDayCountStat(
                  count: weeklyOffDays,
                  label: 'Weekly off',
                  dotColor: const Color(0xFF94A3B8),
                  countColor: const Color(0xFF0F172A),
                ),
              ),
              Expanded(
                child: _buildDayCountStat(
                  count: blockedDays,
                  label: 'Blocked',
                  dotColor: const Color(0xFFEA580C),
                  countColor: const Color(0xFFEA580C),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDayCountStat({
    required int count,
    required String label,
    required Color dotColor,
    required Color countColor,
  }) {
    return Column(
      children: [
        Text(
          '$count',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: countColor,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickBlackoutDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (picked == null || !mounted) return;

    final key =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() => _blackoutDates.add(key));

    if (context.read<AuthProvider>().isAuthenticated) {
      await ApiService.post('/partner/blackout-dates', {'date': key});
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added $key as a day off.'),
        backgroundColor: const Color(0xFF4338CA),
      ),
    );
  }

  void _showEditWorkingHoursSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Change working hours',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              const Text(
                'Tap any day to toggle whether you work that day.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              ...List.generate(_workingHours.length, (i) {
                final w = _workingHours[i];
                final enabled = w['enabled'] == true;
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    w['label'].toString(),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    enabled
                        ? '${_format12h(w['start'].toString())} – ${_format12h(w['end'].toString())}'
                        : 'Day off',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  value: enabled,
                  activeTrackColor: const Color(0xFF4F46E5),
                  onChanged: (_) async {
                    await _toggleWorkingDay(i);
                    setSheetState(() {});
                  },
                );
              }),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: BottomNavigationBar(
        currentIndex: _tabIndex,
        onTap: (i) => setState(() => _tabIndex = i),
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: const Color(0xFF4338CA),
        unselectedItemColor: const Color(0xFF64748B),
        selectedFontSize: 11,
        unselectedFontSize: 11,
        elevation: 0,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.work_outline_rounded),
            label: 'Jobs',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.calendar_today_outlined),
            label: 'Availability',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'Earnings',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class _ProfileMenuItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ProfileMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
}
