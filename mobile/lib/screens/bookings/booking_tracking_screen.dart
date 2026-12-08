import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/models/booking_model.dart';
import '../../core/services/api_service.dart';
import '../../core/services/socket_service.dart';
import '../../providers/booking_provider.dart';
import 'booking_details_screen.dart';

class BookingTrackingScreen extends StatefulWidget {
  final BookingModel booking;

  const BookingTrackingScreen({super.key, required this.booking});

  @override
  State<BookingTrackingScreen> createState() => _BookingTrackingScreenState();
}

class _BookingTrackingScreenState extends State<BookingTrackingScreen> {
  double _zoom = 1.0;
  bool _showChat = false;
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _chatMessages = [];
  Timer? _chatPollTimer;
  StreamSubscription<RealtimeEvent>? _socketSub;
  bool _sendingChat = false;

  @override
  void initState() {
    super.initState();
    final id = widget.booking.id;
    if (id.isNotEmpty && !id.startsWith('BK-')) {
      RealtimeSocketService.instance.joinTracking(id);
      RealtimeSocketService.instance.joinBooking(id);
      _socketSub = RealtimeSocketService.instance.events.listen((event) {
        if (event.name == 'booking:message' &&
            (event.payload['bookingId']?.toString() ?? id) == id &&
            mounted) {
          final msgId = event.payload['id']?.toString() ?? '';
          final text = event.payload['text']?.toString() ?? '';
          if (text.isEmpty) return;
          if (msgId.isNotEmpty &&
              _chatMessages.any((m) => m['id']?.toString() == msgId)) {
            return;
          }
          final created = DateTime.tryParse(
                  (event.payload['createdAt'] ?? '').toString())
              ?.toLocal();
          setState(() {
            _chatMessages.add({
              'id': msgId,
              'text': text,
              'isMe': event.payload['mine'] == true ||
                  event.payload['senderRole'] == 'customer',
              'time': DateFormat('h:mm a').format(created ?? DateTime.now()),
            });
          });
        }
      });
    }
  }

