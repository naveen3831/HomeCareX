import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/services/storage_service.dart';
import '../../providers/address_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/booking_provider.dart';
import '../../providers/catalog_provider.dart';
import '../../providers/notification_provider.dart';
import '../settings/server_connection_screen.dart';
import '../splash/splash_screen.dart';

/// 1. No Internet Connection Screen
class NoInternetConnectionScreen extends StatefulWidget {
  const NoInternetConnectionScreen({super.key});

  @override
  State<NoInternetConnectionScreen> createState() =>
      _NoInternetConnectionScreenState();
}

class _NoInternetConnectionScreenState
    extends State<NoInternetConnectionScreen> {
  bool _checking = false;

  Future<void> _refreshAppProviders() async {
    try {
      await context.read<CatalogProvider>().fetchCatalog();
    } catch (_) {}
    if (!mounted) return;
    try {
      await context.read<AuthProvider>().checkAuth();
    } catch (_) {}
    if (!mounted) return;
    try {
      await context.read<BookingProvider>().fetchBookings(silent: true);
    } catch (_) {}
    if (!mounted) return;
    try {
      await context.read<NotificationProvider>().fetchNotifications(silent: true);
    } catch (_) {}
    if (!mounted) return;
    try {
      await context.read<AddressProvider>().fetchAddresses();
    } catch (_) {}
  }

  Future<void> _retryConnection() async {
    setState(() => _checking = true);
    ApiService.resetActiveBaseUrl();
    final probe = await ApiService.testConnection();
    if (!mounted) return;
    if (probe.ok) {
      await _refreshAppProviders();
      if (!mounted) return;
      setState(() => _checking = false);
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const SplashScreen()),
        );
      }
    } else {
      setState(() => _checking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Still unable to reach backend (${ApiConstants.baseUrl}). Tap "Configure Backend Server" to set your server IP.',
          ),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Future<void> _openServerSettings() async {
    final connected = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ServerConnectionScreen()),
    );
    if (!mounted) return;
    setState(() {});
    if (connected == true || ApiService.activeBaseUrl != null) {
      await _retryConnection();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('No Internet Connection'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEF2F2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.wifi_off_rounded,
                    size: 44,
                    color: Color(0xFFDC2626),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'No Internet Connection',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'You appear to be offline or the backend server IP could not be reached. Configure the server IP below or retry once connected.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF64748B),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Server: ${ApiConstants.baseUrl}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _checking ? null : _retryConnection,
                    icon: _checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(_checking ? 'Checking...' : 'Retry Connection'),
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
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _checking ? null : _openServerSettings,
                    icon: const Icon(Icons.dns_outlined),
                    label: const Text('Configure Backend Server'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4338CA),
                      side: const BorderSide(color: Color(0xFFC7D2FE)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 2. Offline Dashboard Screen
class OfflineDashboardScreen extends StatefulWidget {
  const OfflineDashboardScreen({super.key});

  @override
  State<OfflineDashboardScreen> createState() => _OfflineDashboardScreenState();
}

class _OfflineDashboardScreenState extends State<OfflineDashboardScreen> {
  int _cachedBookings = 0;
  int _cachedNotifications = 0;
  int _cachedAddresses = 0;
  int _pendingSyncCount = 0;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final bookings = await StorageService.getBookings();
    final notifications = await StorageService.getNotifications();
    final addresses = await StorageService.getAddresses();
    final pending = bookings
        .where((b) => (b['id'] ?? '').toString().startsWith('BK-'))
        .length;
    if (!mounted) return;
    setState(() {
      _cachedBookings = bookings.length;
      _cachedNotifications = notifications.length;
      _cachedAddresses = addresses.length;
      _pendingSyncCount = pending;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Offline Dashboard'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _loadStats,
        child: RepaintBoundary(
          child: ListView(
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.cloud_queue_rounded,
                    color: Color(0xFFEA580C),
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Offline Mode & Sync Hub',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF9A3412),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$_pendingSyncCount pending item(s) · $_cachedBookings cached bookings',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFFC2410C),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.45,
              children: [
                _statCard('Cached Bookings', '$_cachedBookings', Icons.calendar_today_outlined, const Color(0xFF4338CA)),
                _statCard('Pending Sync', '$_pendingSyncCount', Icons.sync_problem_outlined, const Color(0xFFEA580C)),
                _statCard('Notifications', '$_cachedNotifications', Icons.notifications_none_rounded, const Color(0xFF0D9488)),
                _statCard('Saved Addresses', '$_cachedAddresses', Icons.location_on_outlined, const Color(0xFF7C3AED)),
              ],
            ),
            const SizedBox(height: 20),
            const Text(
              'OFFLINE & SYNC SCREENS',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B),
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 8),
            _navTile(
              context,
              icon: Icons.rocket_launch_outlined,
              title: 'Splash Screen',
              subtitle: 'App startup & bootstrap presentation',
              screen: const SplashScreen(),
            ),
            _navTile(
              context,
              icon: Icons.wifi_off_rounded,
              title: 'No Internet Connection',
              subtitle: 'Connection lost fallback & retry view',
              screen: const NoInternetConnectionScreen(),
            ),
            _navTile(
              context,
              icon: Icons.hourglass_top_rounded,
              title: 'Sync Pending',
              subtitle: 'Queued offline changes awaiting sync',
              screen: const SyncPendingScreen(),
            ),
            _navTile(
              context,
              icon: Icons.sync_rounded,
              title: 'Syncing Data',
              subtitle: 'Live progress while syncing with server',
              screen: const SyncingDataScreen(),
            ),
            _navTile(
              context,
              icon: Icons.check_circle_outline_rounded,
              title: 'Sync Completed',
              subtitle: 'Confirmation after successful sync',
              screen: const SyncCompletedScreen(),
            ),
            _navTile(
              context,
              icon: Icons.error_outline_rounded,
              title: 'Sync Failed',
              subtitle: 'Error recovery & retry options',
              screen: const SyncFailedScreen(),
            ),
            _navTile(
              context,
              icon: Icons.dns_outlined,
              title: 'Backend Server Connection',
              subtitle: 'Configure server IP & test backend connectivity',
              screen: const ServerConnectionScreen(),
            ),
            _navTile(
              context,
              icon: Icons.storage_rounded,
              title: 'Local Data Storage',
              subtitle: 'Inspect & manage cached device storage',
              screen: const LocalDataStorageScreen(),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, color: color, size: 22),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              Text(
                label,
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget screen,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: const Color(0xFF4338CA), size: 20),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
        },
        ),
      ),
    );
  }
}

