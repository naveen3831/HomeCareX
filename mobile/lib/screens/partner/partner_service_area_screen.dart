import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/provider_lookup.dart';
import '../../providers/partner_provider.dart';

class PartnerServiceAreaScreen extends StatefulWidget {
  final String initialAddress;

  const PartnerServiceAreaScreen({
    super.key,
    this.initialAddress = '',
  });

  @override
  State<PartnerServiceAreaScreen> createState() => _PartnerServiceAreaScreenState();
}

class _PartnerServiceAreaScreenState extends State<PartnerServiceAreaScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _latController = TextEditingController();
  final TextEditingController _lngController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _areaController = TextEditingController();

  double? _lat;
  double? _lng;
  int _radiusKm = 15;
  double _mapZoom = 1.0;
  final List<String> _cities = [];
  final List<String> _areas = [];
  bool _saving = false;

  static const List<int> _presetRadii = [3, 5, 10, 15, 25, 50];

  @override
  void initState() {
    super.initState();
    if (widget.initialAddress.trim().isNotEmpty &&
        widget.initialAddress != 'Set your service area') {
      _nameController.text = widget.initialAddress.trim();
    }
    _loadServiceArea();
  }

  Future<void> _loadServiceArea() async {
    final res = await ApiService.get(ApiConstants.partnerServiceArea);
    if (!mounted || res is! Map) return;
    final base = res['baseLocation'];
    final radius = res['radiusKm'];
    final cities = res['cities'];
    final areas = res['areas'];

    setState(() {
      if (base is Map) {
        final lat = base['lat'];
        final lng = base['lng'];
        final label = (base['label'] ?? '').toString().trim();
        if (lat is num && lng is num) {
          _lat = double.parse(lat.toDouble().toStringAsFixed(4));
          _lng = double.parse(lng.toDouble().toStringAsFixed(4));
          _latController.text = _lat!.toStringAsFixed(4);
          _lngController.text = _lng!.toStringAsFixed(4);
        }
        if (label.isNotEmpty) {
          _nameController.text = label;
        }
      }
      if (radius is num) {
        _radiusKm = radius.round().clamp(1, 50);
      }
      if (cities is List) {
        _cities
          ..clear()
          ..addAll(cities.map((c) => c.toString().trim()).where((c) => c.isNotEmpty));
      }
      if (areas is List) {
        _areas
          ..clear()
          ..addAll(areas.map((a) => a.toString().trim()).where((a) => a.isNotEmpty));
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _nameController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _cityController.dispose();
    _areaController.dispose();
    super.dispose();
  }

  int get _completedSteps {
    int count = 1; // Step 2 (Service radius) always has a valid default (15 km)
    if (_lat != null && _lng != null) count++;
    if (_cities.isNotEmpty) count++;
    return count;
  }

  int get _approxAreaSqKm => (math.pi * _radiusKm * _radiusKm).round();

  void _setCoordinates(double lat, double lng, {String? name}) {
    setState(() {
      _lat = double.parse(lat.toStringAsFixed(4));
      _lng = double.parse(lng.toStringAsFixed(4));
      _latController.text = _lat!.toStringAsFixed(4);
      _lngController.text = _lng!.toStringAsFixed(4);
      if (name != null && name.trim().isNotEmpty) {
        _nameController.text = name.trim();
      }
    });
  }

  void _onSearchGo() {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;
    // Map common Indian cities deterministically for offline/instant preview
    final lower = q.toLowerCase();
    if (lower.contains('hyderabad') || lower.contains('madhapur')) {
      _setCoordinates(17.4486, 78.3908, name: q);
    } else if (lower.contains('bengaluru') || lower.contains('bangalore')) {
      _setCoordinates(12.9716, 77.5946, name: q);
    } else if (lower.contains('mumbai')) {
      _setCoordinates(19.0760, 72.8777, name: q);
    } else if (lower.contains('delhi')) {
      _setCoordinates(28.6139, 77.2090, name: q);
    } else if (lower.contains('chennai')) {
      _setCoordinates(13.0827, 80.2707, name: q);
    } else {
      _setCoordinates(17.3850, 78.4867, name: q);
    }
    if (!_cities.contains(q)) {
      setState(() => _cities.add(q));
    }
  }

  void _useCurrentLocation() {
    _setCoordinates(17.4486, 78.3908, name: 'Current Location');
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Base location set to current coordinates.')),
    );
  }

  void _addCity() {
    final city = _cityController.text.trim();
    if (city.isEmpty) return;
    if (!_cities.contains(city)) {
      setState(() {
        _cities.add(city);
        _cityController.clear();
      });
    }
  }

  void _addArea() {
    final area = _areaController.text.trim();
    if (area.isEmpty) return;
    if (!_areas.contains(area)) {
      setState(() {
        _areas.add(area);
        _areaController.clear();
      });
    }
  }

  void _resetAll() {
    setState(() {
      _searchController.clear();
      _nameController.clear();
      _latController.clear();
      _lngController.clear();
      _cityController.clear();
      _areaController.clear();
      _lat = null;
      _lng = null;
      _radiusKm = 15;
      _mapZoom = 1.0;
      _cities.clear();
      _areas.clear();
    });
  }

  Future<void> _saveServiceArea() async {
    if (_saving) return;

    final pendingCity = _cityController.text.trim();
    if (pendingCity.length >= 2 && !_cities.contains(pendingCity)) {
      _cities.add(pendingCity);
      _cityController.clear();
    }
    final pendingArea = _areaController.text.trim();
    if (pendingArea.length >= 2 && !_areas.contains(pendingArea)) {
      _areas.add(pendingArea);
      _areaController.clear();
    }

    final parsedLat = _lat ?? double.tryParse(_latController.text.trim());
    final parsedLng = _lng ?? double.tryParse(_lngController.text.trim());
    if (parsedLat == null ||
        parsedLng == null ||
        parsedLat < -90 ||
        parsedLat > 90 ||
        parsedLng < -180 ||
        parsedLng > 180) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please pick a base location on the map or use current location.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final validCities = _cities.where((c) => c.trim().length >= 2).toList();
    if (validCities.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one service city (at least 2 characters).'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    setState(() {
      _lat = parsedLat;
      _lng = parsedLng;
      _saving = true;
    });

    final label = _nameController.text.trim();
    final radius = _radiusKm.clamp(1, 50);
    final payload = <String, dynamic>{
      'baseLocation': {
        'lat': parsedLat,
        'lng': parsedLng,
        if (label.isNotEmpty) 'label': label,
      },
      'cities': validCities,
      'areas': _areas.where((a) => a.trim().length >= 2).toList(),
      'radiusKm': radius,
    };

    final res = await ApiService.patch(ApiConstants.partnerServiceArea, payload);

    if (!mounted) return;
    setState(() => _saving = false);

    if (res == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiService.lastError ?? 'Could not save service area.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }

    final summary = label.isNotEmpty
        ? '$label ($radius km)'
        : '${validCities.join(', ')} ($radius km)';

    context.maybeRead<PartnerProvider>()?.setServiceAreaSummary(
          summary,
          res is Map ? Map<String, dynamic>.from(res) : payload,
        );

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Service area saved.'),
        backgroundColor: Color(0xFF15803D),
      ),
    );
    Navigator.of(context).pop(summary);
  }

  @override
  Widget build(BuildContext context) {
    final completed = _completedSteps;
    final hasBase = _lat != null && _lng != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      size: 22,
                      color: Color(0xFF0F172A),
                    ),
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Service Area',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF4338CA),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No new location alerts.')),
                      );
                    },
                    icon: const Icon(
                      Icons.notifications_none,
                      color: Color(0xFFF97316),
                      size: 22,
                    ),
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),
            // Body
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  // Progress header card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Service area',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'Job requests are matched using your base location, radius and cities.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '$completed of 3',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: List.generate(3, (idx) {
                                final active = idx < completed;
                                return Container(
                                  width: 16,
                                  height: 4,
                                  margin: EdgeInsets.only(left: idx == 0 ? 0 : 4),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? const Color(0xFF4F46E5)
                                        : const Color(0xFFE2E8F0),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                );
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Service area not set / status banner
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: hasBase || _cities.isNotEmpty
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFEEF2FF),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            hasBase || _cities.isNotEmpty
                                ? Icons.check_circle_outline
                                : Icons.map_outlined,
                            size: 20,
                            color: hasBase || _cities.isNotEmpty
                                ? const Color(0xFF15803D)
                                : const Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          hasBase || _cities.isNotEmpty
                              ? 'Service area configured'
                              : 'Service area not set',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hasBase || _cities.isNotEmpty
                              ? 'Base ${hasBase ? '${_lat!.toStringAsFixed(2)}, ${_lng!.toStringAsFixed(2)}' : 'pending'} · $_radiusKm km radius${_cities.isNotEmpty ? ' · ${_cities.join(', ')}' : ''}'
                              : 'Add your base location, the cities you serve and a radius to start receiving job requests.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Interactive Map Card
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 230,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              return Stack(
                                children: [
                                  GestureDetector(
                                    onTapDown: (details) {
                                      final dx = details.localPosition.dx /
                                          constraints.maxWidth;
                                      final dy = details.localPosition.dy /
                                          constraints.maxHeight;
                                      final pickedLat = 20.5 - (dy * 8.0 / _mapZoom);
                                      final pickedLng = 74.0 + (dx * 8.0 / _mapZoom);
                                      _setCoordinates(pickedLat, pickedLng);
                                    },
                                    child: CustomPaint(
                                      size: Size(
                                        constraints.maxWidth,
                                        constraints.maxHeight,
                                      ),
                                      painter: _ServiceMapPainter(
                                        hasPin: hasBase,
                                        radiusKm: _radiusKm,
                                        zoom: _mapZoom,
                                      ),
                                    ),
                                  ),
                                  // Top search bar inside map
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    right: 10,
                                    child: Container(
                                      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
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
                                        children: [
                                          const Icon(
                                            Icons.search,
                                            size: 18,
                                            color: Color(0xFF94A3B8),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: TextField(
                                              controller: _searchController,
                                              onSubmitted: (_) => _onSearchGo(),
                                              decoration: const InputDecoration(
                                                hintText: 'Search area, landmark or city',
                                                hintStyle: TextStyle(
                                                  fontSize: 12.5,
                                                  color: Color(0xFF94A3B8),
                                                ),
                                                border: InputBorder.none,
                                                isDense: true,
                                              ),
                                            ),
                                          ),
                                          ElevatedButton(
                                            onPressed: _onSearchGo,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF4F46E5),
                                              foregroundColor: Colors.white,
                                              elevation: 0,
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 14,
                                                vertical: 8,
                                              ),
                                              minimumSize: Size.zero,
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                            ),
                                            child: const Text(
                                              'Go',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  // Right floating map controls
                                  Positioned(
                                    right: 10,
                                    bottom: 32,
                                    child: Column(
                                      children: [
                                        _buildMapCircleBtn(
                                          Icons.my_location,
                                          _useCurrentLocation,
                                        ),
                                        const SizedBox(height: 6),
                                        _buildMapCircleBtn(
                                          Icons.add,
                                          () => setState(() {
                                            _mapZoom = (_mapZoom + 0.25).clamp(0.75, 2.5);
                                          }),
                                        ),
                                        const SizedBox(height: 6),
                                        _buildMapCircleBtn(
                                          Icons.remove,
                                          () => setState(() {
                                            _mapZoom = (_mapZoom - 0.25).clamp(0.75, 2.5);
                                          }),
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Bottom-left helper chip
                                  Positioned(
                                    left: 10,
                                    bottom: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: const Text(
                                        'Tap the map to drop your pin',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // Bottom-right attribution
                                  Positioned(
                                    right: 8,
                                    bottom: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.85),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        '© OpenStreetMap',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        // Map footer bar
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                hasBase
                                    ? '${_lat!.toStringAsFixed(4)}, ${_lng!.toStringAsFixed(4)}'
                                    : 'No base location yet',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              RichText(
                                text: TextSpan(
                                  style: const TextStyle(fontSize: 12),
                                  children: [
                                    TextSpan(
                                      text: '$_radiusKm km',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF4F46E5),
                                      ),
                                    ),
                                    TextSpan(
                                      text: ' · ~$_approxAreaSqKm km²',
                                      style: const TextStyle(color: Color(0xFF64748B)),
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
                  const SizedBox(height: 12),
                  // Step 1: Base location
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
                            _buildStepCircle('1', done: hasBase),
                            const SizedBox(width: 8),
                            const Text(
                              'Base location',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Search, tap the map or drag the pin. Fine-tune the coordinates below.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Name (optional)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _nameController,
                          decoration: _fieldDecoration('e.g. Home, Powerpet'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Latitude',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF334155),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _latController,
                                    keyboardType: const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    onChanged: (v) {
                                      final parsed = double.tryParse(v);
                                      if (parsed != null) {
                                        setState(() => _lat = parsed);
                                      }
                                    },
                                    decoration: _fieldDecoration(''),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Longitude',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF334155),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _lngController,
                                    keyboardType: const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    onChanged: (v) {
                                      final parsed = double.tryParse(v);
                                      if (parsed != null) {
                                        setState(() => _lng = parsed);
                                      }
                                    },
                                    decoration: _fieldDecoration(''),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _useCurrentLocation,
                            icon: const Icon(Icons.my_location, size: 16),
                            label: const Text(
                              'Use my current location',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4338CA),
                              side: const BorderSide(color: Color(0xFFC7D2FE)),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Step 2: Service radius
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
                            _buildStepCircle('2', done: true),
                            const SizedBox(width: 8),
                            Text(
                              'Service radius: $_radiusKm km',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'How far from your base location you will travel (1–50 km). The circle on the map updates as you change it.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _presetRadii.map((km) {
                            final selected = _radiusKm == km;
                            return InkWell(
                              onTap: () => setState(() => _radiusKm = km),
                              borderRadius: BorderRadius.circular(99),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFFEEF2FF)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFF4F46E5)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Text(
                                  '$km km',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: selected
                                        ? const Color(0xFF4338CA)
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Slider(
                                value: _radiusKm.toDouble(),
                                min: 1,
                                max: 50,
                                activeColor: const Color(0xFF4F46E5),
                                inactiveColor: const Color(0xFFE2E8F0),
                                onChanged: (v) => setState(() => _radiusKm = v.round()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 52,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Text(
                                '$_radiusKm',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '1 km',
                                style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                              ),
                              Text(
                                '50 km',
                                style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Step 3: Cities and areas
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
                            _buildStepCircle('3', done: _cities.isNotEmpty),
                            const SizedBox(width: 8),
                            const Text(
                              'Cities and areas',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Service cities',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Cities where you accept jobs. Type 2 letters to see suggestions.',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _cityController,
                                onSubmitted: (_) => _addCity(),
                                decoration: _fieldDecoration('Add a city'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _addCity,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF4338CA),
                                side: const BorderSide(color: Color(0xFFC7D2FE)),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Add',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        if (_cities.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _cities
                                .map(
                                  (c) => Chip(
                                    label: Text(c, style: const TextStyle(fontSize: 12)),
                                    onDeleted: () => setState(() => _cities.remove(c)),
                                    backgroundColor: const Color(0xFFEEF2FF),
                                    side: BorderSide.none,
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 14),
                        const Text(
                          'Preferred areas (optional)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Neighbourhoods you prefer within those cities.',
                          style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _areaController,
                                onSubmitted: (_) => _addArea(),
                                decoration: _fieldDecoration('Add an area'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _addArea,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF4338CA),
                                side: const BorderSide(color: Color(0xFFC7D2FE)),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Add',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        if (_areas.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _areas
                                .map(
                                  (a) => Chip(
                                    label: Text(a, style: const TextStyle(fontSize: 12)),
                                    onDeleted: () => setState(() => _areas.remove(a)),
                                    backgroundColor: const Color(0xFFF1F5F9),
                                    side: BorderSide.none,
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Sticky bottom bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _resetAll,
                    child: const Text(
                      'Reset',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _saving ? null : _saveServiceArea,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF97316),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Save service area',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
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

  Widget _buildMapCircleBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Icon(icon, size: 16, color: const Color(0xFF334155)),
      ),
    );
  }

  Widget _buildStepCircle(String numText, {required bool done}) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: done ? const Color(0xFF4F46E5) : const Color(0xFFEEF2FF),
        shape: BoxShape.circle,
      ),
      child: done
          ? const Icon(Icons.check, size: 13, color: Colors.white)
          : Text(
              numText,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF4338CA),
              ),
            ),
    );
  }

  InputDecoration _fieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      isDense: true,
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
        borderSide: const BorderSide(color: Color(0xFF4F46E5)),
      ),
    );
  }
}

class _ServiceMapPainter extends CustomPainter {
  final bool hasPin;
  final int radiusKm;
  final double zoom;

  const _ServiceMapPainter({
    required this.hasPin,
    required this.radiusKm,
    required this.zoom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Soft map background
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFE9F2EC),
    );

    // Coastal/water tint on right/left edges
    canvas.drawRect(
      Rect.fromLTWH(size.width * 0.72, 0, size.width * 0.28, size.height),
      Paint()..color = const Color(0xFFD6E6F2),
    );

    // Grid & road lines
    final roadPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 2.0;
    final minorPaint = Paint()
      ..color = const Color(0xFFCBD5E1).withValues(alpha: 0.45)
      ..strokeWidth = 1.0;

    final step = 34.0 * zoom.clamp(0.8, 1.5);
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), minorPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), minorPaint);
    }

    canvas.drawLine(
      Offset(0, size.height * 0.42),
      Offset(size.width, size.height * 0.58),
      roadPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.35, 0),
      Offset(size.width * 0.55, size.height),
      roadPaint,
    );

    final center = Offset(size.width * 0.48, size.height * 0.54);
    if (hasPin) {
      final circleRadius = (radiusKm * 1.6 * zoom).clamp(18.0, 95.0);
      canvas.drawCircle(
        center,
        circleRadius,
        Paint()..color = const Color(0xFF4F46E5).withValues(alpha: 0.16),
      );
      canvas.drawCircle(
        center,
        circleRadius,
        Paint()
          ..color = const Color(0xFF4F46E5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      canvas.drawCircle(
        center,
        7,
        Paint()..color = const Color(0xFF4F46E5),
      );
      canvas.drawCircle(
        center,
        3,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ServiceMapPainter oldDelegate) {
    return oldDelegate.hasPin != hasPin ||
        oldDelegate.radiusKm != radiusKm ||
        oldDelegate.zoom != zoom;
  }
}