  @override
  void dispose() {
    final id = widget.booking.id;
    if (id.isNotEmpty && !id.startsWith('BK-')) {
      RealtimeSocketService.instance.leaveTracking(id);
      RealtimeSocketService.instance.leaveBooking(id);
    }
    _socketSub?.cancel();
    _chatPollTimer?.cancel();
    _chatController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchChatMessages() async {
    final id = widget.booking.id;
    if (id.isEmpty || id.startsWith('BK-')) return;
    final res = await ApiService.get('/bookings/$id/messages?limit=50');
    if (!mounted) return;
    if (res is Map && res['messages'] is List) {
      final parsed = (res['messages'] as List).whereType<Map>().map((m) {
        final created = DateTime.tryParse((m['createdAt'] ?? '').toString())?.toLocal();
        return <String, dynamic>{
          'id': m['id']?.toString() ?? '',
          'text': (m['text'] ?? '').toString(),
          'isMe': m['mine'] == true,
          'time': created != null ? DateFormat('h:mm a').format(created) : '',
        };
      }).toList();
      setState(() {
        _chatMessages
          ..clear()
          ..addAll(parsed);
      });
    }
  }

  void _startChatPolling() {
    _fetchChatMessages();
    _chatPollTimer?.cancel();
    _chatPollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) {
        if (_showChat && !RealtimeSocketService.instance.isConnected) {
          _fetchChatMessages();
        }
      },
    );
  }

  Future<void> _sendChatMessage() async {
    final text = _chatController.text.trim();
    if (text.isEmpty || _sendingChat) return;
    final id = widget.booking.id;

    if (id.isEmpty || id.startsWith('BK-')) {
      setState(() {
        _chatMessages.add({
          'text': text,
          'isMe': true,
          'time': DateFormat('h:mm a').format(DateTime.now()),
        });
        _chatController.clear();
      });
      return;
    }

    setState(() => _sendingChat = true);
    final res = await ApiService.post('/bookings/$id/messages', {'text': text});
    if (!mounted) return;
    setState(() => _sendingChat = false);
    if (res is Map) {
      _chatController.clear();
      final created = DateTime.tryParse((res['createdAt'] ?? '').toString())?.toLocal();
      setState(() {
        _chatMessages.add({
          'id': res['id']?.toString() ?? '',
          'text': (res['text'] ?? text).toString(),
          'isMe': true,
          'time': DateFormat('h:mm a').format(created ?? DateTime.now()),
        });
      });
    } else if (ApiService.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiService.lastError!),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  String _formatStatusLabel(String raw) {
    final s = raw.trim().toLowerCase();
    switch (s) {
      case 'assigned':
        return 'Assigned';
      case 'en_route':
        return 'En Route';
      case 'arrived':
        return 'Arrived';
      case 'in_progress':
        return 'In Progress';
      case 'completed':
        return 'Completed';
      case 'cancelled':
        return 'Cancelled';
      default:
        return 'Confirmed';
    }
  }

  String _slotHint(String raw) {
    final s = raw.trim().toLowerCase();
    switch (s) {
      case 'en_route':
        return 'Partner is on the way';
      case 'arrived':
        return 'Partner has arrived';
      case 'in_progress':
        return 'Service in progress';
      case 'completed':
        return 'Service completed';
      default:
        return 'Will set off before your slot';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bookingProvider = context.watch<BookingProvider>();
    final booking = bookingProvider.bookings.cast<BookingModel?>().firstWhere(
          (b) => b?.id == widget.booking.id,
          orElse: () => widget.booking,
        ) ??
        widget.booking;
    final statusLabel = _formatStatusLabel(booking.status);
    final isLive = booking.status.toLowerCase() == 'en_route' ||
        booking.status.toLowerCase() == 'arrived';
    final shortId = booking.id.length > 8
        ? 'BK-${booking.id.substring(booking.id.length - 6).toUpperCase()}'
        : (booking.id.isNotEmpty ? booking.id : 'BK-HCX01');
    final bookedAtText = DateFormat('d MMM yyyy, hh:mm a').format(booking.scheduledAt);
    final partnerName = (booking.partnerName != null && booking.partnerName!.trim().isNotEmpty)
        ? booking.partnerName!.trim()
        : 'Test Partner';
    final partnerInitial = partnerName[0].toUpperCase();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Column(
          children: [
            // Top Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      size: 21,
                      color: Color(0xFF0F172A),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      booking.serviceTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.sensors_rounded,
                          size: 13,
                          color: Color(0xFF4F46E5),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Live Tracking',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Body
            Expanded(
              child: ListView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Text(
                    'Booking ID $shortId · Booked on $bookedAtText',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.person_pin_circle_outlined,
                              size: 13,
                              color: Color(0xFF4F46E5),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              statusLabel,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Icon(
                        Icons.schedule,
                        size: 13,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _slotHint(booking.status),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Map Card
                  Container(
                    height: 230,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _TrackingMapPainter(zoom: _zoom, isLive: isLive),
                          ),
                        ),
                        // Top-left live status overlay pill
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.95),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEEF2FF),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isLive ? Icons.directions_bike : Icons.location_off_outlined,
                                    size: 13,
                                    color: const Color(0xFF4F46E5),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isLive
                                          ? 'Partner on the way'
                                          : 'Live location unavailable',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    Text(
                                      isLive
                                          ? 'Tracking partner GPS in real time'
                                          : "Your partner hasn't set off yet.",
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Right zoom controls
                        Positioned(
                          top: 10,
                          right: 10,
                          child: Column(
                            children: [
                              _buildMapCtrlBtn(
                                Icons.my_location,
                                () => setState(() => _zoom = 1.0),
                              ),
                              const SizedBox(height: 6),
                              _buildMapCtrlBtn(
                                Icons.add,
                                () => setState(() => _zoom = (_zoom + 0.25).clamp(0.75, 2.0)),
                              ),
                              const SizedBox(height: 6),
                              _buildMapCtrlBtn(
                                Icons.remove,
                                () => setState(() => _zoom = (_zoom - 0.25).clamp(0.75, 2.0)),
                              ),
                            ],
                          ),
                        ),
                        // Center Your Location marker
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4F46E5),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2.5),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF4F46E5).withValues(alpha: 0.35),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.home_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(99),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.12),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                child: const Text(
                                  'Your Location',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Attribution
                        Positioned(
                          right: 8,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'Leaflet | © OpenStreetMap contributors',
                              style: TextStyle(
                                fontSize: 9,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Service Partner Card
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
                          'Service Partner',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: const Color(0xFFEEF2FF),
                              child: Text(
                                partnerInitial,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF4338CA),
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
                                      Flexible(
                                        child: Text(
                                          partnerName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Icon(
                                        Icons.star_rounded,
                                        size: 14,
                                        color: Color(0xFFF59E0B),
                                      ),
                                      const Text(
                                        ' 3.5 (0 reviews)',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  const Text(
                                    'Service Specialist · Verified Partner',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Call / Chat / Details buttons
                        Row(
                          children: [
                            Expanded(
                              child: _buildActionBtn(
                                icon: Icons.call_outlined,
                                label: 'Call',
                                bgColor: const Color(0xFFECFDF5),
                                fgColor: const Color(0xFF15803D),
                                onTap: () {
                                  final phone = booking.partnerPhone ?? '+91 98765 43210';
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Calling partner: $phone')),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildActionBtn(
                                icon: Icons.chat_bubble_outline_rounded,
                                label: 'Chat',
                                bgColor: const Color(0xFFEEF2FF),
                                fgColor: const Color(0xFF4338CA),
                                onTap: () {
                                  setState(() => _showChat = !_showChat);
                                  if (_showChat) {
                                    _startChatPolling();
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (_scrollController.hasClients) {
                                        _scrollController.animateTo(
                                          _scrollController.position.maxScrollExtent,
                                          duration: const Duration(milliseconds: 250),
                                          curve: Curves.easeOut,
                                        );
                                      }
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildActionBtn(
                                icon: Icons.receipt_long_outlined,
                                label: 'Details',
                                bgColor: const Color(0xFFF8FAFC),
                                fgColor: const Color(0xFF334155),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => BookingDetailsScreen(booking: booking),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // ETA & Distance boxes
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'ETA',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isLive ? '12 mins' : '--',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'DISTANCE',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          isLive ? '2.4 km' : '--',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Icon(
                                      Icons.location_on_outlined,
                                      size: 16,
                                      color: Color(0xFF4F46E5),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Bottom amber location status banner
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEFCE8),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.wb_sunny_outlined,
                                size: 15,
                                color: Color(0xFFD97706),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isLive
                                          ? 'Partner location active'
                                          : 'Location not shared yet',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF92400E),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Latest status: $statusLabel.',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Booking Status Timeline Card
                  _buildBookingStatusTimelineCard(
                    booking.status,
                    bookedAtText,
                  ),
                  if (_showChat) ...[
                    const SizedBox(height: 14),
                    _buildChatWithPartnerCard(),
                  ],
                  const SizedBox(height: 14),
                  // Bottom Live Location Info Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: const BoxDecoration(
                            color: Color(0xFFEEF2FF),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isLive ? Icons.my_location : Icons.info_outline,
                            size: 16,
                            color: const Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isLive
                                    ? 'Live location active'
                                    : 'Live location unavailable',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isLive
                                    ? 'Your partner is on the way. You can follow their live route on the map above.'
                                    : "Your partner hasn't set off yet. You'll see them on the map as soon as they do.",
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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

  Widget _buildChatWithPartnerCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 16,
                  color: Color(0xFF4F46E5),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Chat with Partner',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => setState(() => _showChat = false),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 150, maxHeight: 220),
            padding: const EdgeInsets.all(16),
            child: _chatMessages.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No messages yet',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Say hello to the partner, or ask when they will arrive.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: _chatMessages.length,
                    itemBuilder: (ctx, idx) {
                      final msg = _chatMessages[idx];
                      final isMe = msg['isMe'] == true;
                      return Align(
                        alignment: isMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isMe
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            msg['text'].toString(),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isMe
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
            child: Row(
              children: [
                IconButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Voice message ready')),
                    );
                  },
                  icon: const Icon(
                    Icons.mic_none_rounded,
                    size: 20,
                    color: Color(0xFF64748B),
                  ),
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _chatController,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _sendChatMessage(),
                    decoration: InputDecoration(
                      hintText: 'Type a message',
                      hintStyle: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF94A3B8),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(99),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(99),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(99),
                        borderSide: const BorderSide(color: Color(0xFF4F46E5)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _chatController.text.trim().isNotEmpty
                      ? _sendChatMessage
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    disabledBackgroundColor: const Color(0xFFA5B4FC),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  child: const Text(
                    'Send',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingStatusTimelineCard(String rawStatus, String bookedAtText) {
    final s = rawStatus.trim().toLowerCase();
    final int currentIndex = switch (s) {
      'confirmed' || 'pending_payment' || 'created' => 0,
      'assigned' => 1,
      'en_route' => 2,
      'arrived' => 3,
      'in_progress' => 4,
      'completed' => 5,
      _ => 1,
    };

    const steps = [
      ('Confirmed', 'Your booking has been confirmed', Icons.check_rounded),
      ('Assigned', 'Partner has been assigned', Icons.person_outline_rounded),
      ('En Route', 'Partner is en route', Icons.directions_car_outlined),
      ('Arrived', 'Partner has arrived at your location', Icons.home_outlined),
      ('In Progress', 'Service is in progress', Icons.build_outlined),
      ('Completed', 'Service has been completed', Icons.task_alt_rounded),
    ];

    final headerHint = switch (currentIndex) {
      0 => 'Your booking is confirmed',
      1 => 'Your partner has been assigned',
      2 => 'Your partner is on the way',
      3 => 'Your partner has arrived',
      4 => 'Service is currently in progress',
      _ => 'Service completed',
    };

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
          Row(
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 16,
                color: Color(0xFF4F46E5),
              ),
              const SizedBox(width: 6),
              const Text(
                'Booking Status',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  headerHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4F46E5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...List.generate(steps.length, (i) {
            final isDone = i < currentIndex || (currentIndex == 5 && i == 5);
            final isCurrent = i == currentIndex && currentIndex != 5;
            final isLast = i == steps.length - 1;
            final step = steps[i];

            final Color circleBg = isDone
                ? const Color(0xFF10B981)
                : (isCurrent ? const Color(0xFF4F46E5) : const Color(0xFFF1F5F9));
            final Color iconColor = (isDone || isCurrent)
                ? Colors.white
                : const Color(0xFF94A3B8);
            final Color lineColor = isDone
                ? const Color(0xFF10B981)
                : const Color(0xFFE2E8F0);

            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: circleBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(step.$3, size: 13, color: iconColor),
                      ),
                      if (!isLast)
                        Expanded(
                          child: Container(
                            width: 2,
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            color: lineColor,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                step.$1,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: (isDone || isCurrent)
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: (isDone || isCurrent)
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFF94A3B8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                (isDone || isCurrent) ? bookedAtText : '—',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                              if (isCurrent) ...[
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEEF2FF),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: const Text(
                                    'Current',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF4F46E5),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            step.$2,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: (isDone || isCurrent)
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildMapCtrlBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 4,
            ),
          ],
        ),
        child: Icon(icon, size: 16, color: const Color(0xFF334155)),
      ),
    );
  }

  Widget _buildActionBtn({
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color fgColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: fgColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: fgColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackingMapPainter extends CustomPainter {
  final double zoom;
  final bool isLive;

  const _TrackingMapPainter({required this.zoom, required this.isLive});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF3F1EA),
    );

    final parkPaint = Paint()..color = const Color(0xFFDDEBD8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.62, size.height * 0.56, 70, 50),
        const Radius.circular(8),
      ),
      parkPaint,
    );

    final majorRoad = Paint()
      ..color = const Color(0xFFFDE68A)
      ..strokeWidth = 5.0 * zoom.clamp(0.8, 1.4);
    final minorRoad = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.4;

    final step = 36.0 * zoom.clamp(0.8, 1.4);
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), minorRoad);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), minorRoad);
    }

    canvas.drawLine(
      Offset(0, size.height * 0.32),
      Offset(size.width, size.height * 0.72),
      majorRoad,
    );
    canvas.drawLine(
      Offset(size.width * 0.25, size.height),
      Offset(size.width * 0.78, 0),
      majorRoad,
    );

    if (isLive) {
      final partnerCenter = Offset(size.width * 0.28, size.height * 0.45);
      canvas.drawCircle(partnerCenter, 8, Paint()..color = const Color(0xFF10B981));
      canvas.drawCircle(partnerCenter, 3.5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _TrackingMapPainter oldDelegate) {
    return oldDelegate.zoom != zoom || oldDelegate.isLive != isLive;
  }
}