/// 3. Sync Pending Screen
class SyncPendingScreen extends StatefulWidget {
  const SyncPendingScreen({super.key});

  @override
  State<SyncPendingScreen> createState() => _SyncPendingScreenState();
}

class _SyncPendingScreenState extends State<SyncPendingScreen> {
  List<Map<String, dynamic>> _pendingItems = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  Future<void> _loadPending() async {
    final bookings = await StorageService.getBookings();
    final pending = bookings
        .where((b) => (b['id'] ?? '').toString().startsWith('BK-'))
        .toList();
    if (!mounted) return;
    setState(() {
      _pendingItems = pending;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Sync Pending'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_top_rounded, color: Color(0xFFB45309), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _pendingItems.isEmpty
                              ? 'No Pending Changes'
                              : '${_pendingItems.length} Item(s) Waiting to Sync',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Queued updates will sync automatically when connected.',
                          style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _pendingItems.isEmpty
                      ? const Center(
                          child: Text(
                            'All local records are up to date.',
                            style: TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _pendingItems.length,
                          itemBuilder: (_, idx) {
                            final item = _pendingItems[idx];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                leading: const Icon(Icons.schedule_send_rounded, color: Color(0xFFB45309)),
                                title: Text(
                                  (item['serviceTitle'] ?? 'Booking').toString(),
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text((item['address'] ?? '').toString()),
                                trailing: Text(
                                  (item['id'] ?? '').toString(),
                                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                ),
                              ),
                            );
                          },
                        ),
            ),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => const SyncingDataScreen()),
                  );
                },
                icon: const Icon(Icons.sync_rounded),
                label: const Text('Sync Now'),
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
          ],
        ),
      ),
    );
  }
}

/// 4. Syncing Data Screen
class SyncingDataScreen extends StatefulWidget {
  const SyncingDataScreen({super.key});

  @override
  State<SyncingDataScreen> createState() => _SyncingDataScreenState();
}

class _SyncingDataScreenState extends State<SyncingDataScreen> {
  double _progress = 0.15;
  int _step = 0;

  final List<String> _steps = const [
    'Checking server connectivity',
    'Syncing customer bookings',
    'Refreshing notifications',
    'Updating service catalog cache',
  ];

  @override
  void initState() {
    super.initState();
    _runSync();
  }

  Future<void> _runSync() async {
    try {
      final catalog = context.read<CatalogProvider>();
      final bookings = context.read<BookingProvider>();
      final notifications = context.read<NotificationProvider>();

      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      setState(() {
        _step = 1;
        _progress = 0.4;
      });
      await bookings.fetchBookings(silent: true);

      if (!mounted) return;
      setState(() {
        _step = 2;
        _progress = 0.7;
      });
      await notifications.fetchNotifications(silent: true);

      if (!mounted) return;
      setState(() {
        _step = 3;
        _progress = 0.9;
      });
      await catalog.fetchCatalog();

      if (!mounted) return;
      setState(() => _progress = 1.0);
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;

      if (ApiService.lastError != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => SyncFailedScreen(errorMessage: ApiService.lastError),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const SyncCompletedScreen()),
        );
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => SyncFailedScreen(errorMessage: e.toString()),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Syncing Data'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(
                  color: Color(0xFFEEF2FF),
                  shape: BoxShape.circle,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(22),
                  child: CircularProgressIndicator(
                    strokeWidth: 3.5,
                    color: Color(0xFF4338CA),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Syncing Data...',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _steps[_step],
                style: const TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 8,
                  backgroundColor: const Color(0xFFE2E8F0),
                  color: const Color(0xFF4338CA),
                ),
              ),
              const SizedBox(height: 24),
              ..._steps.asMap().entries.map((entry) {
                final idx = entry.key;
                final done = idx < _step || _progress >= 1.0;
                final active = idx == _step && _progress < 1.0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Icon(
                        done
                            ? Icons.check_circle_rounded
                            : (active ? Icons.sync_rounded : Icons.radio_button_unchecked),
                        size: 18,
                        color: done
                            ? const Color(0xFF15803D)
                            : (active ? const Color(0xFF4338CA) : const Color(0xFF94A3B8)),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        entry.value,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: const Color(0xFF334155),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

/// 5. Sync Completed Screen
class SyncCompletedScreen extends StatelessWidget {
  const SyncCompletedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Sync Completed'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: const BoxDecoration(
                  color: Color(0xFFDCFCE7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  size: 48,
                  color: Color(0xFF15803D),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Sync Completed',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'All bookings, notifications, and catalog items are now synced with the server.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF64748B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4338CA),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 6. Sync Failed Screen
class SyncFailedScreen extends StatelessWidget {
  final String? errorMessage;

  const SyncFailedScreen({super.key, this.errorMessage});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Sync Failed'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF2F2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.cloud_off_rounded,
                  size: 44,
                  color: Color(0xFFDC2626),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Sync Failed',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                errorMessage?.isNotEmpty == true
                    ? errorMessage!
                    : 'Unable to sync your local data with the server. Your changes remain safely stored on this device.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF64748B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => const SyncingDataScreen()),
                    );
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry Sync'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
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
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => const LocalDataStorageScreen(),
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF4338CA),
                    side: const BorderSide(color: Color(0xFFC7D2FE)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('View Local Data Storage'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 7. Local Data Storage Screen
class LocalDataStorageScreen extends StatefulWidget {
  const LocalDataStorageScreen({super.key});

  @override
  State<LocalDataStorageScreen> createState() => _LocalDataStorageScreenState();
}

class _LocalDataStorageScreenState extends State<LocalDataStorageScreen> {
  int _bookingsCount = 0;
  int _notificationsCount = 0;
  int _addressesCount = 0;
  bool _hasSession = false;
  bool _onboardingDone = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadStorageStats();
  }

  Future<void> _loadStorageStats() async {
    final bookings = await StorageService.getBookings();
    final notifications = await StorageService.getNotifications();
    final addresses = await StorageService.getAddresses();
    final token = await StorageService.getToken();
    final onboarding = await StorageService.isOnboardingCompleted();
    if (!mounted) return;
    setState(() {
      _bookingsCount = bookings.length;
      _notificationsCount = notifications.length;
      _addressesCount = addresses.length;
      _hasSession = token != null && token.isNotEmpty;
      _onboardingDone = onboarding;
      _loading = false;
    });
  }

  Future<void> _clearCache() async {
    await StorageService.saveBookings([]);
    await StorageService.saveNotifications([]);
    await StorageService.saveAddresses([]);
    await _loadStorageStats();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Local cache cleared.'),
        backgroundColor: Color(0xFF15803D),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Local Data Storage'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _storageRow('Cached Bookings', '$_bookingsCount items'),
                      const Divider(height: 20),
                      _storageRow('Cached Notifications', '$_notificationsCount items'),
                      const Divider(height: 20),
                      _storageRow('Saved Addresses', '$_addressesCount items'),
                      const Divider(height: 20),
                      _storageRow('Auth Token Stored', _hasSession ? 'Active' : 'None'),
                      const Divider(height: 20),
                      _storageRow('Onboarding Completed', _onboardingDone ? 'Yes' : 'No'),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SyncingDataScreen()),
                      );
                    },
                    icon: const Icon(Icons.sync_rounded),
                    label: const Text('Sync With Server'),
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
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _clearCache,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Clear Cached Data'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFECACA)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _storageRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13.5, color: Color(0xFF475569))),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}

